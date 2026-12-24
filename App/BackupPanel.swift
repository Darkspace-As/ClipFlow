import SwiftUI
import UniformTypeIdentifiers
import ClipCore

private enum BackupPreference {
    static let enabled = "library.automaticBackup.enabled"
    static let error = "library.automaticBackup.error"
    static let refresh = "library.automaticBackup.refresh"
}

private struct BackupActivityKey: EnvironmentKey { static let defaultValue = false }
private extension EnvironmentValues {
    var automaticBackupRunning: Bool {
        get { self[BackupActivityKey.self] }
        set { self[BackupActivityKey.self] = newValue }
    }
}

struct AutomaticLibraryBackup: ViewModifier {
    @EnvironmentObject private var store: Store
    @Environment(\.scenePhase) private var phase
    @AppStorage(BackupPreference.enabled) private var enabled = false
    @AppStorage(BackupPreference.error) private var lastError = ""
    @AppStorage(BackupPreference.refresh) private var refresh = ""
    @State private var running = false

    func body(content: Content) -> some View {
        let active = enabled && phase == .active && !store.clips.isEmpty
        return content.environment(\.automaticBackupRunning, running)
            .task(id: active) {
                guard active else { return }
                running = true
                defer { running = false }
                do {
                    if try await store.library.automaticBackupIfDue() { refresh = UUID().uuidString }
                    lastError = ""
                } catch is CancellationError {
                    // Returning to the foreground schedules a new check.
                } catch {
                    lastError = error.localizedDescription
                    refresh = UUID().uuidString
                }
            }
    }
}

struct BackupPanel: View {
    @EnvironmentObject private var store: Store
    @Environment(\.automaticBackupRunning) private var running
    @AppStorage(BackupPreference.enabled) private var enabled = false
    @AppStorage(BackupPreference.error) private var lastError = ""
    @AppStorage(BackupPreference.refresh) private var refresh = ""
    @State private var copies: [LocalBackup] = []
    @State private var removing: LocalBackup?
    @State private var job: Task<Void, Never>?
    @State private var status = ""
    @State private var output: URL?
    @State private var moving = false
    @State private var importing = false
    @State private var selected: URL?
    @State private var confirm = false

    var body: some View {
        List {
            Section {
                LabeledContent("收藏（含回收站）", value: "\(Set(store.clips.map(\.item)).count) 条")
                LabeledContent("历史快照", value: "\(store.clips.count) 份")
                if output != nil {
                    Button("继续选择保存位置") { moving = true }
                    Button("丢弃临时备份", role: .destructive) {
                        clearOutput()
                        status = "已丢弃临时备份，收藏不变。"
                    }
                } else {
                    Button(action: prepare) {
                        Label("创建整库备份", systemImage: "archivebox")
                    }.disabled(job != nil || running || store.clips.isEmpty)
                }
            } header: {
                Text("资料库")
            } footer: {
                Text("备份所有版本、已下载的附件、原评论、人工编辑、笔记、摘录、整理信息和规则。未加密，请保存在可信位置。不含收件箱、上传队列、登录凭据或设备偏好。")
            }

            automaticCopies

            Section {
                Button {
                    importing = true
                } label: {
                    Label("选择备份 ZIP", systemImage: "arrow.counterclockwise")
                }
                .disabled(job != nil || running || output != nil)
            } header: {
                Text("合并恢复")
            } footer: {
                Text("只添加缺少的快照，保留现有个人编辑。编号相同但内容不同会中止。仅选择自己创建的整库备份。单条和批量 Markdown 导出包不能在这里恢复。")
            }

            if !status.isEmpty {
                Section("进度") {
                    if let job {
                        ProgressView(status)
                        Button("取消操作", role: .cancel) {
                            status = "正在安全取消…"
                            job.cancel()
                        }.disabled(job.isCancelled)
                    } else {
                        Text(status).textSelection(.enabled)
                    }
                }
            }
        }
        .navigationTitle("备份与恢复")
        .task(id: refresh) {
            do { copies = try await store.library.automaticBackups() }
            catch { status = "无法列出本机备份。\(error.localizedDescription)" }
        }
        .fileMover(isPresented: $moving, file: output) { result in
            switch result {
            case .success(let url):
                status = "备份已保存到 \(url.lastPathComponent)。"
                clearOutput()
            case .failure(let error):
                status = "无法保存，请更换位置后重试。\(error.localizedDescription)"
            }
        }
        .fileImporter(isPresented: $importing, allowedContentTypes: [.zip]) { result in
            switch result {
            case .success(let url):
                selected = url
                confirm = true
            case .failure(let error):
                status = "无法读取备份，请重新选择。\(error.localizedDescription)"
            }
        }
        .confirmationDialog("合并备份到当前资料库？", isPresented: $confirm, titleVisibility: .visible, presenting: selected) { url in
            Button("仅恢复收藏") { restore(url, includeRules: false) }
            Button("恢复收藏与停用的规则") { restore(url, includeRules: true) }
            Button("取消", role: .cancel) { selected = nil }
        } message: { url in
            Text("\(url.lastPathComponent)\n合并包括回收站。规则仅在本机没有规则文件时导入，导入后全部停用。")
        }
    }

