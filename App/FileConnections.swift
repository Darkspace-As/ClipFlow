import SwiftUI
import UniformTypeIdentifiers
import ClipCore

struct FileConnections: View {
    @EnvironmentObject private var store: Store
    @State private var backup = false
    @State private var snapshot: UUID?
    @State private var directory: URL?
    @State private var picking = false
    @State private var confirming = false
    @State private var conflict = false
    @State private var status = ""
    @State private var receipt: DeliveryReceipt?
    @State private var job: Task<Void, Never>?

    private var clip: Clip? { store.items.first { $0.id == snapshot } }
    private var source: FileDelivery? {
        if backup { return .libraryBackup }
        return clip.map { .markdown(item: $0.item, snapshot: $0.id) }
    }

    var body: some View {
        List {
            Section {
                Picker("写入格式", selection: $backup) {
                    Text("Obsidian · Markdown").tag(false)
                    Text("iCloud 云盘 · 整库副本").tag(true)
                }
                if backup {
                    LabeledContent("包含回收站和历史版本", value: "\(store.clips.count) 份")
                } else {
                    NavigationLink {
                        DeliveryPicker(snapshot: $snapshot)
                    } label: {
                        LabeledContent("收藏", value: clip?.displayTitle ?? "请选择")
                    }
                }
            } header: {
                Text("手动写入")
            } footer: {
                if backup {
                    Text("请在“文件”中选择 iCloud 云盘文件夹，也可选其他位置。内容为未加密的整库 ZIP，含私人笔记、附件和规则，可在“备份与恢复”中导入。此处不会自动同步或检查云端上传进度。")
                } else {
                    Text("选择 Obsidian 仓库或其中一个文件夹。写入 Markdown 全文、附件、评论、个人编辑和元数据。进入 ClipFlow 子目录打开 article.md。不会改动仓库设置。")
                }
            }
            .disabled(job != nil)

            Section {
                if let directory {
                    LabeledContent("本次目标", value: directory.lastPathComponent)
                }
                Button {
                    picking = true
                } label: {
                    Label(directory == nil ? "选择文件夹" : "更换文件夹", systemImage: "folder")
                }
                if directory != nil {
                    Button("取消本次选择") {
                        directory = nil
                        reset()
                    }
                }
                Button(conflict ? "保留对方文件，另存副本" : (backup ? "写入整库副本" : "写入 Markdown")) {
                    confirming = true
                }
                .disabled(source == nil || directory == nil || store.clips.isEmpty)
                if conflict {
                    Button("重新核对原位置") { send(alongside: false) }
                }
            } header: {
                Text("目标文件夹")
            } footer: {
                Text("每次写入只在操作期间访问所选文件夹。重试会复用内容相同的副本。内容改变时另建版本，保留你在外部做过的修改。")
            }
            .disabled(job != nil)

            if !status.isEmpty {
                Section("本次操作") {
                    if let job {
                        ProgressView(status)
                        Button("取消", role: .cancel) {
                            status = "正在停止，请稍候…"
                            job.cancel()
                        }.disabled(job.isCancelled)
                    } else {
                        Text(status).textSelection(.enabled)
                    }
                }
            }

            if let receipt {
                Section {
                    LabeledContent("上次校验", value: receipt.checked.formatted())
                    LabeledContent("文件夹", value: receipt.folder)
                    LabeledContent("提供方", value: receipt.ubiquitous ? "系统识别为 iCloud" : "系统文件夹，未确认 iCloud")
                    Text(receipt.path).font(.footnote.monospaced()).textSelection(.enabled)
                } header: {
                    Text(backup ? "最近的整库副本" : "本条收藏最近的写入记录")
                } footer: {
                    Text("此记录仅表示当时文件核验通过。文件提供方负责后续上传，返回这里不会自动访问该位置。")
                }
            }
        }
        .navigationTitle("文件连接")
        .task(id: source) {
            receipt = nil
            guard let source else { return }
            do {
                let result = try await store.library.lastDelivery(source)
                if !Task.isCancelled { receipt = result }
            } catch {
                if !Task.isCancelled { status = "无法读取上次写入记录。\(error.localizedDescription)" }
            }
        }
        .onChange(of: backup) { _, _ in
            directory = nil
            reset()
        }
        .onChange(of: snapshot) { _, _ in reset() }
        .fileImporter(isPresented: $picking, allowedContentTypes: [.folder]) { result in
            reset()
            switch result {
            case .success(let url): directory = url
            case .failure(let error):
                directory = nil
                status = "未取得目录权限，请重选。\(error.localizedDescription)"
            }
        }
        .confirmationDialog("写入“\(directory?.lastPathComponent ?? "")”？", isPresented: $confirming, titleVisibility: .visible) {
            Button(conflict ? "另存并保留冲突文件" : "确认写入") { send(alongside: conflict) }
            Button("取消", role: .cancel) {}
        } message: {
            Text(backup ? "整库包含回收站和个人笔记。请确认目标位置可信。" : "将写入“\(clip?.displayTitle ?? "")”及其附件与个人笔记，请确认目标位置可信。")
        }
    }

    private func reset() {
        conflict = false
        status = ""
    }

    private func send(alongside: Bool) {
        guard job == nil, let directory, let source else { return }
        status = "正在打包、写入并核验文件…"
        job = Task { @MainActor in
            defer { job = nil }
            do {
                let result = try await store.library.deliver(source, to: directory, saveAlongside: alongside)
                receipt = result
                conflict = false
                status = result.reused ? "已核验并复用现有副本。" : "已写入并核验目标文件。"
            } catch is CancellationError {
                status = "已停止操作。若副本已落盘，重试会核验并复用。"
            } catch let error as DeliveryProblem {
                if case .conflict = error { conflict = true }
                status = error.localizedDescription
            } catch {
                status = "写入未确认。请检查空间与目录权限，重新选择或重试。\(error.localizedDescription)"
            }
        }
    }
}

private struct DeliveryPicker: View {
    @EnvironmentObject private var store: Store
    @Environment(\.dismiss) private var dismiss
    @Binding var snapshot: UUID?
    @State private var keyword = ""

    var body: some View {
        let items = store.items.filter { keyword.isEmpty || $0.displayTitle.localizedCaseInsensitiveContains(keyword) }
        List(items) { item in
            Button {
                snapshot = item.id
                dismiss()
            } label: {
                HStack {
                    VStack(alignment: .leading) {
                        Text(item.displayTitle).lineLimit(3)
                        Text(item.platform + " · " + item.lastSaved.formatted()).font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                    if item.id == snapshot { Image(systemName: "checkmark").accessibilityLabel("已选中") }
                }
            }
        }
        .overlay {
            if items.isEmpty { ContentUnavailableView("没有可选的收藏", systemImage: "bookmark") }
        }
        .navigationTitle("选择一条收藏")
        .searchable(text: $keyword, prompt: "搜索标题")
    }
}
