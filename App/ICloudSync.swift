import SwiftUI
import Combine
import ClipCore

private enum SyncPreference {
    static let account = "library.iCloud.accountConsent"
    static let images = "library.iCloud.webImages"
    static let container = (Bundle.main.object(forInfoDictionaryKey:"ClipFlowICloudContainer") as? String) ?? ""
    static var configured: Bool { container.hasPrefix("iCloud.") && !container.contains("$") }
}

@MainActor private final class SyncSession: ObservableObject {
    static let shared = SyncSession()
    @Published var message = ""
    @Published var report: ICloudReport?
    @Published var job: Task<Void,Never>?
    private var debounce: Task<Void,Never>?
    private var remoteCheck: Task<Void,Never>?
    private var synced: [UUID:Personal] = [:]

    private func revision(_ clips: [Clip]) -> [UUID:Personal] {
        var result: [UUID:Personal] = [:]
        for clip in clips {
            var value = clip.personal
            value.readAt = nil
            result[clip.id] = value
        }
        return result
    }

    func changed(_ clips:[Clip], store:Store, consent:String, images:Bool) {
        debounce?.cancel()
        guard !consent.isEmpty, revision(clips) != synced else { return }
        debounce = Task { @MainActor in
            do { try await Task.sleep(for:.seconds(2)) } catch { return }
            if let job { await job.value }
            guard !Task.isCancelled, !store.clips.isEmpty,
                  revision(store.clips) != synced,
                  UserDefaults.standard.string(forKey:SyncPreference.account) == consent else { return }
            debounce = nil
            run(store,consent:consent,images:images)
        }
    }

    // More than one window, or a burst of file-provider notifications, can
    // refer to the same change. Never interrupt a transfer to start another.
    func remoteChanged(store: Store, consent: String) {
        remoteCheck?.cancel()
        remoteCheck = Task { @MainActor in
            do { try await Task.sleep(for:.seconds(2)) } catch { return }
            if let job { await job.value }
            guard !Task.isCancelled, !consent.isEmpty,
                  UserDefaults.standard.string(forKey:SyncPreference.account) == consent else { return }
            remoteCheck = nil
            run(store,consent:consent,images:UserDefaults.standard.bool(forKey:SyncPreference.images))
        }
    }

    func cancel() {
        remoteCheck?.cancel()
        debounce?.cancel()
        job?.cancel()
    }

    func stop() {
        cancel()
        synced = [:]
        report = nil
        message = "同步已暂停。本机和 iCloud 中的既有资料保留。"
    }

    func run(_ store: Store, consent: String, images: Bool, resolution: ICloudResolution? = nil, evict: Bool = false) {
        guard job == nil, SyncPreference.configured, !consent.isEmpty else { return }
        debounce?.cancel()
        message = evict ? "正在核对可释放的副本…" : "正在检查 iCloud 中的版本…"
        job = Task { @MainActor in
            defer { job = nil }
            do {
                if evict {
                    let count = try await store.library.evictICloudWebCopies(container:SyncPreference.container,consent:consent)
                    try Task.checkCancellation()
                    message = "已请求释放 \(count) 份已上传的设备缓存。"
                    return
                }
                let before = revision(store.clips)
                let result = try await store.library.syncICloud(container:SyncPreference.container,consent:consent,
                                                                webImages:images,decision:resolution)
                try Task.checkCancellation()
                report = result
                message = "上次检查 \(Date.now.formatted())"
                if result.imported + result.edits > 0 { try await store.refresh() }
                // Only acknowledge what was in the library before the exchange.
                // An edit queued behind the library actor must get a fresh pass.
                synced = before
                if before != revision(store.clips) {
                    changed(store.clips,store:store,consent:consent,images:images)
                }
            } catch is CancellationError {
                message = "已停止本次操作。已完成的写入会保留。"
            } catch let error as ICloudAccountUnavailable {
                stop()
                UserDefaults.standard.set("",forKey:SyncPreference.account)
                message = error.localizedDescription
            } catch {
                message = "操作中断，可重试。\(error.localizedDescription)"
            }
        }
    }
}