    private var automaticCopies: some View {
        Section {
            Toggle("每日自动备份", isOn: $enabled).disabled(job != nil)
            if running { ProgressView("正在检查本机备份…") }
            if enabled && !lastError.isEmpty {
                Text("自动备份遇到问题。\(lastError)").foregroundStyle(.secondary)
                Button("重试自动备份") {
                    run("正在重新检查…") {
                        do {
                            let created = try await store.library.automaticBackupIfDue()
                            lastError = ""
                            refresh = UUID().uuidString
                            return created ? "本机副本已保存。" : "今天已有自动备份。"
                        } catch {
                            if !(error is CancellationError) { lastError = error.localizedDescription }
                            throw error
                        }
                    }
                }.disabled(running || job != nil || store.clips.isEmpty)
            }
            if copies.isEmpty && !running {
                Text("暂无自动备份").foregroundStyle(.secondary)
            }
            ForEach(copies) { copy in
                Menu {
                    Button("合并恢复") {
                        selected = copy.url
                        confirm = true
                    }
                    Button("核对校验和") {
                        run("正在逐项验证备份…") {
                            try await store.library.verifyBackup(copy.url)
                            return "文件大小、CRC 和 SHA-256 校验通过。恢复时还会核对快照和附件关系。"
                        }
                    }
                    ShareLink(item: copy.url) { Label("导出备份", systemImage: "square.and.arrow.up") }
                    Button("删除这份自动备份", role: .destructive) { removing = copy }
                } label: {
                    LabeledContent(copy.created.formatted(date: .abbreviated, time: .shortened)) {
                        Text(ByteCountFormatter.string(fromByteCount: Int64(copy.bytes), countStyle: .file))
                        Image(systemName: "ellipsis.circle")
                    }
                }
                .disabled(job != nil || running || output != nil)
            }
        } header: {
            Text("本机副本")
        } footer: {
            Text("开启后，在资料库非空时每天首次进入前台检查一次。保留最近 3 份，新副本校验通过才移除最早的一份。关闭不会删除副本。卸载应用可能丢失本机副本，请另存重要备份。")
        }
        .confirmationDialog("删除这份本机备份？", isPresented: Binding(
            get: { removing != nil }, set: { if !$0 { removing = nil } }
        ), titleVisibility: .visible, presenting: removing) { copy in
            Button("永久删除备份", role: .destructive) {
                run("正在移除备份…") {
                    try await store.library.removeAutomaticBackup(copy.id)
                    refresh = UUID().uuidString
                    return "已删除选定副本，收藏不变。"
                }
            }
            Button("取消", role: .cancel) {}
        } message: { copy in
            Text("\(copy.created.formatted()) 的备份将被永久删除，资料库和另存的备份不受影响。")
        }
    }

    private func run(_ message: String, _ work: @escaping @MainActor () async throws -> String) {
        guard job == nil else { return }
        status = message
        job = Task { @MainActor in
            defer { job = nil }
            do { status = try await work() }
            catch is CancellationError { status = "已取消。" }
            catch { status = "操作未完成。\(error.localizedDescription)" }
        }
    }

    private func clearOutput() {
        if let output {
            // Only remove the private staging directory, never the chosen destination.
            try? FileManager.default.removeItem(at: output.deletingLastPathComponent())
            self.output = nil
        }
    }

    private func prepare() {
        guard job == nil else { return }
        status = "正在核对快照并打包附件…"
        job = Task { @MainActor in
            defer { job = nil }
            do {
                output = try await store.library.makeBackup()
                status = "临时备份已生成，请选择保存位置。"
                moving = true
            } catch is CancellationError {
                status = "创建已取消。"
            } catch {
                status = "未生成备份。\(error.localizedDescription)"
            }
        }
    }

    private func restore(_ url: URL, includeRules: Bool) {
        guard job == nil else { return }
        status = "正在校验文件并合并收藏…"
        job = Task { @MainActor in
            let access = url.startAccessingSecurityScopedResource()
            defer {
                if access { url.stopAccessingSecurityScopedResource() }
                selected = nil
                job = nil
            }
            do {
                let report = try await store.library.restoreBackup(url, includeRules: includeRules)
                status = "新增快照 \(report.added) 份，跳过相同快照 \(report.existing) 份，保留本机个人记录 \(report.keptPersonal) 条。"
                if includeRules { status += " 导入并停用规则 \(report.disabledRules) 条。" }
                do { try await store.refresh() }
                catch { status += " 恢复已提交，请重新打开资料库。\(error.localizedDescription)" }
            } catch is CancellationError {
                status = "恢复已取消。"
            } catch {
                status = "恢复未完成。\(error.localizedDescription)"
            }
        }
    }
}
