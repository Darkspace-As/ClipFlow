import SwiftUI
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
    var mode:ContextRules.Mode { rules.resolve(signals) }
    private let monitor = NWPathMonitor()
    init() {
        rules = UserDefaults.standard.data(forKey:"contextRules").flatMap { try? JSONDecoder().decode(ContextRules.self,from:$0) } ?? ContextRules()
        monitor.pathUpdateHandler = { [weak self] path in
            let cell = path.usesInterfaceType(.cellular), limited = path.isConstrained
            Task { @MainActor in self?.mark(.cellular,cell); self?.mark(.limited,limited) }
        }
        monitor.start(queue:DispatchQueue(label:"ClipFlow.NetworkMode"))
        update()
    }
    deinit { monitor.cancel() }
    func mark(_ key:ContextRules.Signal,_ present:Bool) {
        if signals.contains(key) == present { return }
        if present { signals.insert(key) } else { signals.remove(key) }
        reveal = false
    }
    func update() {
        mark(.capture,UIScreen.main.isCaptured)
        mark(.power,ProcessInfo.processInfo.isLowPowerModeEnabled)
        let ports:[AVAudioSession.Port] = [.headphones,.bluetoothA2DP,.bluetoothHFP,.bluetoothLE]
        mark(.earphones,AVAudioSession.sharedInstance().currentRoute.outputs.contains { ports.contains($0.portType) })
        let dark = UIScreen.main.traitCollection.userInterfaceStyle == .dark
        mark(.dark,dark)
        mark(.light,!dark)
    }
}
struct ContextModifier:ViewModifier {
    @ObservedObject var state:ContextState
    @Environment(\.scenePhase) var phase
    @Environment(\.colorScheme) var appearance
    func body(content:Content) -> some View {
        content.environmentObject(state)
            .onChange(of:phase,initial:true) { _,p in
                state.update()
                if p == .background { state.reveal = false }
            }
            .onChange(of:state.mode) { _,_ in state.reveal = false }
            .onChange(of:appearance) { _,_ in state.update() }
            .onReceive(NotificationCenter.default.publisher(for:UIScreen.capturedDidChangeNotification)) { _ in state.update() }
            .onReceive(NotificationCenter.default.publisher(for:.NSProcessInfoPowerStateDidChange)) { _ in state.update() }
            .onReceive(NotificationCenter.default.publisher(for:AVAudioSession.routeChangeNotification)) { _ in state.update() }
    }
}
struct ContextPreferences:View {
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
                Text(state.signals.map(\.rawValue).sorted().joined(separator:" · ")).font(.caption)
            } footer: {
                Text("节省流量时只停止新网页的自动配图下载。夜间临时使用深色主题。遮挡模式在主窗口隐藏内容，无法阻止截图或已经发生的录屏。")
            }
            Section("自动模式 · 按顺序采用首条匹配") {
                ForEach($state.rules.entries) { $rule in
                    Toggle(isOn:$rule.enabled) {
                        Text(rule.mode.rawValue)
                        Text(rule.required.map(\.rawValue).sorted().joined(separator:" + ")).font(.footnote)
                    }
                }.onDelete { state.rules.entries.remove(atOffsets:$0) }
                    .onMove { state.rules.entries.move(fromOffsets:$0,toOffset:$1) }
            }
            Section("所有选中条件同时满足") {
                ForEach(ContextRules.Signal.allCases,id:\.self) { key in
                    Toggle(key.rawValue,isOn:Binding(get:{ signals.contains(key) },set:{ on in
                        if on { signals.insert(key) } else { signals.remove(key) }
                    }))
                }
                Picker("切换到",selection:$mode) {
                    ForEach(ContextRules.Mode.allCases,id:\.self) { Text($0.rawValue).tag($0) }
                }
                Button("添加规则") { state.rules.entries.append(.init(signals,mode:mode)); signals = [] }
                    .disabled(signals.isEmpty || signals.isSuperset(of:[.dark,.light]))
            }
        }.navigationTitle("情景模式").toolbar { EditButton() }
    }
}