@MainActor struct ICloudLibrarySync: ViewModifier {
    @EnvironmentObject private var store: Store
    @Environment(\.scenePhase) private var phase
    @AppStorage(SyncPreference.account) private var consent = ""
    @AppStorage(SyncPreference.images) private var images = false

    @State private var query = NSMetadataQuery()

    private var notifications: AnyPublisher<Notification,Never> {
        let center = NotificationCenter.default
        return center.publisher(for:.NSMetadataQueryDidUpdate,object:query)
            .merge(with:center.publisher(for:.NSMetadataQueryDidFinishGathering,object:query))
            .receive(on:DispatchQueue.main)
            .eraseToAnyPublisher()
    }

    private func observeDrive() {
        guard !query.isStarted else { return }
        query.searchScopes = [NSMetadataQueryUbiquitousDataScope]
        query.predicate = NSCompoundPredicate(orPredicateWithSubpredicates:
            ["base_","web_","edit_"].map { NSPredicate(format:"%K BEGINSWITH %@",NSMetadataItemFSNameKey,$0) })
        query.notificationBatchingInterval = 2
        _ = query.start()
    }

    func body(content: Content) -> some View {
        let active = phase == .active && !consent.isEmpty && SyncPreference.configured
        return content
            .task(id: active) {
                if active {
                    observeDrive()
                    SyncSession.shared.run(store,consent:consent,images:images)
                } else if query.isStarted { query.stop() }
            }
            .onChange(of: phase) { _, value in
                if value == .background { SyncSession.shared.cancel() }
            }
            .onReceive(notifications) { _ in
                if active { SyncSession.shared.remoteChanged(store:store,consent:consent) }
            }
            .onDisappear {
                if query.isStarted { query.stop() }
                if phase != .active { SyncSession.shared.cancel() }
            }
            .onReceive(store.$clips) { clips in
                if active { SyncSession.shared.changed(clips,store:store,consent:consent,images:images) }
            }
            .onReceive(NotificationCenter.default.publisher(for:.NSUbiquityIdentityDidChange).receive(on:DispatchQueue.main)) { _ in
                if !consent.isEmpty {
                    consent = ""
                    SyncSession.shared.stop()
                }
            }
    }
}

@MainActor struct ICloudSyncPanel: View {
    @EnvironmentObject private var store: Store
    @ObservedObject private var session = SyncSession.shared
    @AppStorage(SyncPreference.account) private var consent = ""
    @AppStorage(SyncPreference.images) private var images = false
    @State private var confirming = false
    @State private var checking = false
    @State private var decision: ICloudResolution?
    @State private var warning = false

