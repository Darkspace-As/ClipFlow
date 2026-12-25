import SwiftUI
import UIKit
import Combine
import CoreImage.CIFilterBuiltins
import Intake
import ClipCore

@MainActor final class Cloud:ObservableObject {
    let configured: Bool
    private let auth:OAuth115
    let drive:Drive115
    let box:Outbox
    @Published var connected = false
    @Published var jobs:[Job] = []
    @Published var running:UUID?
    @Published private(set) var preparing = false
    @Published private(set) var batchStatus = ""
    @Published var qr:UIImage?
    @Published var status = ""
    @Published var directory:String {
        didSet { UserDefaults.standard.set(directory,forKey:"drive.directory") }
    }
    private var transfer:Task<Void,Never>?
    private var login:Task<Void,Never>?
    init() {
        let key = (Bundle.main.object(forInfoDictionaryKey:"DriveAppID") as? String ?? "")
            .trimmingCharacters(in:.whitespacesAndNewlines)
        configured = !key.isEmpty && !key.hasPrefix("$(")
        auth = OAuth115(appID:key)
        drive = Drive115(auth:auth)
        box = Outbox(root:URL.applicationSupportDirectory,drive:drive)
        directory = UserDefaults.standard.string(forKey:"drive.directory") ?? "0"
        Task { await refresh() }
    }
    func refresh() async {
        do {
            jobs = try await box.jobs()
            if configured { connected = try await auth.connected() }
            else { connected = false }
        } catch { status = "请解锁设备，检查本地空间或重新授权。" }
    }
    func authorize() {
        guard configured else { return }
        login?.cancel()
        status = "正在取得二维码"
        login = Task {
            do {
                let challenge = try await auth.begin()
                try Task.checkCancellation()
                let filter = CIFilter.qrCodeGenerator()
                filter.message = Data(challenge.qr.utf8)
                guard let output = filter.outputImage?.transformed(by:.init(scaleX:8,y:8)),
                      let cg = CIContext().createCGImage(output,from:output.extent) else { throw Problem("二维码生成失败，请重试。") }
                qr = UIImage(cgImage:cg)
                status = "请在 115 客户端扫码并确认"
                try await auth.wait(challenge) { [weak self] in await self?.didScan() }
                status = "已授权，请确认归档目录"
                directory = "0"
            } catch {
                if !Task.isCancelled { status = (error as? Problem)?.message ?? "授权失败，请检查应用权限或重新授权。" }
            }
            if !Task.isCancelled { qr = nil; await refresh() }
        }
    }
    private func didScan() { status = "已扫码，等待确认" }
    func cancelLogin() { login?.cancel(); qr = nil; status = "已停止等待" }
    func disconnect() {
        cancelLogin()
        pause()
        Task {
            do { try await auth.forget(); connected = false; directory = "0"; status = "已移除本机凭据" }
            catch { status = "移除失败，请解锁设备后重试。" }
        }
    }
    func enqueue(_ clip:Clip, store:Store) {
        guard configured else { store.alert = "115 待配置，仍可导出到本机。"; return }
        guard connected else { store.alert = "请先在设置中连接 115 并选择归档目录。"; return }
        guard !preparing else { store.alert = "请等待本批归档准备完成。"; return }
        let target = directory
        store.perform {
            let grant = try await self.auth.grantID()
            let url = try await store.library.export(clip,zipped:true)
            defer { try? FileManager.default.removeItem(at:url.deletingLastPathComponent()) }
            let job = try await self.box.enqueue(clip,archive:url,parent:target,expectedGrant:grant)
            await self.refresh()
            if self.running == nil { self.start(job,store:store) }
            else { store.alert = "已加入 115 队列，可在任务页继续。" }
        }
    }
    // User-selected snapshots only. Pin both account grant and destination for
    // the whole batch. Never retry an old failed job or start a download here.
    func enqueueBatch(_ clips:[Clip],store:Store) {
        guard !clips.isEmpty, !preparing, running == nil else { return }
        guard configured && connected else {
            store.alert = configured ? "请先连接 115 并选择归档目录。" : "115 待配置，仍可导出到本机。"
            return
        }
        let target = directory
        preparing = true
        batchStatus = "准备归档 · \(clips.count) 份"
        store.notice = "正在准备归档，可在任务页暂停"
        transfer = Task {
            var pending = [Job]()
            var skipped = 0
            defer { preparing = false; batchStatus = "" }
            do {
                let grant = try await auth.grantID()
                for (index,clip) in clips.enumerated() {
                    try Task.checkCancellation()
                    batchStatus = "准备归档 · \(index + 1)/\(clips.count)"
                    let url = try await store.library.exportForUpload(clip)
                    defer { try? FileManager.default.removeItem(at:url.deletingLastPathComponent()) }
                    try Task.checkCancellation()
                    let job = try await box.enqueue(clip,archive:url,parent:target,expectedGrant:grant,reuse:true)
                    if job.state == .queued && job.message == nil { pending.append(job) }
                    else { skipped += 1 }
                }
                await refresh()
                try Task.checkCancellation()
                if pending.isEmpty {
                    store.alert = "已有相同内容的任务 \(skipped) 份，未重复创建。请在任务页查看状态。"
                } else {
                    resumeQueue(pending,store:store,skipped:skipped)
                }
            } catch {
                await refresh()
                let reason = Task.isCancelled ? "已停止准备" : ((error as? Problem)?.message ?? "准备中断，请检查存储空间和授权。")
                store.alert = "\(reason) · \(pending.count) 份已排队，可在任务页继续。"
            }
        }
    }
    func resumeQueue(_ queue:[Job],store:Store,skipped:Int = 0) {
        guard let first = queue.first, running == nil, connected else { return }
        running = first.id
        transfer = Task {
            defer { running = nil; batchStatus = "" }
            var committed = 0
            do {
                for job in queue {
                    try Task.checkCancellation()
                    running = job.id
                    batchStatus = "正在上传 · \(committed + 1)/\(queue.count)"
                    try await box.run(job.id)
                    committed += 1
                    await refresh()
                }
                store.alert = "本批提交 \(committed) 份，跳过已有任务 \(skipped) 份。请逐条取回核验。"
            } catch {
                await refresh()
                let reason = Task.isCancelled ? "已暂停" : ((error as? Problem)?.message ?? "传输中断，请检查网络和授权。")
                store.alert = "\(reason) · 本批已提交 \(committed) 份，剩余任务可手动继续。"
            }
        }
    }
    func pause() { transfer?.cancel() }
    func start(_ job:Job,store:Store) {
        guard configured, running == nil, !preparing else { return }
        running = job.id
        transfer = Task {
            let monitor = Task {
                while !Task.isCancelled {
                    await refresh()
                    try? await Task.sleep(for:.seconds(1))
                }
            }
            defer { monitor.cancel(); running = nil }
            do {
                if job.state == .sent || job.state == .verified {
                    let c = try await box.verify(job.id,into:store.library)
                    try await store.refresh()
                    store.alert = "取回并核验成功 · " + c.title
                } else {
                    try await box.run(job.id)
                    store.alert = "已提交至 115，请在任务页取回验证。"
                }
            } catch {
                if !Task.isCancelled { store.alert = (error as? Problem)?.message ?? "115 任务中断，请检查网络或重新授权后重试。" }
            }
            await refresh()
        }
    }
}

