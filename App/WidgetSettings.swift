import SwiftUI
import WidgetKit
import UniformTypeIdentifiers
import ImageIO
import CoreFoundation
import Combine
import ClipCore
import Intake

/// Mounted outside the lock screen so enabling App Lock immediately revokes sharing.
/// There is one queue for all iPad windows. Only its latest task may publish.
@MainActor
struct WidgetSharing: ViewModifier {
    @EnvironmentObject private var store: Store
    @AppStorage("lockEnabled") private var protect = false
    @AppStorage("schemeEnabled") private var scheme = false

    func body(content: Content) -> some View {
        content
            .onAppear { enforcePrivacy() }
            .onChange(of: protect) { _, _ in enforcePrivacy() }
            .onChange(of: scheme) { _, _ in
                if !store.localOnly { WidgetPublishing.shared.update(store, clips: store.clips, automatic: true) }
            }
            .onReceive(store.$clips.dropFirst()) { rows in
                if !store.localOnly { WidgetPublishing.shared.update(store, clips: rows, automatic: true) }
            }
    }

    private func enforcePrivacy() {
        guard !store.localOnly else { return }
        let publisher = WidgetPublishing.shared
        if protect || !publisher.options.enabled {
            publisher.stop(store)
        }
    }
}

private extension WidgetCandidate {
    init(clip: Clip, excerpts: Bool = false) {
        self.init(id: clip.item, title: String(clip.displayTitle.prefix(72)), first: clip.firstSaved, last: clip.lastSaved,
                  highlighted: excerpts ? String(clip.personal.highlights.prefix(140)) : "",
                  folder: clip.personal.collection, starred: clip.isStarred,
                  archived: clip.isArchived, hidden: clip.personal.hidden == true, trashed: clip.isTrashed)
    }
}

@MainActor
private final class WidgetPublishing: ObservableObject {
    static let shared = WidgetPublishing()
    private static let key = "widget.options.v1"
    @Published private(set) var options = ClipWidgetOptions()
    @Published private(set) var status: String?
    @Published private(set) var error: String?
    @Published private(set) var running = false
    private var job: Task<Void, Never>?
    private struct InputSet: Equatable {
        var choices: [WidgetCandidate]
        var snapshots: [UUID]
        var scheme: Bool
    }
    private struct ThumbnailRequest: Sendable {
        let id: UUID
        let base: URL
        let paths: [String]
    }
    private var pending: InputSet?

    private init() {
        guard let bytes = UserDefaults.standard.data(forKey: Self.key) else { return }
        do { options = try JSONDecoder().decode(ClipWidgetOptions.self, from: bytes) }
        catch { self.error = "无法读取小组件设置，共享已停止。" }
    }

    func stop(_ store: Store) {
        job?.cancel()
        pending = nil
        running = false
        let wasEnabled = options.enabled
        options = ClipWidgetOptions()
        UserDefaults.standard.removeObject(forKey: Self.key)
        do {
            try WidgetProjectionStore(store.library.inbox).clear()
            if wasEnabled {
                status = "已清空小组件关联，收藏与附件保持不变。"
                error = nil
            }
        } catch {
            self.error = "未能移除小组件快照。请先移除桌面组件，解锁设备后重试清空。"
            store.alert = self.error
        }
        if wasEnabled || error != nil { WidgetCenter.shared.reloadAllTimelines() }
    }