    var body: some View {
        List {
            Section {
                Toggle("iCloud 云盘同步", isOn: Binding(
                    get: { !consent.isEmpty },
                    set: { value in
                        if value { confirming = true }
                        else { consent = ""; session.stop() }
                    }
                )).disabled(checking || (consent.isEmpty && (!SyncPreference.configured || session.job != nil)))
                Toggle("同步网页图片", isOn: $images)
                    .disabled(consent.isEmpty || session.job != nil)
                    .onChange(of: images) { _, value in
                        session.run(store,consent:consent,images:value)
                    }
                if !SyncPreference.configured {
                    Text("此构建尚未配置 iCloud Documents 容器。可在“文件连接”中手动另存副本。")
                        .foregroundStyle(.secondary)
                }
            } header: {
                Text("当前 Apple 账号")
            } footer: {
                Text("启用后在进入前台及收藏、编辑后交换收藏版本及原评论、编辑、笔记、整理信息、识别文本、已导入的照片和文件。网页图片包括网络来源的封面、头像与评论图，默认关闭。仅双方都同步这些图片时才能接收完整版本。")
            }

            Section {
                if checking || session.job != nil { ProgressView("处理中…") }
                if !session.message.isEmpty { Text(session.message) }
                if let result = session.report {
                    LabeledContent("写入容器文件", value: "\(result.published)")
                    LabeledContent("接收快照", value: "\(result.imported)")
                    LabeledContent("更新个人资料", value: "\(result.edits)")
                    LabeledContent("等待下载或关联版本", value: "\(result.pending)")
                    LabeledContent("系统尚未确认上传", value: "\(result.unconfirmed)")
                    if let issue = result.issues.first {
                        Text("保留 \(result.issues.count) 个未处理问题。\(issue)").foregroundStyle(.secondary)
                    }
                }
                if let job = session.job {
                    Button("取消本次操作",role:.cancel) { session.cancel() }.disabled(job.isCancelled)
                } else {
                    Button("立即同步或重试") { session.run(store,consent:consent,images:images) }
                        .disabled(consent.isEmpty)
                }
            } header: {
                Text("检查结果")
            } footer: {
                Text("文件写入后由系统安排网络传输。关闭同步不会删除已有云端副本。回收站、删除操作、分类定义、智能筛选、规则、搜索索引、备份及 115 队列不参与同步。")
            }

            if let conflicts = session.report?.conflicts, !conflicts.isEmpty {
                Section("个人资料有不同版本") {
                    ForEach(conflicts) { conflict in
                        DisclosureGroup(conflict.title) {
                            option("保留本机", value:conflict.local, choice:conflict.resolve())
                            ForEach(conflict.alternatives) { version in
                                option("采用版本 \(version.id.prefix(8))",value:version.value,
                                       choice:conflict.resolve(using:version))
                            }
                        }
                    }
                }.disabled(session.job != nil || consent.isEmpty)
            }
            Section {
                Button("释放本机网页图片同步缓存") {
                    session.run(store,consent:consent,images:images,evict:true)
                }.disabled(consent.isEmpty || session.job != nil)
            } footer: {
                Text("仅请求系统移除已确认上传、没有冲突的本机交换文件缓存。保留资料库原件与云端文件。")
            }
        }
        .navigationTitle("iCloud 同步")
        .confirmationDialog("允许向当前 iCloud 账号同步资料？",isPresented:$confirming,titleVisibility:.visible) {
            Button("开启同步") { enable() }
            Button("取消",role:.cancel) {}
        } message: {
            Text("其他使用此账号和容器的设备可以读取你的历史版本、照片、附件和私人笔记。网页图片\(images ? "也会同步" : "暂不同步")。账号变更需重新同意。")
        }
        .confirmationDialog("使用所选个人资料版本？",isPresented:$warning,titleVisibility:.visible,presenting:decision) { choice in
            Button("确认并同步") { session.run(store,consent:consent,images:images,resolution:choice) }
            Button("取消",role:.cancel) {}
        } message: { _ in
            Text("所选版本会更新笔记、编辑、标签和文件夹，并传给其他设备。冲突分支的历史仍保留。")
        }
    }

    private func option(_ label:String, value:Personal, choice:ICloudResolution) -> some View {
        DisclosureGroup(label) {
            VStack(alignment:.leading,spacing:8) {
                Text("\(value.collection) · \(value.tags)")
                if let title = value.titleOverride { Text(title) }
                if let author = value.authorOverride { Text(author) }
                if let body = value.bodyOverride { Text(body) }
                if let space = value.space { Text(space) }
                if let albums = value.albums { Text(albums.joined(separator:"、")) }
                Text("笔记\n\(value.notes)")
                Text("摘录\n\(value.highlights)")
                Text("\(value.starred == true ? "已星标" : "未星标") · \(value.archived == true ? "已归档" : "未归档") · \(value.hidden == true ? "已隐藏" : "可见")")
            }.font(.callout).textSelection(.enabled)
            Button(label) { decision = choice; warning = true }
        }
    }

    private func enable() {
        checking = true
        Task { @MainActor in
            defer { checking = false }
            do { consent = try await store.library.iCloudConsent(container:SyncPreference.container) }
            catch { session.message = error.localizedDescription }
        }
    }
}
