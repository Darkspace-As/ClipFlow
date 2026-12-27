import SwiftUI
import UIKit
import ClipCore
import Intake
import ImageIO

enum LayoutStyle:String,CaseIterable {
    case cards = "卡片", list = "列表", waterfall = "瀑布流", grid = "宫格", timeline = "时间线", covers = "封面流"
}
struct ShelfMagic:View {
    @Environment(\.dynamicTypeSize) private var type
    @Environment(\.flowTheme) private var family
    @AppStorage("layout") private var preferredLayout = ""
    private var defaultLayout:LayoutStyle { LayoutStyle(rawValue:preferredLayout) ?? family.layout }
    @AppStorage private var contextLayout:String
    let area:Area
    let group:Grouping?
    let selection:Bool

    init(area:Area,group:Grouping?,selection:Bool,key:String) {
        self.area = area
        self.group = group
        self.selection = selection
        _contextLayout = AppStorage(wrappedValue:"","layout.context." + key)
    }
    private var action:MagicContext {
        if selection { return .selection }
        switch area {
        case .search: return .search
        case .inbox: return .editing
        case .favorites,.starred,.excerpts,.archive,.trash:
            let arrangement = LayoutStyle(rawValue:contextLayout) ?? defaultLayout
            return arrangement == .covers && group != .images && !type.isAccessibilitySize ? .coverFlow : .list
        default: return .list
        }
    }
    var body:some View { MagicButton(context:action,clip:nil) }
}

