import SwiftUI
import ClipCore

extension OrganizationEntry.Kind {
    var symbol:String {
        switch self {
        case .folder: return "folder"
        case .tagGroup: return "number"
        case .smart: return "line.3.horizontal.decrease.circle"
        }
    }
}

struct OrganizationManager:View {
    @EnvironmentObject var store:Store
    @State private var editing:OrganizationEntry?
    @State private var removing:OrganizationEntry?
    @State private var writing = false
    @State private var error:String?
    var body:some View {
        List {
            Section {
                ForEach(OrganizationEntry.Kind.allCases,id:\.self) { kind in
                    Button("创建" + kind.rawValue,systemImage:kind.symbol) {
                        editing = OrganizationEntry(kind,any:kind == .tagGroup)
                    }.accessibilityIdentifier("organization.create." + kind.rawValue)
                }
            } footer: {
                Text("固定文件夹可以为空。标签组与智能筛选会随收藏变化。修改分类定义不会改写收藏上的标签或文件夹。")
            }
            Section {
                NavigationLink("批量改名与恢复") { OrganizationRenameView() }
            }
            Section("顺序与可见性") {
                ForEach(store.organization.entries) { entry in
                    Button { editing = entry } label: {
                        HStack {
                            Label(entry.name,systemImage:entry.kind.symbol)
                            Spacer()
                            if entry.hidden { Image(systemName:"eye.slash").accessibilityLabel("已隐藏") }
                            Text(String(entry.items(in:store.clips).count)).foregroundStyle(.secondary)
                        }
                    }.swipeActions {
                        Button("移除",role:.destructive) { removing = entry }
                        Button(entry.hidden ? "显示" : "隐藏") {
                            var changed = entry
                            changed.hidden.toggle()
                            apply { try $0.put(changed) }
                        }.tint(.indigo)
                    }
                }.onMove { from,to in apply { $0.entries.move(fromOffsets:from,toOffset:to) } }
            }
            if writing { ProgressView("保存分类…") }
            if let error { Text(error).foregroundStyle(.orange) }
        }
        .disabled(writing)
        .navigationTitle("管理分类")
        .toolbar { EditButton() }
        .sheet(item:$editing) { entry in
            OrganizationEditor(entry:entry,base:store.organization).modifier(ContextShield())
        }
        .confirmationDialog("只移除这项分类定义？已保存的文件夹名称、标签和收藏都会保留。",
            isPresented:Binding(get:{ removing != nil },set:{ if !$0 { removing = nil } }),titleVisibility:.visible) {
            if let row = removing {
                Button("移除定义",role:.destructive) {
                    apply { $0.entries.removeAll { $0.id == row.id } }
                }
            }
        }
    }
    private func apply(_ change:(inout OrganizationBook) throws -> Void) {
        guard !writing else { return }
        var draft = store.organization
        do { try change(&draft) } catch { self.error = error.localizedDescription; return }
        writing = true
        error = nil
        Task {
            defer { writing = false }
            do { store.organization = try await store.library.saveOrganization(draft) }
            catch { self.error = error.localizedDescription; try? await store.refresh() }
        }
    }
}

struct OrganizationEditor:View {
    @EnvironmentObject private var store:Store
    @Environment(\.dismiss) private var dismiss
    @State private var entry:OrganizationEntry
    @State private var saving = false
    @State private var failure:String?
    @State private var tag = ""
    @State private var base:OrganizationBook
    init(entry:OrganizationEntry,base:OrganizationBook) {
        _entry = State(initialValue:entry)
        _base = State(initialValue:base)
    }
    var body:some View {
        NavigationStack {
            Form {
                Section {
                    TextField(entry.kind == .folder ? "文件夹，如 旅行/行程" : "分类名称",text:$entry.name)
                        .accessibilityIdentifier("organization.name")
                    Toggle("在我的分类中隐藏",isOn:$entry.hidden)
                    Toggle("包含归档",isOn:$entry.includeArchived)
                    Picker("排序",selection:$entry.order) {
                        ForEach(ShelfSort.allCases,id:\.self) { Text($0.rawValue).tag($0) }
                    }
                }
                if entry.kind != .folder { conditions }
                Section("实时匹配 \(entry.items(in:store.clips).count) 条") {
                    ForEach(Array(entry.items(in:store.clips).prefix(4))) { clip in
                        Text(clip.displayTitle).lineLimit(1)
                    }
                }
                if let failure { Text(failure).foregroundStyle(.orange) }
                if saving { ProgressView() }
            }
            .navigationTitle(entry.kind.rawValue)
            .toolbar {
                ToolbarItem(placement:.cancellationAction) { Button("取消") { dismiss() } }
                ToolbarItem(placement:.confirmationAction) { Button("保存",action:save).accessibilityIdentifier("organization.save").disabled(entry.name.isEmpty) }
            }
            .disabled(saving)
        }.interactiveDismissDisabled(saving)
    }
    @ViewBuilder private var conditions:some View {
        Section("匹配条件") {
            if entry.kind == .smart { TextField("正文或个人资料关键词",text:$entry.query) }
            Picker("条件组合",selection:$entry.any) {
                Text("全部满足").tag(false)
                Text("满足任一").tag(true)
            }.pickerStyle(.segmented)
            if entry.kind == .smart {
                ForEach([Grouping.unread,.unsorted,.untagged,.starred,.images,.excerpts,.failures],id:\.self) { option($0) }
            }
            ForEach(ShelfGroup.make(store.items)) { group in
                if entry.kind == .smart || group.name == "标签" {
                    DisclosureGroup(group.name) {
                        ForEach(group.groups,id:\.self) { option($0) }
                    }
                }
            }
            HStack {
                TextField("额外标签，如 旅行/海边",text:$tag)
                Button("添加") {
                    let name = tag.trimmingCharacters(in:.whitespacesAndNewlines)
                    if !name.isEmpty { entry.conditions.insert(.tag(name)); tag = "" }
                }.disabled(tag.isEmpty)
            }
        }
        if !entry.conditions.isEmpty {
            Section("已选 · 点按移除") {
                ForEach(entry.conditions.sorted { $0.title < $1.title },id:\.self) { key in
                    Button(key.title,systemImage:"minus.circle") { entry.conditions.remove(key) }
                }
            }
        }
    }
    private func option(_ choice:Grouping) -> some View {
        Toggle(choice.title,isOn:Binding(get:{ entry.conditions.contains(choice) },set:{ enabled in
            if enabled { entry.conditions.insert(choice) } else { entry.conditions.remove(choice) }
        }))
    }
    private func save() {
        let name = entry.name.trimmingCharacters(in:.whitespacesAndNewlines)
        entry.name = name
        saving = true
        Task {
            defer { saving = false }
            do {
                var book = base
                try book.put(entry)
                store.organization = try await store.library.saveOrganization(book)
                dismiss()
            } catch {
                failure = error.localizedDescription
                try? await store.refresh()
            }
        }
    }
}