    func update(_ store: Store, clips: [Clip], applying draft: ClipWidgetOptions? = nil, automatic: Bool = false) {
        let current = draft ?? options
        guard !store.localOnly && current.enabled else { return }
        guard !UserDefaults.standard.bool(forKey: "lockEnabled") else { return stop(store) }
        let library = store.library
        let scheme = UserDefaults.standard.bool(forKey: "schemeEnabled")
        let shared = WidgetProjectionStore(library.inbox)
        // Match the projection's newest-first scope. Reading a clip or changing notes
        // should neither decode all its photos again nor exhaust WidgetKit reloads.
        let visible = Clip.catalog(clips, archived: true).lazy
            .filter { WidgetCandidate(clip: $0).included(by: current) }
            .prefix(WidgetProjection.maxCards)
        let chosen = Array(visible)
        let candidates = chosen.map { WidgetCandidate(clip: $0, excerpts: current.excerpts) }
        let input = InputSet(choices: candidates, snapshots: chosen.map(\.id), scheme: scheme)
        guard !automatic || input != pending else { return }
        job?.cancel()
        pending = input
        status = nil
        error = nil
        running = true
        do {
            if draft != nil || automatic {
                // An item might have been hidden or trashed. Revoke the old scope
                // even if backgrounding interrupts the new thumbnail generation.
                try shared.clear()
            }
            if draft != nil {
                UserDefaults.standard.set(try JSONEncoder().encode(current), forKey: Self.key)
                options = current
            }
        } catch {
            pending = nil
            self.error = "未能更新共享范围，请检查共享空间并重试清空。"
            if automatic { store.alert = self.error }
            running = false
            return
        }

        // Keep full Clip models and unpublished user metadata on the main actor.
        let requests: [ThumbnailRequest] = current.images ? chosen.map { clip in
            ThumbnailRequest(id: clip.item, base: library.saved(clip.id),
                             paths: clip.localImages.prefix(3).compactMap(\.path))
        } : []
        let limit = WidgetProjection.maxThumbnails
        job = Task {
            let builder = Task.detached(priority: .utility) {
                var images: [UUID: Data] = [:]
                for request in requests {
                    try Task.checkCancellation()
                    images[request.id] = Self.thumbnail(request)
                    if images.count >= limit { break }
                }
                return images
            }
            do {
                let images = try await withTaskCancellationHandler {
                    try await builder.value
                } onCancel: {
                    builder.cancel()
                }
                try Task.checkCancellation()
                guard !UserDefaults.standard.bool(forKey: "lockEnabled") else { return stop(store) }
                let snapshot = WidgetProjection(options: current, candidates: candidates, locked: false,
                                                schemeEnabled: scheme) { images[$0] }
                try shared.publish(snapshot)
                let count = snapshot?.cards.count ?? 0
                let photos = snapshot?.cards.compactMap(\.thumbnail).count ?? 0
                status = "已更新 \(count) 条收藏和 \(photos) 张缩略图 · " + Date().formatted(date: .omitted, time: .shortened)
            } catch is CancellationError {
                return
            } catch {
                pending = nil
                do {
                    try shared.clear()
                    self.error = "无法更新小组件，已清空旧快照。请检查存储空间并重试。"
                } catch {
                    self.error = "小组件仍可能显示旧内容，请移除桌面组件并重试清空。"
                    store.alert = self.error
                }
            }
            running = false
            WidgetCenter.shared.reloadAllTimelines()
        }
    }

    /// Decode only local saved assets. Re-encode a small image without original EXIF.
    private nonisolated static func thumbnail(_ request: ThumbnailRequest) -> Data? {
        let base = request.base
        let assets = base.appendingPathComponent("assets").resolvingSymlinksInPath()
        guard assets.deletingLastPathComponent().standardizedFileURL.path == base.resolvingSymlinksInPath().path else { return nil }
        for relative in request.paths {
            let file = base.appendingPathComponent(relative).standardizedFileURL.resolvingSymlinksInPath()
            guard file.path.hasPrefix(assets.path + "/"),
                  let source = CGImageSourceCreateWithURL(file as CFURL, nil) else { continue }
            let params: [String: Any] = [kCGImageSourceCreateThumbnailFromImageAlways as String: true,
                                         kCGImageSourceCreateThumbnailWithTransform as String: true,
                                         kCGImageSourceThumbnailMaxPixelSize as String: 420]
            guard let image = CGImageSourceCreateThumbnailAtIndex(source, 0, params as CFDictionary) else { continue }
            guard let data = CFDataCreateMutable(nil, 0),
                  let destination = CGImageDestinationCreateWithData(data, UTType.jpeg.identifier as CFString, 1, nil)
            else { continue }
            let properties = [kCGImageDestinationLossyCompressionQuality as String: 0.78]
            CGImageDestinationAddImage(destination, image, properties as CFDictionary)
            guard CGImageDestinationFinalize(destination) else { continue }
            let count = CFDataGetLength(data)
            if count > 0, count <= WidgetProjection.imageLimit, let bytes = CFDataGetBytePtr(data) {
                return Data(bytes: bytes, count: count)
            }
        }
        return nil
    }
}

@MainActor
struct WidgetSettings: View {
    @EnvironmentObject private var store: Store
    @AppStorage("lockEnabled") private var protect = false
    @AppStorage("schemeEnabled") private var scheme = false
    @ObservedObject private var publisher = WidgetPublishing.shared
    @State private var draft = ClipWidgetOptions()
    @State private var confirm = false
    @State private var inspecting = false
    @State private var configuration: String?

    private var available: [Clip] { store.items.filter { draft.includeArchived || !$0.isArchived } }
    private var folders: [String] { Set(available.map(\.personal.collection)).filter { !$0.isEmpty }.sorted() }
    private var matches: Int { available.filter { WidgetCandidate(clip: $0).included(by: draft) }.count }