struct Shelf:View {
    @EnvironmentObject var store:Store
    @EnvironmentObject private var cloud:Cloud
    @State private var proposed:[Clip] = []
    @State private var exportWork:Task<Void,Never>?
    @State private var exporting = 0
    @Environment(\.paper) var paper
    @Environment(\.dynamicTypeSize) var type
    @Environment(\.flowTheme) private var family
    @Environment(\.flowAccent) private var accent
    @AppStorage("layout") private var preferredLayout = ""
    private var defaultLayout:LayoutStyle { LayoutStyle(rawValue:preferredLayout) ?? family.layout }
    @AppStorage private var contextLayout:String
    @State private var savedView:OrganizationEntry?
    @AppStorage private var contextOrder:String
    let definition:OrganizationEntry?
    private let scoped:Bool
    @AppStorage("galleryColumns") var columns = 3
    @AppStorage("sort") var defaultOrder = ShelfSort.recent
    @AppStorage("archiveSearch") var archiveSearch = false
    @AppStorage("cardLength") var length = 200
    @AppStorage("cardPictures") var pictures = 3
    @AppStorage("cardAuthor") var author = true
    @AppStorage("semanticSearch") var semantic = false
    @State private var filters:Set<Grouping> = []
    @State private var toTrash:[Clip] = []
    @State private var semanticMatches:Set<UUID> = []
    @State private var searchStatus = ""
    @State private var confirmPurge:Clip?
    @SceneStorage private var position:String?
    let group:Grouping?
    static func scope(_ area:Area,_ group:Grouping?,_ definition:OrganizationEntry?) -> String {
        if let definition { return definition.id.uuidString }
        if let group, let data = try? JSONEncoder().encode(group) { return data.base64EncodedString() }
        return area.rawValue
    }
    init(group:Grouping?,area:Area,definition:OrganizationEntry?) {
        self.group = group
        self.definition = definition
        scoped = area != .favorites || group != nil || definition != nil
        let key = Self.scope(area,group,definition)
        _position = SceneStorage("shelfPosition." + key)
        _contextOrder = AppStorage(wrappedValue:"","sort.context." + key)
        _contextLayout = AppStorage(wrappedValue:"","layout.context." + key)
    }
    private var layout:Binding<LayoutStyle> {
        Binding(get:{ scoped ? LayoutStyle(rawValue:contextLayout) ?? defaultLayout : defaultLayout },
                set:{ choice in if scoped { contextLayout = choice.rawValue } else { preferredLayout = choice.rawValue } })
    }
    private var order:Binding<ShelfSort> {
        Binding(get:{ scoped ? ShelfSort(rawValue:contextOrder) ?? definition?.order ?? defaultOrder : defaultOrder },
                set:{ value in if scoped { contextOrder = value.rawValue } else { defaultOrder = value } })
    }
    private var searching:Bool { store.area == .search }
    private var mode:LayoutStyle {
        if type.isAccessibilitySize { return .list }
        return group == .images ? .grid : layout.wrappedValue
    }
    @MainActor private func refreshLibrary() async {
        await store.reloadInbox()
    }
    private func matchingRows(_ query:String) -> [Clip] {
        if var view = definition {
            view.order = order.wrappedValue
            return view.items(in:store.clips).filter { clip in filters.allSatisfy { $0.includes(clip) } }
        }
        let extras = store.index.matches(query).union(semanticMatches)
        return Clip.catalog(store.clips,folder:group,filters:Array(filters),search:query,
                            archived:searching && archiveSearch,extra:extras,order:order.wrappedValue)
    }
    var body:some View {
        let query = searching ? store.query : ""
        let rows = matchingRows(query)
        let selection = rows.filter { store.selectedItems.contains($0.item) }
        ScrollViewReader { scroll in
            collection(rows,query:query)
            .onAppear { if let position { scroll.scrollTo(position,anchor:.top) } }
            .onChange(of:store.selected) { _,key in
                if let key { position = key.uuidString; scroll.scrollTo(key.uuidString) }
            }
            .refreshable { await refreshLibrary() }
            .safeAreaInset(edge:.bottom) {
                if store.selecting { actions(rows:rows,selected:selection).padding(10).flowGlass().padding(6) }
            }
            .overlay(alignment:.bottom) { exportProgress }
            .modifier(FindBar(enabled:searching,text:$store.query))
            .task(id:query + String(semantic)) { await runSearch(query) }
            .sheet(item:$savedView) { entry in OrganizationEditor(entry:entry,base:store.organization).modifier(ContextShield()) }
            .toolbar {
                ToolbarItemGroup(placement:.topBarTrailing) {
                    Button(store.selecting ? "完成" : "多选",systemImage:store.selecting ? "checkmark.circle.fill" : "checkmark.circle") {
                        if store.selecting { store.endSelection() } else { store.selecting = true }
                    }
                    filterMenu(rows)
                }
            }
            .confirmationDialog("将 \(toTrash.count) 条收藏及其历史版本移到回收站？",isPresented:Binding(get:{ !toTrash.isEmpty },set:{ if !$0 { toTrash = [] } }),titleVisibility:.visible) {
                Button("移到回收站",role:.destructive) {
                    store.change(toTrash) { $0.trashedAt = Date() }
                    store.endSelection()
                }
            }
            .confirmationDialog("永久删除这条收藏的本机版本、附件与笔记？云端归档不受影响。",isPresented:Binding(get:{ confirmPurge != nil },set:{ if !$0 { confirmPurge = nil } }),titleVisibility:.visible) {
                if let c = confirmPurge {
                    Button("永久删除",role:.destructive) {
                        store.perform {
                            do { try await store.library.purgeTrash(c.item) }
                            catch { try? await store.refresh(); throw error }
                            try await store.refresh()
                        }
                    }
                }
            }
        }
    }
    private func runSearch(_ query:String) async {
        semanticMatches = []
        searchStatus = ""
        if semantic && !query.isEmpty {
            do {
                try await Task.sleep(for:.milliseconds(350))
                let result = try await SearchIndex.similar(query,clips:store.items)
                try Task.checkCancellation()
                semanticMatches = result
                searchStatus = "包含 \(result.count) 条本机语义匹配"
            } catch { if !Task.isCancelled { searchStatus = error.localizedDescription } }
        }
    }
    private func collection(_ rows:[Clip],query:String) -> some View {
        ScrollView(mode == .covers ? .horizontal : .vertical) {
            if mode == .covers {
                LazyHStack(spacing:14) {
                    ForEach(rows) { c in
                        card(c,rows).containerRelativeFrame(.horizontal) { width,_ in min(440,width * 0.84) }
                    }
                }.scrollTargetLayout().padding(16)
            } else {
                LazyVStack(alignment:.leading,spacing:family == .glass ? 14 : 0) {
                    if !filters.isEmpty {
                        Button("清除筛选 · " + filters.map(\.title).sorted().joined(separator:"、"),systemImage:"xmark.circle") { filters = [] }
                    }
                    if searching && !searchStatus.isEmpty { Text(searchStatus).font(.footnote).foregroundStyle(.secondary) }
                    contents(rows)
                }.scrollTargetLayout().padding(.horizontal,14).padding(.vertical,12)
            }
        }
        .scrollPosition(id:$position,anchor:mode == .covers ? .center : .top)
        .background(paper.ignoresSafeArea())
        .overlay {
            if !store.loadingLibrary && store.recoveryNotice == nil && rows.isEmpty && filters.isEmpty && query.isEmpty {
                ContentUnavailableView {
                    Label(definition?.name ?? group?.title ?? "还没有收藏",systemImage:store.area.icon)
                } description: {
                    Text(group == nil && definition == nil ? "链接 · 图片 · 文字" : "暂无符合条件的内容")
                }
            }
        }
    }
    @ViewBuilder private func contents(_ rows:[Clip]) -> some View {
        if !store.loadingLibrary && rows.isEmpty && ((searching && !store.query.isEmpty) || !filters.isEmpty) {
            Text("没有匹配的收藏").foregroundStyle(.secondary)
        }
        switch mode {
        case .timeline:
            let days = Dictionary(grouping:rows,by:{ Calendar.current.startOfDay(for:$0.lastSaved) })
            ForEach(days.keys.sorted(by:>),id:\.self) { day in
                Section {
                    ForEach(days[day] ?? []) { c in card(c,rows) }
                } header: {
                    Label(day.formatted(date:.long,time:.omitted),systemImage:"calendar").font(.headline).padding(.top,10)
                }
            }
        case .grid:
            LazyVGrid(columns:Array(repeating:GridItem(.flexible(),spacing:9),count:max(1,min(columns,6))),spacing:12) {
                ForEach(rows) { c in card(c,rows) }
            }
        case .waterfall:
            let lanes = waterfall(rows)
            HStack(alignment:.top,spacing:10) {
                ForEach(lanes.indices,id:\.self) { lane in
                    LazyVStack(spacing:10) { ForEach(lanes[lane]) { c in card(c,rows) } }
                }
            }
        default:
            ForEach(rows) { c in card(c,rows) }
        }
    }
    private func waterfall(_ rows:[Clip]) -> [[Clip]] {
        var lanes = [[Clip](),[Clip]()]
        var heights = [0,0]
        for c in rows {
            let i = heights[0] <= heights[1] ? 0 : 1
            lanes[i].append(c)
            heights[i] += 6 + min(8,c.cardText(length).count / 12) + min(pictures,c.localImages.count) * 4
        }
        return lanes
    }
    @ViewBuilder private func picturesFor(_ c:Clip) -> some View {
                    let photos = Array(c.cardImages.prefix(mode == .grid || mode == .covers ? 1 : min(9,pictures)))
                    if !photos.isEmpty {
                        let cells = Array(repeating:GridItem(.flexible(),spacing:4),count:min(3,photos.count))
                        LazyVGrid(columns:cells,spacing:4) {
                            ForEach(photos.indices,id:\.self) { i in
                                if let path = photos[i].path {
                                    LocalThumb(file:store.library.saved(c.id).appending(path:path))
                                        .aspectRatio(mode == .covers ? 0.82 : photos.count == 1 && mode == .cards ? 1.8 : 1,contentMode:.fit)
                                }
                            }
                        }
                    } else if mode == .covers || mode == .grid {
                        ZStack {
                            RoundedRectangle(cornerRadius:12).fill(accent.opacity(0.12))
                            Text(String(c.displayTitle.prefix(2))).font(.largeTitle.bold()).foregroundStyle(.tint)
                        }.aspectRatio(1,contentMode:.fit)
                    }
    }
    private func cardBody(_ c:Clip) -> some View {
        let tiled = mode == .grid || mode == .waterfall || mode == .covers
        let compact = !tiled && (mode == .list || family == .focus || family == .paper)
        let social = family == .stream && !tiled
        let headline = mode == .grid ? Font.subheadline.weight(.semibold) : Font.system(compact ? .headline : .title3,design:family.design,weight:.bold)
        return HStack(alignment:.top,spacing:12) {
            if social && !type.isAccessibilitySize {
                Text(String((author ? c.displayAuthor ?? c.platform : c.platform).prefix(1)))
                    .font(.headline).foregroundStyle(accent)
                    .frame(width:36,height:36).background(accent.opacity(0.13),in:Circle())
            }
            VStack(alignment:.leading,spacing:family == .focus ? 6 : 9) {
                if social { byline(c) }
                if !compact && !social && pictures > 0 { picturesFor(c) }
                HStack(alignment:.firstTextBaseline,spacing:6) {
                    if store.selecting { Image(systemName:store.selectedItems.contains(c.item) ? "checkmark.circle.fill" : "circle").foregroundStyle(.tint) }
                    if c.personal.readAt == nil { Circle().fill(accent).frame(width:6,height:6).accessibilityLabel("未读") }
                    Text(c.displayTitle).font(headline).lineLimit(type.isAccessibilitySize ? nil : 3)
                    if c.isStarred { Image(systemName:"star.fill").font(.caption).foregroundStyle(.tint).accessibilityLabel("星标") }
                }
                if group == .excerpts {
                    Text(c.personal.highlights + "\n" + c.personal.notes).font(.callout).lineLimit(5)
                } else if mode != .grid && length > 0 && !c.cardText(length).isEmpty {
                    Text(c.cardText(length)).font(.subheadline)
                        .lineLimit(compact ? 2 : (mode == .waterfall ? 8 : 4)).foregroundStyle(.secondary)
                }
                if social && !compact && pictures > 0 { picturesFor(c) }
                if !social && mode != .grid { byline(c) }
                if Grouping.failures.includes(c) {
                    Label(c.warnings.first ?? "部分资源未保存",systemImage:"exclamationmark.circle")
                        .font(.caption).foregroundStyle(.orange).lineLimit(2)
                }
            }.frame(maxWidth:.infinity,alignment:.leading)
            if compact && !type.isAccessibilitySize && pictures > 0, let path = c.cardImages.first?.path {
                LocalThumb(file:store.library.saved(c.id).appending(path:path))
                    .frame(width:76,height:82)
            }
        }
        .padding(.vertical,mode == .grid ? 6 : 14)
        .padding(.horizontal,mode == .grid ? 6 : (family == .glass || tiled ? 14 : 3))
        .background(family == .glass || tiled ? family.panel : Color.clear,in:RoundedRectangle(cornerRadius:family.radius))
        .overlay(alignment:.bottom) { if family != .glass && !tiled { Divider() } }
        .contentShape(Rectangle())
    }
    private func byline(_ c:Clip) -> some View {
        HStack(spacing:6) {
            if author, let name = c.displayAuthor, !name.isEmpty && name != c.platform {
                Text(name).fontWeight(family == .stream ? .bold : .regular).lineLimit(1)
            }
            Text(c.platform).lineLimit(1)
            if c.isArchived { Image(systemName:"archivebox").accessibilityLabel("已归档") }
            Spacer(minLength:0)
            Text(c.lastSaved,style:.date).lineLimit(1)
        }.font(family == .stream ? .subheadline : .caption).foregroundStyle(.secondary)
    }
    private func card(_ c:Clip,_ rows:[Clip]) -> some View {
        Button {
            if store.selecting {
                if !store.selectedItems.insert(c.item).inserted { store.selectedItems.remove(c.item) }
            } else {
                position = c.id.uuidString
                store.open(c,list:group == .trash ? nil : rows)
            }
        } label: {
            cardBody(c)
        }
        .buttonStyle(.plain).accessibilityIdentifier("shelf.open")
        .contextMenu {
            if c.isTrashed {
                Button("恢复",systemImage:"arrow.uturn.backward") { store.change([c]) { $0.trashedAt = nil } }
                Button("永久删除",systemImage:"trash",role:.destructive) { confirmPurge = c }
            } else {
                Button(c.isStarred ? "取消星标" : "星标",systemImage:"star") { store.change([c]) { $0.starred = !c.isStarred } }
                Button("整理",systemImage:"folder") { store.organizing = [c] }
                Button(c.isArchived ? "移出归档" : "归档",systemImage:"archivebox") { store.change([c]) { $0.archived = !c.isArchived } }
                Button(c.personal.hidden == true ? "取消隐藏" : "隐藏",systemImage:"eye.slash") { store.change([c]) { $0.hidden = $0.hidden != true } }
                if c.original != nil { Button("重新解析",systemImage:"arrow.clockwise") { store.recapture(c) } }
                Button("移到回收站",systemImage:"trash",role:.destructive) { toTrash = [c] }
            }
        }
        .draggable(c.item.uuidString)
        .id(c.id.uuidString)
    }
    private func actions(rows:[Clip],selected:[Clip]) -> some View {
        HStack(spacing:18) {
            Button("全选 \(selected.count)") { store.selectedItems = Set(rows.map(\.item)) }
            Group {
                if group == .trash {
                    Button("恢复") { store.change(selected) { $0.trashedAt = nil }; store.endSelection() }
                } else {
                    Button("星标",systemImage:"star") { store.change(selected) { $0.starred = true }; store.endSelection() }
                    Button("整理",systemImage:"folder") { store.organizing = selected }
                    Button("切换归档",systemImage:"archivebox") {
                        let archive = selected.contains { !$0.isArchived }
                        store.change(selected) { $0.archived = archive }
                        store.endSelection()
                    }
                    Menu("批量导出",systemImage:"square.and.arrow.up") {
                        Button("导出 Markdown ZIP") { export(selected) }
                        Button("归档至 115…") { proposed = selected }
                            .disabled(cloud.preparing || cloud.running != nil)
                    }.disabled(exportWork != nil)
                    Button("回收",systemImage:"trash",role:.destructive) { toTrash = selected }
                }
            }.labelStyle(.iconOnly).disabled(selected.isEmpty)
        }.buttonStyle(.borderless)
        .confirmationDialog("将 \(proposed.count) 份收藏连同附件和笔记归档至 115 目录 \(cloud.directory)？",
                            isPresented:Binding(get:{ !proposed.isEmpty },set:{ if !$0 { proposed = [] } }),
                            titleVisibility:.visible) {
            Button("确认归档") { cloud.enqueueBatch(proposed,store:store) }
            Button("取消",role:.cancel) {}
        }
    }
    @ViewBuilder private var exportProgress:some View {
        if exportWork != nil {
            HStack {
                ProgressView()
                Text("正在整理 \(exporting) 份收藏")
                Button("取消") { exportWork?.cancel() }
            }.padding().flowGlass().padding()
        }
    }
    private func export(_ clips:[Clip]) {
        guard exportWork == nil, !clips.isEmpty else { return }
        exporting = clips.count
        exportWork = Task { @MainActor in
            defer { exportWork = nil }
            do {
                let url = try await store.library.batchExport(clips,organized:true)
                if Task.isCancelled {
                    try? FileManager.default.removeItem(at:url.deletingLastPathComponent())
                    throw CancellationError()
                }
                store.exportURL = url
            } catch is CancellationError { store.notice = "已取消导出" }
            catch { store.alert = error.localizedDescription }
        }
    }
    private func filterMenu(_ rows:[Clip]) -> some View {
        Menu("视图与筛选",systemImage:"slider.horizontal.3") {
            if scoped && group != .images {
                Picker("此分类布局",selection:layout) {
                    ForEach(LayoutStyle.allCases,id:\.self) { Text($0.rawValue).tag($0) }
                }
            }
            if mode != .timeline {
                Picker("排序",selection:order) {
                    ForEach(ShelfSort.allCases,id:\.self) { Text($0.rawValue).tag($0) }
                }
            }
            Menu("筛选") {
                ForEach([Grouping.unread,.unsorted,.untagged,.starred,.images,.failures],id:\.self) { choice($0) }
                ForEach(ShelfGroup.make(store.items)) { section in
                    Menu(section.name) { ForEach(section.groups,id:\.self) { choice($0) } }
                }
            }
            if scoped && !contextLayout.isEmpty {
                Button("恢复全局布局") { contextLayout = "" }
            }
            if scoped && !contextOrder.isEmpty {
                Button(definition == nil ? "恢复全局排序" : "恢复分类默认排序") { contextOrder = "" }
            }
            if group == nil && definition == nil {
                Button("保存为智能筛选",systemImage:"bookmark") {
                    savedView = OrganizationEntry(.smart,conditions:filters,query:searching ? store.query : "",
                                                  includeArchived:searching && archiveSearch,order:order.wrappedValue)
                }.disabled(store.organizationError != nil)
            }
            if mode == .covers && !filters.isEmpty { Button("清除筛选") { filters = [] } }
            if group != .trash {
                Menu("导出 Markdown ZIP",systemImage:"doc.zipper") {
                    Button("当前列表 · \(rows.count) 份") { export(rows) }.disabled(rows.isEmpty)
                    if group == nil && definition == nil && !searching {
                        Button("全部可见收藏（含归档）") { export(store.items) }.disabled(store.items.isEmpty)
                    }
                }.disabled(exportWork != nil)
            }
        }
    }
    private func choice(_ key:Grouping) -> some View {
        Toggle(key.title,isOn:Binding(get:{ filters.contains(key) },set:{ if $0 { filters.insert(key) } else { filters.remove(key) } }))
    }
}
private struct FindBar:ViewModifier {
    let enabled:Bool
    @Binding var text:String
    func body(content:Content) -> some View {
        if enabled { content.searchable(text:$text,placement:.navigationBarDrawer(displayMode:.always),prompt:"标题、正文、评论、笔记与 OCR") }
        else { content }
    }
}
struct LocalThumb:View {
    @Environment(\.flowTheme) private var family
    let file:URL
    @State private var image:UIImage?
    var body:some View {
        Color.secondary.opacity(0.07).overlay {
            if let image { Image(uiImage:image).resizable().scaledToFill().accessibilityHidden(true) }
            else { Image(systemName:"photo").foregroundStyle(.secondary) }
        }.clipShape(RoundedRectangle(cornerRadius:min(16,family.radius)))
            .task(id:file) {
                let source = file
                let result = await Task.detached(priority:.utility) { () -> UIImage? in
                    let options:[CFString:Any] = [kCGImageSourceCreateThumbnailFromImageAlways:true,
                        kCGImageSourceThumbnailMaxPixelSize:800,kCGImageSourceCreateThumbnailWithTransform:true]
                    guard let src = CGImageSourceCreateWithURL(source as CFURL,nil),
                          let thumb = CGImageSourceCreateThumbnailAtIndex(src,0,options as CFDictionary) else { return nil }
                    return UIImage(cgImage:thumb)
                }.value
                if !Task.isCancelled { image = result }
            }
    }
}
