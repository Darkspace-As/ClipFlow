import SwiftUI
import Intake
import ClipCore

struct ShelfGroup:Identifiable {
    let name:String
    let icon:String
    let groups:[Grouping]
    var id:String { name }
    static func make(_ rows:[Clip]) -> [ShelfGroup] {
        func unique(_ raw:[String],tree:Bool = false) -> [String] {
            var keys = Set(raw.filter { !$0.isEmpty })
            if tree {
                for name in raw {
                    let pieces = name.split(separator:"/")
                    for end in 1..<min(12,max(1,pieces.count)) { keys.insert(pieces.prefix(end).joined(separator:"/")) }
                }
            }
            return keys.sorted { $0.localizedStandardCompare($1) == .orderedAscending }
        }
        return [
            ShelfGroup(name:"空间",icon:"square.stack.3d.up",groups:unique(rows.compactMap(\.personal.space)).map(Grouping.space)),
            ShelfGroup(name:"文件夹",icon:"folder",groups:unique(rows.map(\.personal.collection),tree:true).map(Grouping.folder)),
            ShelfGroup(name:"合集",icon:"square.stack",groups:unique(rows.flatMap { $0.personal.albums ?? [] }).map(Grouping.album)),
            ShelfGroup(name:"标签",icon:"number",groups:unique(rows.flatMap(\.tagNames),tree:true).map(Grouping.tag)),
            ShelfGroup(name:"作者",icon:"person",groups:unique(rows.compactMap(\.displayAuthor)).map(Grouping.author)),
            ShelfGroup(name:"平台",icon:"globe",groups:unique(rows.map(\.platform)).map(Grouping.platform)),
            ShelfGroup(name:"类型",icon:"doc",groups:unique(rows.map(\.category)).map(Grouping.type))
        ].filter { !$0.groups.isEmpty }
    }
}
struct Categories:View {
    @EnvironmentObject var store:Store
    @Environment(\.paper) var paper
    @AppStorage("folderColumns") var count = 2
    @Environment(\.dynamicTypeSize) var type
    @AppStorage("categorySort") var byCount = false
    @State private var query = ""
    var body:some View {
        let rows = Clip.catalog(store.clips)
        let sections = ShelfGroup.make(rows)
        let definitions = store.organization.entries.filter { !$0.hidden && (query.isEmpty || $0.name.localizedCaseInsensitiveContains(query)) }
        ScrollView {
            LazyVStack(alignment:.leading,spacing:16) {
                section("快捷筛选",icon:"line.3.horizontal.decrease.circle",groups:[.unread,.unsorted,.untagged,.failures,.hidden],rows:rows)
                if let error = store.organizationError {
                    Text("分类定义读取失败 · " + error).foregroundStyle(.orange)
                    Button("重试") { store.perform { try await store.refresh() } }
                }
                if !definitions.isEmpty {
                    Text("我的分类").font(.headline)
                    ForEach(definitions) { entry in
                        Button {
                            store.go(.favorites,definition:entry)
                        } label: {
                            HStack {
                                Label(entry.name,systemImage:entry.kind.symbol).multilineTextAlignment(.leading)
                                Spacer()
                                Text(String(entry.items(in:store.clips).count)).foregroundStyle(.secondary)
                                Image(systemName:"chevron.right").font(.caption)
                            }.padding().background(Color(uiColor:.secondarySystemGroupedBackground),in:RoundedRectangle(cornerRadius:16))
                        }.buttonStyle(.plain)
                            .accessibilityLabel(entry.name)
                            .accessibilityValue(String(entry.items(in:store.clips).count))
                            .dropDestination(for:String.self) { values,_ in
                                guard let folder = entry.folder else { return false }
                                return store.accept(values,group:folder)
                            }
                    }
                }
                if rows.isEmpty && definitions.isEmpty {
                    ContentUnavailableView("从收藏开始整理",systemImage:"folder.badge.plus",description:Text("在收藏上长按，选择整理来创建空间、文件夹和标签。"))
                }
                ForEach(sections) { item in
                    section(item.name,icon:item.icon,groups:item.groups,rows:rows)
                }
            }.padding()
        }.background(paper.ignoresSafeArea())
            .searchable(text:$query,prompt:"搜索文件夹、标签、平台与作者")
            .toolbar {
                NavigationLink { OrganizationManager() } label: {
                    Label("管理分类",systemImage:"folder.badge.gearshape")
                }.accessibilityIdentifier("organization.manage").disabled(store.organizationError != nil)
                Menu("排序",systemImage:"arrow.up.arrow.down") {
                    Toggle("按收藏数排序",isOn:$byCount)
                    Picker("文件夹列数",selection:$count) {
                        ForEach(1...4,id:\.self) { Text("\($0) 列").tag($0) }
                    }
                }
            }
    }
    @ViewBuilder private func section(_ name:String,icon:String,groups:[Grouping],rows:[Clip]) -> some View {
        let filtered = groups.filter { query.isEmpty || $0.title.localizedCaseInsensitiveContains(query) }
        let totals = Dictionary(uniqueKeysWithValues:filtered.map { key in
            (key,key == .hidden ? Clip.catalog(store.clips,folder:.hidden).count : rows.filter(key.includes).count)
        })
        if !filtered.isEmpty {
            Text(name).font(.headline)
            LazyVGrid(columns:Array(repeating:GridItem(.flexible()),count:type.isAccessibilitySize ? 1 : max(1,min(4,count))),spacing:10) {
                ForEach(byCount ? filtered.sorted { totals[$0,default:0] > totals[$1,default:0] } : filtered,id:\.self) { key in
                    Button {
                        store.go(.favorites,group:key)
                    } label: {
                        VStack(alignment:.leading,spacing:12) {
                            HStack {
                                Image(systemName:icon).foregroundStyle(.tint)
                                Spacer()
                                Text("\(totals[key,default:0])").foregroundStyle(.secondary)
                            }
                            Text(key.title).lineLimit(2).font(.subheadline.weight(.medium))
                        }.padding(13).frame(maxWidth:.infinity,alignment:.leading)
                            .background(Color(uiColor:.secondarySystemGroupedBackground),in:RoundedRectangle(cornerRadius:16))
                    }.buttonStyle(.plain)
                        .dropDestination(for:String.self) { values,_ in store.accept(values,group:key) }
                }
            }
        }
    }
}