    var body: some View {
        Form {
            if store.localOnly {
                ContentUnavailableView("未连接共享空间", systemImage: "rectangle.slash",
                    description: Text("请核对主应用和小组件签名中的 App Group。"))
            } else {
                availability
                if !protect {
                    scopeSection
                    appearance
                    Section {
                        Button(publisher.options.enabled ? "应用当前设置并更新" : "允许共享并更新内容") {
                            draft.enabled = true
                            if draft.range != .picked { draft.picked = [] }
                            if draft.range != .folder { draft.folder = "" }
                            publisher.update(store, clips: store.clips, applying: draft)
                        }
                        .disabled(publisher.running || (draft.range == .picked && draft.picked.isEmpty) ||
                                  (draft.range == .folder && !folders.contains(draft.folder)))
                        if publisher.options.enabled {
                            Button("按已保存设置更新内容") { publisher.update(store, clips: store.clips) }
                                .disabled(publisher.running)
                        }
                    } footer: {
                        Text("所有已添加的小组件共用此配置。启用后收藏变更会更新共享快照，更新内容也可修复失效快照。")
                    }
                }
                Section {
                    Button("刷新系统组件配置") { inspect() }.disabled(inspecting)
                    if inspecting { ProgressView("正在读取") }
                    if let configuration { Text(configuration).font(.footnote) }
                    Button("停止共享并清空关联", role: .destructive) { confirm = true }
                } footer: {
                    Text("刷新仅重新查询系统中已添加的小组件。停止共享会移除本地组件快照和选择，不会删除收藏，也不会移除桌面组件。系统更新前可能短暂保留旧画面。")
                }
            }
        }
        .navigationTitle("小组件")
        .onAppear { draft = publisher.options }
        .confirmationDialog("停止共享并清空所有小组件关联？", isPresented: $confirm, titleVisibility: .visible) {
            Button("清空关联", role: .destructive) {
                publisher.stop(store)
                draft = publisher.options
            }
            Button("取消", role: .cancel) {}
        }
    }

    private var availability: some View {
        Section {
            if protect {
                Label("应用锁已启用，暂停提供内容。关闭应用锁后需重新选择并启用。", systemImage: "lock")
            } else {
                LabeledContent("共享状态", value: publisher.options.enabled ? "已启用" : "未共享")
            }
            if publisher.running { ProgressView("正在更新共享内容") }
            if let text = publisher.status { Text(text).foregroundStyle(.secondary) }
            if let error = publisher.error { Text(error).foregroundStyle(.red) }
        } footer: {
            Text("请在桌面的小组件库搜索“摘存”。首次使用需先打开应用。锁定设备时由系统隐藏组件内容，需正确配置小组件的数据保护权限。")
        }
    }

    private var scopeSection: some View {
        Section {
            Picker("范围", selection: $draft.range) {
                ForEach(ClipWidgetOptions.Range.allCases, id: \.self) { Text($0.rawValue).tag($0) }
            }
            Toggle("包含归档", isOn: $draft.includeArchived)
            if draft.range == .folder {
                Picker("文件夹", selection: $draft.folder) {
                    Text("请选择").tag("")
                    ForEach(folders, id: \.self) { Text($0).tag($0) }
                }
            }
            if draft.range == .picked {
                NavigationLink("选择收藏") {
                    List(available) { clip in
                        Button {
                            if !draft.picked.insert(clip.item).inserted { draft.picked.remove(clip.item) }
                        } label: {
                            Label(clip.displayTitle, systemImage: draft.picked.contains(clip.item) ? "checkmark.circle.fill" : "circle")
                        }
                    }
                    .overlay { if available.isEmpty { ContentUnavailableView("暂无收藏", systemImage: "bookmark") } }
                    .navigationTitle("关联收藏")
                }
            }
            Toggle("展示个人摘录首行", isOn: $draft.excerpts)
            Toggle("展示本机图片缩略图", isOn: $draft.images)
            LabeledContent("本次范围", value: "\(matches) 条")
        } header: {
            Text("展示内容")
        } footer: {
            Text("仅提供此范围内最近 50 条的标题、日期与条目标识，最多 10 张缩略图。隐藏项和回收站不会进入组件。足迹也仅统计此范围。")
        }
    }

    private var appearance: some View {
        Section {
            Picker("组件主题", selection: $draft.paper) {
                ForEach(ClipWidgetOptions.Paper.allCases, id: \.self) { Text($0.rawValue).tag($0) }
            }
            Picker("期望切换间隔", selection: $draft.interval) {
                ForEach(ClipWidgetOptions.Interval.allCases, id: \.self) { Text($0.label).tag($0) }
            }
            Toggle("点按打开对应收藏", isOn: $draft.openItem).disabled(!scheme)
            if !scheme { Text("需先开启 URL Scheme，关闭时仅启动应用。").font(.footnote) }
        } footer: {
            Text("每日回顾与足迹按本地日历换日。实际刷新时间由系统安排。小号组件点按时打开首条。")
        }
    }

    private func inspect() {
        inspecting = true
        WidgetCenter.shared.getCurrentConfigurations { result in
            let text: String
            switch result {
            case .success(let widgets):
                let counts = Dictionary(grouping: widgets, by: \.kind)
                let installed = ClipWidgetKind.allCases.compactMap { kind in
                    counts[kind.identifier].map { "\(kind.name) × \($0.count)" }
                }
                text = installed.isEmpty ? "系统尚未添加摘存小组件。" : installed.joined(separator: "、")
            case .failure: text = "无法读取系统配置，请稍后重试。"
            }
            Task { @MainActor in
                configuration = text
                inspecting = false
            }
        }
    }
}
