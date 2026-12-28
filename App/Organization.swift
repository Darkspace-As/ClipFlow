import SwiftUI
import Intake
import ClipCore

struct ShelfGroup:Identifiable {
    let name:String
    let icon:String
    let groups:[Grouping]
    var id:String { name }
    static func make(_ rows:[Clip],foldersOnly:Bool = false) -> [ShelfGroup] {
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
        let folders = ShelfGroup(name:"文件夹",icon:"folder",groups:unique(rows.map(\.personal.collection),tree:true).map(Grouping.folder))
        if foldersOnly { return [folders] }
        return [
            ShelfGroup(name:"空间",icon:"square.stack.3d.up",groups:unique(rows.compactMap(\.personal.space)).map(Grouping.space)),
            folders,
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
    @Environment(\.flowTheme) private var family
    @AppStorage("folderRows") var rowCount = 0
    @AppStorage("folderColumns") var count = 2
    @Environment(\.dynamicTypeSize) var type
    @AppStorage("categorySort") var byCount = false
    @State private var query = ""
    @State private var newFolder:OrganizationEntry?
    @State private var category = "文件夹"
    private var columns:[GridItem] {
        Array(repeating:GridItem(.flexible(),spacing:13),count:type.isAccessibilitySize ? 1 : max(1,min(4,count)))
    }
    var body:some View {
        let rows = Clip.catalog(store.clips)
        let sections = ShelfGroup.make(rows,foldersOnly:category == "文件夹")
        let definitions = store.organization.entries.filter { !$0.hidden && (query.isEmpty || $0.name.localizedCaseInsensitiveContains(query)) }
        ScrollView {
            LazyVStack(alignment:.leading,spacing:18) {
                if let error = store.organizationError {
                    Text("分类定义读取失败 · " + error).foregroundStyle(.orange)
                    Button("重试") { store.perform { try await store.refresh() } }
                }
                if category == "文件夹" {
                    folders(rows,sections:sections,definitions:definitions)
                } else if category == "智能筛选" {
                    section("快捷筛选",icon:"line.3.horizontal.decrease.circle",groups:[.unread,.unsorted,.untagged,.failures,.hidden],rows:rows)
                    ForEach(definitions.filter { $0.kind != .folder }) { entry in
                        Button { store.go(.favorites,definition:entry) } label: {
                            HStack {
                                Label(entry.name,systemImage:entry.kind.symbol)
                                Spacer()
                                Text(String(entry.items(in:store.clips).count)).foregroundStyle(.secondary)
                                Image(systemName:"chevron.right").font(.caption)
                            }.padding().background(family.panel,in:RoundedRectangle(cornerRadius:family.radius))
                        }.buttonStyle(FlowPressStyle())
                    }
                } else if let item = sections.first(where:{ $0.name == category }) {
                    section(item.name,icon:item.icon,groups:item.groups,rows:rows)
                } else {
                    ContentUnavailableView("暂无" + category,systemImage:"tray")
                }
            }.padding()
        }.background(paper.ignoresSafeArea())
            .safeAreaInset(edge:.top,spacing:0) {
                if category != "文件夹" || rows.count > 12 || definitions.count > 6 || !query.isEmpty {
                    ShelfSearchField(text:$query,prompt:"搜索" + category).padding(.horizontal,16).padding(.vertical,6).background(paper)
                }
            }
            .toolbar {
                ToolbarItemGroup(placement:.topBarTrailing) {
                    Menu("分类方式",systemImage:"square.grid.2x2") {
                        Picker("浏览",selection:$category) {
                            ForEach(["文件夹","智能筛选","标签","平台","作者","空间","合集","类型"],id:\.self) { Text($0).tag($0) }
                        }
                        Toggle("按收藏数排序",isOn:$byCount)
                        Picker("每行列数",selection:$count) { ForEach(1...4,id:\.self) { Text("\($0) 列").tag($0) } }
                        Picker("每页行数",selection:$rowCount) {
                            Text("自动").tag(0)
                            ForEach(1...6,id:\.self) { Text("\($0) 行").tag($0) }
                        }
                    }
                    NavigationLink { OrganizationManager() } label: {
                        Label("管理分类",systemImage:"folder.badge.gearshape")
                    }.accessibilityIdentifier("organization.manage").disabled(store.organizationError != nil)

                }
            }
            .onChange(of:category) { _,_ in query = "" }
            .onChange(of:store.createFolder) { _,requested in
                if requested {
                    store.createFolder = false
                    category = "文件夹"
                    query = ""
                    newFolder = OrganizationEntry(.folder)
                }
            }
            .sheet(item:$newFolder) { entry in
                OrganizationEditor(entry:entry,base:store.organization).modifier(ContextShield())
            }
    }
    private func folders(_ rows:[Clip],sections:[ShelfGroup],definitions:[OrganizationEntry]) -> some View {
        let pinned = definitions.filter { $0.kind == .folder }
        let existing = Set(store.organization.entries.compactMap(\.folder))
        let inferred = (sections.first { $0.name == "文件夹" }?.groups ?? []).filter {
            !existing.contains($0) && (query.isEmpty || $0.title.localizedCaseInsensitiveContains(query))
        }
        let keys = pinned.compactMap(\.folder) + inferred
        let totals = keys.reduce(into:[Grouping:Int]()) { result,key in
            result[key] = pinned.first(where:{ $0.folder == key })?.items(in:store.clips).count ?? rows.filter(key.includes).count
        }
        let sorted = byCount ? keys.sorted { totals[$0,default:0] > totals[$1,default:0] } : keys
        let tiles = Group {
            ForEach(sorted,id:\.self) { key in
                let value = totals[key,default:0]
                Button {
                    if let entry = pinned.first(where:{ $0.folder == key }) { store.go(.favorites,definition:entry) }
                    else { store.go(.favorites,group:key) }
                } label: {
                    FolderTile(name:key.title,count:value,index:keys.firstIndex(of:key) ?? 0)
                }.buttonStyle(FlowPressStyle()).accessibilityLabel(key.title).accessibilityValue(String(value))
                    .dropDestination(for:String.self) { values,_ in store.accept(values,group:key) }
            }
            Button { newFolder = OrganizationEntry(.folder) } label: {
                RoundedRectangle(cornerRadius:18).strokeBorder(.secondary.opacity(0.45),style:StrokeStyle(lineWidth:1,dash:[5,5]))
                    .aspectRatio(1.38,contentMode:.fit).overlay {
                        VStack(spacing:5) {
                            Image(systemName:"folder.badge.plus").font(.title)
                            Text("新建文件夹").font(.footnote).lineLimit(1).minimumScaleFactor(0.75)
                        }.foregroundStyle(.secondary)
                    }
            }.disabled(store.organizationError != nil)
        }
        return Group {
            if rowCount > 0 && !type.isAccessibilitySize {
                ScrollView(.horizontal) {
                    LazyHGrid(rows:Array(repeating:GridItem(.flexible(),spacing:24),count:min(6,rowCount)),spacing:13) {
                        tiles.containerRelativeFrame(.horizontal,count:columns.count,span:1,spacing:13)
                    }.scrollTargetLayout()
                }.scrollTargetBehavior(.viewAligned)
            } else {
                LazyVGrid(columns:columns,spacing:24) { tiles }
            }
        }
    }
    @ViewBuilder private func section(_ name:String,icon:String,groups:[Grouping],rows:[Clip]) -> some View {
        let filtered = groups.filter { query.isEmpty || $0.title.localizedCaseInsensitiveContains(query) }
        let totals = Dictionary(uniqueKeysWithValues:filtered.map { key in
            (key,key == .hidden ? Clip.catalog(store.clips,folder:.hidden).count : rows.filter(key.includes).count)
        })
        if !filtered.isEmpty {
            Text(name).font(.title3.bold())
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
                            .background(family.panel,in:RoundedRectangle(cornerRadius:family.radius))
                    }.buttonStyle(FlowPressStyle())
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

private struct FolderLip:Shape {
    func path(in rect:CGRect) -> Path {
        let w = rect.width, h = rect.height
        var p = Path()
        p.move(to:CGPoint(x:0,y:h))
        p.addLine(to:CGPoint(x:0,y:h*0.32))
        p.addQuadCurve(to:CGPoint(x:w*0.13,y:h*0.16),control:CGPoint(x:0,y:h*0.16))
        p.addLine(to:CGPoint(x:w*0.46,y:h*0.16))
        p.addCurve(to:CGPoint(x:w*0.68,y:h*0.34),control1:CGPoint(x:w*0.56,y:h*0.16),control2:CGPoint(x:w*0.58,y:h*0.34))
        p.addLine(to:CGPoint(x:w*0.9,y:h*0.34))
        p.addQuadCurve(to:CGPoint(x:w,y:h*0.49),control:CGPoint(x:w,y:h*0.34))
        p.addLine(to:CGPoint(x:w,y:h))
        p.closeSubpath()
        return p
    }
}
private struct FolderTile:View {
    @Environment(\.flowTheme) private var theme
    let name:String
    let count:Int
    let index:Int
    private var tone:Color {
        let hues:[Double] = [0.96,0.555,0.083,0.125,0.42,0.72]
        return theme == .paper ? theme.accent : Color(hue:hues[index % hues.count],saturation:0.78,brightness:0.96)
    }
    var body:some View {
        RoundedRectangle(cornerRadius:18).fill(tone.gradient).aspectRatio(1.38,contentMode:.fit)
            .overlay {
                FolderLip().fill(LinearGradient(colors:[.white.opacity(0.56),.white.opacity(0.08),.black.opacity(0.24)],startPoint:.top,endPoint:.bottom))
                    .overlay(FolderLip().stroke(.white.opacity(0.65),lineWidth:0.8)).clipShape(RoundedRectangle(cornerRadius:18))
            }
            .shadow(color:tone.opacity(0.18),radius:10,y:6)
            .overlay(alignment:.bottomLeading) {
                VStack(alignment:.leading,spacing:3) {
                    Text(name).font(.headline).lineLimit(1).minimumScaleFactor(0.7)
                    Text(String(count)).font(.subheadline.monospacedDigit())
                }.foregroundStyle(.white).shadow(color:.black.opacity(0.42),radius:2,y:1).padding(12)
            }
    }
}