extension Store {
    func accept(_ tokens:[String],group:Grouping? = nil) -> Bool {
        let ids = Set(tokens.compactMap(UUID.init(uuidString:)))
        let rows = items.filter { ids.contains($0.item) }
        guard !rows.isEmpty else { return false }
        switch group {
        case nil: organizing = rows
        case .folder(let name): change(rows) { $0.collection = name }
        case .tag(let name): change(rows) { $0.tags = merge($0.tags,name) }
        case .space(let name): change(rows) { $0.space = name }
        case .album(let name): change(rows) { if !($0.albums ?? []).contains(name) { $0.albums = ($0.albums ?? []) + [name] } }
        default: return false
        }
        return true
    }
}
private func merge(_ previous:String,_ new:String) -> String {
    var seen = Set<String>()
    return (previous + "," + new).components(separatedBy:CharacterSet(charactersIn:" ,，\n\t"))
        .filter { !$0.isEmpty && seen.insert($0).inserted }.joined(separator:", ")
}
struct OrganizeSheet:View {
    @EnvironmentObject var store:Store
    @Environment(\.dismiss) var dismiss
    let rows:[Clip]
    @State private var folder:String
    @State private var space:String
    @State private var tags:String
    @State private var albums:String
    @State private var failure:String?
    @State private var busy = false
    init(rows:[Clip]) {
        self.rows = rows
        let single = rows.count == 1 ? rows[0].personal : nil
        _folder = State(initialValue:single?.collection ?? "")
        _space = State(initialValue:single?.space ?? "")
        _tags = State(initialValue:single?.tags ?? "")
        _albums = State(initialValue:single?.albums?.joined(separator:",") ?? "")
    }
    var body:some View {
        NavigationStack {
            Form {
                Section {
                    TextField("空间",text:$space)
                    TextField("文件夹",text:$folder)
                    TextField("合集，以逗号分隔",text:$albums)
                    TextField("标签，以逗号分隔",text:$tags,axis:.vertical)
                } footer: {
                    Text((rows.count > 1 ? "批量时留空保留原值，合集和标签仅追加。" : "") + "用 / 建立多级文件夹和标签。")
                }
                Section("已有分类") {
                    Menu("选择文件夹") {
                        ForEach(Set(store.items.map(\.personal.collection) + store.organization.entries.compactMap { $0.folder?.title }).sorted(),id:\.self) { name in Button(name) { folder = name } }
                    }
                    ForEach(Set(store.items.flatMap(\.tagNames)).sorted(),id:\.self) { tag in
                        Button(tag,systemImage:"plus") { tags = merge(tags,tag) }
                    }
                }
                if let failure { Text(failure).foregroundStyle(.orange) }
                if busy { ProgressView() }
            }.navigationTitle("整理 \(rows.count) 条收藏")
                .toolbar {
                    ToolbarItem(placement:.cancellationAction) { Button("取消") { dismiss() } }
                    ToolbarItem(placement:.confirmationAction) { Button("保存",action:save).disabled(rows.isEmpty || busy) }
                }
        }
    }
    private func save() {
        busy = true
        let batch = rows.count > 1
        let label = tags, target = folder, location = space
        let sets = albums.components(separatedBy:CharacterSet(charactersIn:",，")).map { $0.trimmingCharacters(in:.whitespaces) }.filter { !$0.isEmpty }
        Task {
            defer { busy = false }
            do {
                for row in rows {
                    try await store.library.updatePersonal(row.item) { p in
                        let base = row.personal
                        if p.collection != base.collection || p.tags != base.tags || p.space != base.space || p.albums != base.albums {
                            throw Problem("部分资料已更改。请重新选择，已保存的整理结果仍保留。")
                        }
                        if !batch || !target.isEmpty { p.collection = target.isEmpty ? "默认收藏" : target }
                        if !batch || !location.isEmpty { p.space = location.isEmpty ? nil : location }
                        if !batch || !label.isEmpty { p.tags = batch ? merge(p.tags,label) : label }
                        if !batch || !sets.isEmpty { p.albums = Array(Set((batch ? p.albums ?? [] : []) + sets)).sorted() }
                        p.editedAt = Date()
                    }
                }
                try await store.refresh()
                store.endSelection()
                dismiss()
            } catch { try? await store.refresh(); failure = error.localizedDescription }
        }
    }
}
