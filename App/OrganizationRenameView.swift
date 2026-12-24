import SwiftUI
import ClipCore

@MainActor struct OrganizationRenameView: View {
    @EnvironmentObject private var store: Store
    @State private var kind = RenamePlan.Kind.folder
    @State private var from = ""
    @State private var to = ""
    @State private var preview: RenamePlan?
    @State private var last: RenameRun?
    @State private var applying = false
    @State private var restoring = false
    @State private var issue: String?
    @State private var work: Task<Void,Never>?

    private var choices: [String] {
        let group = ShelfGroup.make(store.items).first { $0.name == kind.rawValue }
        var names = Set(group?.groups.map(\.title) ?? [])
        for entry in store.organization.entries {
            if kind == .folder, let folder = entry.folder { names.insert(folder.title) }
            for value in entry.conditions {
                switch (kind,value) {
                case (.folder,.folder(let s)), (.tag,.tag(let s)): names.insert(s)
                default: break
                }
            }
        }
        if kind == .folder { names.remove("默认收藏") }
        return names.sorted { $0.localizedStandardCompare($1) == .orderedAscending }
    }

    var body: some View {
        Form {
            Section {
                Picker("对象",selection:$kind) {
                    ForEach(RenamePlan.Kind.allCases,id:\.self) { Text($0.rawValue).tag($0) }
                }.pickerStyle(.segmented)
                let names = choices
                if names.isEmpty {
                    Text("暂无可改名的\(kind.rawValue)").foregroundStyle(.secondary)
                } else {
                    Picker("原路径",selection:$from) {
                        Text("请选择").tag("")
                        ForEach(names,id:\.self) { Text($0).tag($0) }
                    }
                    TextField("新路径，可用 / 分层",text:$to)
                    Button("预览改名范围") { prepare() }
                        .disabled(from.isEmpty || to.isEmpty || last?.pending == true)
                }
            } footer: {
                Text("包括下级路径、已归档收藏、固定文件夹与筛选定义。不修改隐藏收藏、回收站、自动化规则和默认收录位置。已开启同步的资料会按同步设置传给其他设备。")
            }.disabled(work != nil)
            if let preview {
                Section("预览") {
                    Text(preview.from + " → " + preview.to)
                    LabeledContent("收藏",value:"\(preview.count) 条，含归档 \(preview.archived) 条")
                    LabeledContent("分类定义",value:String(preview.definitions))
                    Button("确认改名") { applying = true }.disabled(work != nil)
                }
            }
            if let last { recovery(last).disabled(work != nil) }
            if let work {
                ProgressView("正在处理")
                Button("停止处理",role:.cancel) { work.cancel() }
            }
            if let issue { Text(issue).foregroundStyle(.orange) }
        }
        .navigationTitle("批量改名")
        .task { await loadLast() }
        .onChange(of:kind) { _,_ in from = ""; preview = nil }
        .onChange(of:from) { _,_ in preview = nil }
        .onChange(of:to) { _,_ in preview = nil }
        .confirmationDialog("改名将替换上一次改名的恢复记录。继续吗？",isPresented:$applying,titleVisibility:.visible) {
            if let preview { Button("改名") { execute { try await store.library.applyRename(preview) } } }
        }
        .confirmationDialog("恢复上一次改名前的路径？之后改过的路径会跳过。",isPresented:$restoring,titleVisibility:.visible) {
            if let last { Button("恢复") { execute { try await store.library.resumeRename(last.id,undo:true) } } }
        }
    }

    private func recovery(_ run:RenameRun) -> some View {
        Section("上一次批量改名") {
            Text(run.plan.from + " → " + run.plan.to)
            if run.pending {
                Button(run.phase == .applying ? "继续未完成的改名" : "继续恢复") {
                    execute { try await store.library.resumeRename(run.id) }
                }
            } else {
                Text((run.phase == .undone ? "已恢复 " : "已改名 ") + "\(run.changed) 条，跳过 \(run.skipped) 条")
                if run.definitionsSkipped { Text("分类已发生其他变化，已跳过定义更新。").foregroundStyle(.orange) }
                if run.phase == .applied { Button("恢复上一次改名") { restoring = true } }
            }
        }
    }
    private func loadLast() async {
        do { last = try await store.library.lastRename() }
        catch { issue = error.localizedDescription }
    }
    private func prepare() {
        let target = to.trimmingCharacters(in:.whitespacesAndNewlines)
        issue = nil
        preview = nil
        work = Task {
            defer { work = nil }
            do { preview = try await store.library.previewRename(kind,from:from,to:target) }
            catch { issue = error.localizedDescription }
            if Task.isCancelled { preview = nil }
        }
    }
    private func execute(_ action:@escaping @MainActor () async throws -> RenameRun) {
        issue = nil
        preview = nil
        work = Task {
            defer { work = nil }
            do {
                last = try await action()
                from = ""
                to = ""
            } catch is CancellationError { issue = "已停止，可从最近记录继续。" }
              catch { issue = error.localizedDescription }
            do { try await store.refresh() } catch { issue = error.localizedDescription }
            await loadLast()
        }
    }
}