struct CloudSettings:View {
    @EnvironmentObject private var cloud:Cloud
    var body:some View {
        Form {
            Section("OAuth 2.0 · 115") {
                if !cloud.configured {
                    Label("115 待配置",systemImage:"gearshape")
                    Text("此版本未配置 115 AppID。仍可在本机保存、搜索和导出 ZIP。")
                        .foregroundStyle(.secondary)
                } else if cloud.connected {
                    NavigationLink("浏览网盘与选择目录") { Directories(id:"0",title:"115 网盘") }
                    LabeledContent("归档目录 ID",value:cloud.directory)
                    Button("移除本机授权",role:.destructive) { cloud.disconnect() }
                } else {
                    Button("开始扫码授权") { cloud.authorize() }
                    if let qr = cloud.qr {
                        Image(uiImage:qr).interpolation(.none).resizable().scaledToFit().padding()
                            .background(.white).accessibilityLabel("115 授权二维码")
                    }
                    Button("取消等待") { cloud.cancelLogin() }
                    Text("当前仅接入官方设备扫码流程。同一部 iPhone 上完成授权仍待实机验证。").font(.footnote)
                }
                if !cloud.status.isEmpty { Text(cloud.status) }
            }
            Section {
                Text("仅主动选择上传的快照会发送到 115，包括附件、个人笔记及标签。移除本机凭据不会删除远端文件，请在 115 端管理授权。")
            }
        }.navigationTitle("115 网盘")
        .onDisappear { if cloud.qr != nil { cloud.cancelLogin() } }
    }
}
@MainActor struct Directories:View {
    let id:String
    let title:String
    @EnvironmentObject private var cloud:Cloud
    @EnvironmentObject private var store:Store
    @State private var name = ""
    @State private var files:[Remote] = []
    var body:some View {
        List {
            Section {
                Button(cloud.directory == id ? "当前归档目录" : "设为归档目录") { cloud.directory = id }
                TextField("新文件夹名称",text:$name)
                Button("创建文件夹") {
                    store.perform {
                        _ = try await cloud.drive.create(name,in:id)
                        name = ""
                        try await reload()
                    }
                }.disabled(name.isEmpty)
                if files.contains(where: { $0.name == "complete.json" }) {
                    Button("取回并导入本机") {
                        store.perform {
                            _ = try await cloud.box.recover(folder:id,into:store.library)
                            try await store.refresh()
                            store.alert = "取回校验通过，已导入资料库。"
                        }
                    }
                }
            }
            ForEach(files) { file in
                if file.folder {
                    NavigationLink { Directories(id:file.id,title:file.name) } label: { Label(file.name,systemImage:"folder") }
                } else { Label(file.name,systemImage:"doc").foregroundStyle(.secondary) }
            }
        }.navigationTitle(title)
        .task { await refreshDirectory() }
        .refreshable { await refreshDirectory() }
    }
    private func refreshDirectory() async {
        do { try await reload() }
        catch is CancellationError { return }
        catch { if !Task.isCancelled { store.alert = error.localizedDescription } }
    }
    private func reload() async throws {
        let results = try await cloud.drive.list(id)
        try Task.checkCancellation()
        files = results
    }
}
struct CloudTasks:View {
    @EnvironmentObject private var cloud:Cloud
    @EnvironmentObject private var store:Store
    var body:some View {
        Section("115 单向归档") {
            if !cloud.configured { Text("115 待配置").foregroundStyle(.secondary) }
            else if cloud.jobs.isEmpty { Text("暂无网盘任务").foregroundStyle(.secondary) }
            if !cloud.batchStatus.isEmpty {
                HStack {
                    Text(cloud.batchStatus)
                    Spacer()
                    Button("暂停本批") { cloud.pause() }
                }
            } else if cloud.connected && cloud.running == nil && !cloud.preparing {
                let queued = cloud.jobs.filter { $0.state == .queued && $0.message == nil }
                if queued.count > 1 {
                    Button("按原目录继续 \(queued.count) 份待上传归档") {
                        cloud.resumeQueue(Array(queued.reversed()),store:store)
                    }
                }
            }
            ForEach(cloud.jobs) { job in
                VStack(alignment:.leading,spacing:7) {
                    Text(job.title).font(.headline)
                    Text(job.state.rawValue + " · \(job.count)/2 文件").font(.subheadline)
                    if job.bytes > 0 { Text("已确认分片 \(job.bytes.formatted(.byteCount(style:.file)))").font(.caption) }
                    if let problem = job.message { Text(problem).font(.caption).foregroundStyle(.orange) }
                    if cloud.running == job.id {
                        ProgressView()
                        if cloud.batchStatus.isEmpty { Button("暂停传输") { cloud.pause() } }
                    } else {
                        Button(job.state == .sent || job.state == .verified ? "取回校验与导入" : "继续上传") {
                            cloud.start(job,store:store)
                        }.disabled(cloud.preparing || cloud.running != nil || !cloud.connected)
                    }
                }
            }
        }.task { await cloud.refresh() }
    }
}
