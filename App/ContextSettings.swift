import SwiftUI
import UIKit
import Combine
import AppIntents
import Network
import AVFAudio
import ClipCore

@MainActor final class ContextState:ObservableObject {
    @Published var rules:ContextRules {
        didSet {
            if let data = try? JSONEncoder().encode(rules) { UserDefaults.standard.set(data,forKey:"contextRules") }
        }
    }
    @Published var signals:Set<ContextRules.Signal> = []
    @Published var reveal = false
    @Published private(set) var focus = FocusSession()
    @Published private(set) var networkStatus = "读取中"
    @Published private(set) var outputStatus = "读取中"
    var checkingOnReturn:Bool { rules.manual == nil && focus.checkingOnReturn }
    var concealsContent:Bool { checkingOnReturn || (mode == .privacy && !reveal) }
    var mode:ContextRules.Mode { rules.resolve(signals,focus:focus.selection) }
    private let monitor = NWPathMonitor()
    private var focusQuery:Task<Void,Never>?
    private var timeout:Task<Void,Never>?
    private var activeScenes:Set<UUID> = []
    private var capturedScenes:Set<UUID> = []
    init() {
        rules = UserDefaults.standard.data(forKey:"contextRules").flatMap { try? JSONDecoder().decode(ContextRules.self,from:$0) } ?? ContextRules()
        monitor.pathUpdateHandler = { [weak self] path in
            let online = path.status == .satisfied
            let cell = online && path.usesInterfaceType(.cellular), limited = online && path.isConstrained
            Task { @MainActor [weak self] in
                self?.networkStatus = !online ? "未连接" : cell ? "蜂窝网络" : "非蜂窝网络"
                self?.mark(.cellular,cell)
                self?.mark(.limited,limited)
            }
        }
        monitor.start(queue:DispatchQueue(label:"ClipFlow.NetworkMode"))
        update()
    }
    deinit { monitor.cancel(); timeout?.cancel(); focusQuery?.cancel() }
    func mark(_ key:ContextRules.Signal,_ present:Bool) {
        if signals.contains(key) == present { return }
        if present { signals.insert(key) } else { signals.remove(key) }
        reveal = false
    }
    func capture(_ scene:UUID, active:Bool) {
        if active { capturedScenes.insert(scene) } else { capturedScenes.remove(scene) }
        mark(.capture,!capturedScenes.isEmpty)
    }
    func scene(_ id:UUID,phase:ScenePhase) {
        if phase == .active {
            activeScenes.insert(id)
            update()
            refreshFocus(onReturn:true)
        } else {
            activeScenes.remove(id)
            guard activeScenes.isEmpty else { return }
            reveal = false
            if phase == .background {
                focusQuery?.cancel()
                timeout?.cancel()
                focus.suspend()
            }
        }
    }
    func refreshFocus(onReturn:Bool = false) {
        focusQuery?.cancel()
        timeout?.cancel()
        let request = focus.start(onReturn:onReturn)
        timeout = Task { [weak self] in
            do { try await Task.sleep(for:.seconds(2)) } catch { return }
            self?.focus.timedOut(request)
        }
        focusQuery = Task { [weak self] in
            do {
                let current = try await ClipFlowFocusFilter.current
                guard !Task.isCancelled else { return }
                self?.timeout?.cancel()
                self?.focus.receive(current.action?.selection,request:request)
            } catch {
                guard !Task.isCancelled else { return }
                self?.timeout?.cancel()
                self?.focus.failed(request)
            }
        }
    }
    func receiveFocus(_ selection:ContextRules.Focus?) {
        focusQuery?.cancel()
        timeout?.cancel()
        focus.receive(selection)
        reveal = false
    }
    func update() {
        mark(.power,ProcessInfo.processInfo.isLowPowerModeEnabled)
        let ports:[AVAudioSession.Port] = [.headphones,.bluetoothA2DP,.bluetoothHFP,.bluetoothLE]
        let outputs = AVAudioSession.sharedInstance().currentRoute.outputs
        let headphones = outputs.contains { ports.contains($0.portType) }
        outputStatus = outputs.isEmpty ? "暂无音频路由" : headphones ? "耳机或蓝牙音频" : "其他输出"
        mark(.earphones,headphones)
        // Read the display's system style. A temporary night theme must not feed
        // its own dark style back into the automatic-mode conditions.
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        guard let scene = scenes.first(where:{ $0.activationState == .foregroundActive }) ?? scenes.first else { return }
        let style = scene.screen.traitCollection.userInterfaceStyle
        mark(.dark,style == .dark)
        mark(.light,style == .light)
    }
}
@MainActor struct ContextModifier:ViewModifier {
    @ObservedObject var state:ContextState
    @Environment(\.scenePhase) var phase
    @Environment(\.colorScheme) var appearance
    @Environment(\.isSceneCaptured) private var captured
    @State private var sceneID = UUID()
    func body(content:Content) -> some View {
        content.environmentObject(state)
            .onChange(of:phase,initial:true) { _,p in
                state.scene(sceneID,phase:p)
            }
            .onChange(of:state.mode) { _,_ in state.reveal = false }
            .onChange(of:appearance) { _,_ in state.update() }
            .onChange(of:captured,initial:true) { _,value in state.capture(sceneID,active:value) }
            .onDisappear {
                if phase == .background {
                    state.capture(sceneID,active:false)
                    state.scene(sceneID,phase:.background)
                }
            }
            .onReceive(ClipFlowFocusFilter.changes) { state.receiveFocus($0) }
            .onReceive(NotificationCenter.default.publisher(for:.NSProcessInfoPowerStateDidChange)
                .receive(on:RunLoop.main)) { _ in state.update() }
            .onReceive(NotificationCenter.default.publisher(for:AVAudioSession.routeChangeNotification)
                .receive(on:RunLoop.main)) { _ in state.update() }
    }
}
@MainActor struct ContextPreferences:View {
    @EnvironmentObject var state:ContextState
    @State private var signals:Set<ContextRules.Signal> = []
    @State private var mode = ContextRules.Mode.economy
    var body:some View {
        Form {
            Section {
                Picker("情景",selection:$state.rules.manual) {
                    Text("自动").tag(ContextRules.Mode?.none)
                    ForEach(ContextRules.Mode.allCases,id:\.self) { Text($0.rawValue).tag(Optional($0)) }
                }
                LabeledContent("当前",value:state.mode.rawValue)
                Text(state.signals.map(\.label).sorted().joined(separator:" · ")).font(.caption)
                LabeledContent("当前网络",value:state.networkStatus)
                LabeledContent("音频路由",value:state.outputStatus)
            } footer: {
                Text("节省流量时只停止新网页的自动配图下载。夜间临时使用深色主题。遮挡模式在主窗口隐藏内容，无法阻止截图或已经发生的录屏。")
            }
            focusSection
            Section("自动模式 · 按顺序采用首条匹配") {
                ForEach($state.rules.entries) { $rule in
                    Toggle(isOn:$rule.enabled) {
                        Text(rule.mode.rawValue)
                        Text(rule.required.map(\.label).sorted().joined(separator:" + ")).font(.footnote)
                    }
                }.onDelete { state.rules.entries.remove(atOffsets:$0) }
                    .onMove { state.rules.entries.move(fromOffsets:$0,toOffset:$1) }
            }
            Section("所有选中条件同时满足") {
                ForEach(ContextRules.Signal.allCases,id:\.self) { key in
                    Toggle(key.label,isOn:Binding(get:{ signals.contains(key) },set:{ on in
                        if on { signals.insert(key) } else { signals.remove(key) }
                    }))
                }
                Picker("切换到",selection:$mode) {
                    ForEach(ContextRules.Mode.allCases,id:\.self) { Text($0.rawValue).tag($0) }
                }
                Button("添加规则") { state.rules.entries.append(.init(signals,mode:mode)); signals = [] }
                    .disabled(signals.isEmpty || signals.isSuperset(of:[.dark,.light]))
            }
        }.navigationTitle("情景模式").toolbar {
            ToolbarItem(placement:.topBarTrailing) { EditButton() }
        }
    }

    private var focusSection:some View {
        Section {
            LabeledContent("摘存过滤器",value:state.focus.selection?.rawValue ?? "未生效")
            if state.focus.status == .loading {
                ProgressView("读取专注过滤器")
            } else {
                if state.focus.status == .unavailable {
                    Text(state.focus.selection == nil ? "暂时无法读取过滤器。" : "暂时无法读取，保留上次收到的情景。")
                        .foregroundStyle(.secondary)
                }
                Button("重新读取过滤器") { state.refreshFocus() }
            }
            if state.rules.manual != nil {
                Text("当前使用手动情景。改回自动后应用过滤器与条件。").font(.footnote)
            }
        } header: {
            Text("系统专注模式")
        } footer: {
            Text("在系统设置的专注模式中选择一项，添加摘存过滤器。指定情景时优先于下方自动条件。选择“加入自动条件”后，可在下方组合专注、耳机等条件。退出后按当前条件恢复。摘存只接收自己的过滤器设置。")
        }
    }
}
