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
    @AppStorage private var preferredLayout:String
    private var defaultLayout:LayoutStyle { LayoutStyle(rawValue:preferredLayout) ?? family.layout }
    @AppStorage private var contextLayout:String
    let area:Area
    let group:Grouping?
    let selection:Bool

    init(area:Area,group:Grouping?,selection:Bool,key:String,theme:FlowTheme) {
        self.area = area
        self.group = group
        self.selection = selection
        _preferredLayout = AppStorage(wrappedValue:"","flow.layout." + theme.rawValue)
        _contextLayout = AppStorage(wrappedValue:"","layout.context." + theme.rawValue + "." + key)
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
    @AppStorage private var preferredLayout:String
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
    init(group:Grouping?,area:Area,definition:OrganizationEntry?,theme:FlowTheme) {
        self.group = group
        self.definition = definition
        scoped = area != .favorites || group != nil || definition != nil
        let key = Self.scope(area,group,definition)
        _position = SceneStorage("shelfPosition." + key)
        _contextOrder = AppStorage(wrappedValue:"","sort.context." + key)
        _preferredLayout = AppStorage(wrappedValue:"","flow.layout." + theme.rawValue)
        _contextLayout = AppStorage(wrappedValue:"","layout.context." + theme.rawValue + "." + key)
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
        if searching || type.isAccessibilitySize { return .list }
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
            .safeAreaInset(edge:.top,spacing:0) {
                if searching {
                    ShelfSearchField(text:$store.query,prompt:"搜索收藏").padding(.horizontal,16).padding(.vertical,6).background(paper)
                }
            }
            .task(id:query + String(semantic)) { await runSearch(query) }
            .sheet(item:$savedView) { entry in OrganizationEditor(entry:entry,base:store.organization).modifier(ContextShield()) }
            .toolbar { shelfToolbar(rows) }
            .sheet(isPresented:$showSources) {
                SourceChooser(rows:store.items,filters:$filters).modifier(ContextShield())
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
    @State private var showSources = false
    @Environment(\.horizontalSizeClass) private var sizeClass
    private var home:Bool { store.area == .favorites && !scoped }
    @ToolbarContentBuilder private func shelfToolbar(_ rows:[Clip]) -> some ToolbarContent {
        if store.selecting {
            ToolbarItem(placement:.confirmationAction) { Button("完成") { store.endSelection() } }
        } else if home {
            ToolbarItem(placement:.topBarLeading) {
                if family == .glass { filterMenu(rows) }
                else if sizeClass != .regular { Button("侧栏",systemImage:"line.3.horizontal") { store.sidebar = true } }
            }
            ToolbarItem(placement:.principal) {
                if family == .glass {
                    Button { showSources = true } label: {
                        HStack(spacing:6) {
                            Image(systemName:"line.3.horizontal.decrease")
                            if let key = filters.first { Text(key.title).lineLimit(1) }
                            Image(systemName:"chevron.down").font(.caption.bold()).foregroundStyle(.secondary)
                        }.font(.subheadline.weight(.medium)).padding(.horizontal,13).padding(.vertical,7).flowGlass()
                    }.buttonStyle(.plain).accessibilityLabel("按来源筛选")
                } else {
                    Text(family == .paper ? "阅读书架" : "ClipFlow")
                        .font(.system(.title3,design:family == .focus ? .rounded : family.design,weight:.bold))
                }
            }
            ToolbarItem(placement:.topBarTrailing) {
                if family == .glass {
                    Button("设置",systemImage:"gearshape") { store.go(.settings) }
                } else { filterMenu(rows) }
            }
        } else {
            ToolbarItem(placement:.topBarTrailing) { filterMenu(rows) }
        }
    }
    private func quickFilters(_ options:[Grouping]) -> some View {
        ScrollView(.horizontal,showsIndicators:false) {
            HStack(spacing:9) {
                Button("全部") { filters.removeAll() }
                    .padding(.horizontal,15).frame(height:34)
                    .background(filters.isEmpty ? Color.primary : Color.secondary.opacity(0.1),in:Capsule())
                    .foregroundStyle(filters.isEmpty ? Color(uiColor:.systemBackground) : Color.primary)
                ForEach(options,id:\.self) { key in
                    Button {
                        filters = filters.contains(key) ? [] : [key]
                    } label: {
                        HStack(spacing:5) {
                            if searching { PlatformMark(name:key.title,side:22,muted:!filters.contains(key)) }
                            Text(key.title).lineLimit(1).font(.subheadline.weight(.medium))
                        }.padding(.horizontal,10).frame(height:34)
                            .background(filters.contains(key) ? accent.opacity(0.16) : Color.secondary.opacity(0.07),in:Capsule())
                    }
                }
            }.buttonStyle(.plain).font(.subheadline.bold()).padding(.vertical,5)
        }
    }
    @ViewBuilder private var shelfHeader:some View {
        if searching && !store.items.isEmpty {
            quickFilters(Set(store.items.map(\.platform)).sorted().map(Grouping.platform))
            Text(store.query.isEmpty ? "最近收藏" : "搜索结果").font(.footnote.weight(.medium)).foregroundStyle(.secondary).padding(.vertical,6)
        } else if home && family == .stream && !store.items.isEmpty {
            quickFilters([.untagged,.starred,.unread] + Set(store.items.flatMap(\.tagNames)).sorted().map(Grouping.tag))
        } else if home && family == .paper {
            HStack(alignment:.firstTextBaseline) {
                Text("藏书目").font(.system(.largeTitle,design:.serif,weight:.heavy))
                Spacer()
                Text(Date.now,format:.dateTime.year().month().day()).font(.footnote).foregroundStyle(.secondary)
            }.padding(.top,12)
            Rectangle().frame(height:2).padding(.vertical,8)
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
                LazyVStack(alignment:.leading,spacing:searching ? 0 : (mode == .timeline || mode == .cards ? 12 : 0)) {
                    shelfHeader
                    if !filters.isEmpty {
                        Button("清除筛选 · " + filters.map(\.title).sorted().joined(separator:"、"),systemImage:"xmark.circle") { filters = [] }
                    }
                    if searching && !searchStatus.isEmpty { Text(searchStatus).font(.footnote).foregroundStyle(.secondary) }
                    contents(rows)
                }.scrollTargetLayout().padding(.horizontal,mode == .waterfall ? 10 : (family == .paper ? 21 : 16)).padding(.vertical,10)
            }
        }
        .accessibilityIdentifier((home ? "home." : "shelf.") + family.rawValue + "." + mode.rawValue)
        .scrollPosition(id:$position,anchor:mode == .covers ? .center : .top)
        .background { if family == .focus && home { MintBackdrop() } else { paper.ignoresSafeArea() } }
        .overlay {
            if !store.loadingLibrary && store.recoveryNotice == nil && rows.isEmpty && filters.isEmpty && query.isEmpty {
                if home {
                    EmptyShelf(theme:family) { store.showInbox() }
                } else {
                    ContentUnavailableView(definition?.name ?? group?.title ?? (searching ? "暂无可搜索的内容" : "还没有收藏"),
                                           systemImage:searching ? "magnifyingglass" : "bookmark")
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
                VStack(alignment:.leading,spacing:12) {
                    HStack(spacing:10) {
                        Circle().stroke(.secondary,lineWidth:1).frame(width:11,height:11)
                        VStack(alignment:.leading,spacing:1) {
                            Text(day,format:.dateTime.year().month(.wide)).font(.caption).foregroundStyle(.secondary)
                            Text(day,format:.dateTime.day()).font(.system(.largeTitle,design:.rounded,weight:.bold))
                        }
                        Spacer()
                        Text(day,format:.dateTime.weekday(.wide)).font(.caption).foregroundStyle(.secondary)
                    }.padding(.top,16)
                    ForEach(days[day] ?? []) { c in card(c,rows).padding(.leading,22) }
                }.background(alignment:.leading) {
                    Rectangle().fill(.secondary.opacity(0.22)).frame(width:1).padding(.leading,5).padding(.top,54)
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
        var heights = [0.0,0.0]
        for c in rows {
            let i = heights[0] <= heights[1] ? 0 : 1
            lanes[i].append(c)
            heights[i] += (c.cardImages.isEmpty || pictures == 0 ? 0.42 : 1.0 / Double(coverRatio(c))) + 0.5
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
    private func coverRatio(_ c:Clip) -> CGFloat {
        if c.assets.contains(where:{ $0.role == .video }) { return 0.78 }
        if c.localImages.count > 1 { return 0.88 }
        return c.category.contains("文章") || c.platform.lowercased() == "github" ? 1.55 : 1.05
    }
    @ViewBuilder private func thumbnail(_ c:Clip,ratio:CGFloat,corner:CGFloat) -> some View {
        if pictures > 0, let path = c.cardImages.first?.path {
            LocalThumb(file:store.library.saved(c.id).appending(path:path),radius:corner)
                .aspectRatio(ratio,contentMode:.fit)
                .overlay(alignment:.bottomTrailing) {
                    if c.assets.contains(where:{ $0.role == .video }) {
                        Image(systemName:"play.fill").font(.caption).padding(7).foregroundStyle(.white).background(.black.opacity(0.5),in:Circle()).padding(6)
                    } else if c.localImages.count > 1 {
                        Label(String(c.localImages.count),systemImage:"square.on.square")
                            .font(.caption2.bold()).padding(5).foregroundStyle(.white).background(.black.opacity(0.55),in:Capsule()).padding(6)
                    }
                }
        }
    }
    private func summary(_ c:Clip) -> String {
        let value = group == .excerpts ? c.personal.highlights + " " + c.personal.notes : c.cardText(length)
        return value == c.displayTitle ? "" : value.trimmingCharacters(in:.whitespacesAndNewlines)
    }
    private func labelFor(_ c:Clip) -> String { author ? c.displayAuthor ?? c.platform : c.platform }
    @ViewBuilder private func cardBody(_ c:Clip) -> some View {
        if searching {
            HStack(spacing:12) {
                PlatformMark(name:c.platform,side:41)
                VStack(alignment:.leading,spacing:3) {
                    Text(c.displayTitle).font(.headline).lineLimit(type.isAccessibilitySize ? nil : 1)
                    Text(summary(c).isEmpty ? labelFor(c) : summary(c)).font(.subheadline).lineLimit(1).foregroundStyle(.secondary)
                }
                Spacer(minLength:0)
                if !type.isAccessibilitySize { Text(c.lastSaved,style:.time).font(.caption2).foregroundStyle(.secondary) }
            }.padding(.vertical,9).contentShape(Rectangle())
        } else if mode == .waterfall {
            VStack(alignment:.leading,spacing:0) {
                thumbnail(c,ratio:coverRatio(c),corner:0)
                VStack(alignment:.leading,spacing:9) {
                    Text(c.displayTitle).font(.subheadline.weight(.semibold)).lineLimit(2).lineSpacing(2)
                    if (c.cardImages.isEmpty || pictures == 0) && !summary(c).isEmpty {
                        Text(summary(c)).font(.footnote).lineLimit(5).foregroundStyle(.secondary)
                    }
                    HStack(spacing:5) {
                        PlatformMark(name:c.platform,side:18)
                        Text(labelFor(c)).font(.caption).lineLimit(1).foregroundStyle(.secondary)
                        Spacer(minLength:0)
                        if c.isStarred { Image(systemName:"star.fill").font(.caption).foregroundStyle(.orange) }
                        if !store.selecting { Color.clear.frame(width:19,height:18) }
                    }
                }.padding(10)
            }.frame(maxWidth:.infinity,alignment:.leading)
                .background(family.panel).clipShape(RoundedRectangle(cornerRadius:family.radius))
                .overlay(RoundedRectangle(cornerRadius:family.radius).stroke(.secondary.opacity(0.12),lineWidth:0.6))
        } else if mode == .timeline {
            HStack(spacing:12) {
                if pictures > 0 && !c.cardImages.isEmpty { thumbnail(c,ratio:1,corner:12).frame(width:88,height:88) }
                VStack(alignment:.leading,spacing:10) {
                    Text(c.displayTitle).font(.subheadline.weight(.semibold)).lineLimit(2)
                    if c.cardImages.isEmpty && !summary(c).isEmpty {
                        Text(summary(c)).font(.footnote).foregroundStyle(.secondary).lineLimit(2)
                    }
                    Spacer(minLength:2)
                    HStack(spacing:6) {
                        PlatformMark(name:c.platform,side:19)
                        Text(labelFor(c)).lineLimit(1)
                        Text(c.lastSaved,style:.time).layoutPriority(1)
                    }.font(.caption).foregroundStyle(.secondary)
                }.frame(maxWidth:.infinity,minHeight:77,alignment:.leading).padding(.vertical,3)
            }.fixedSize(horizontal:false,vertical:true).padding(14)
                .background(family.panel,in:RoundedRectangle(cornerRadius:27))
                .overlay(RoundedRectangle(cornerRadius:27).stroke(.secondary.opacity(0.13),lineWidth:0.7))
        } else if family == .paper && mode == .list {
            VStack(alignment:.leading,spacing:9) {
                HStack {
                    Text(labelFor(c)).lineLimit(1)
                    Spacer()
                    Text(c.lastSaved,style:.date)
                }.font(.caption).foregroundStyle(accent)
                HStack(alignment:.top) {
                    VStack(alignment:.leading,spacing:6) {
                        Text(c.displayTitle).font(.system(.title2,design:.serif,weight:.bold)).lineLimit(type.isAccessibilitySize ? nil : 3)
                        if !summary(c).isEmpty { Text(summary(c)).font(.subheadline).lineSpacing(4).foregroundStyle(.secondary).lineLimit(3) }
                    }
                    Spacer(minLength:0)
                    if !type.isAccessibilitySize && !c.cardImages.isEmpty && pictures > 0 {
                        thumbnail(c,ratio:0.8,corner:4).frame(width:76)
                    }
                }
                HStack {
                    Text(c.personal.readAt == nil ? "未读" : "已打开")
                    if c.isStarred { Image(systemName:"star.fill") }
                    Spacer()
                    Text("\(c.displayBody.count) 字")
                }.font(.caption).foregroundStyle(.secondary)
                if let progress = UserDefaults.standard.object(forKey:"reader.fraction." + c.id.uuidString) as? Double {
                    ProgressView(value:min(1,max(0,progress))).tint(accent)
                }
                Divider().padding(.top,6)
            }.padding(.top,14).contentShape(Rectangle())
        } else { classicCard(c) }
    }
    private func classicCard(_ c:Clip) -> some View {
        let tiled = mode == .grid || mode == .waterfall || mode == .covers
        let compact = !tiled && (mode == .list || (family == .paper && mode == .timeline))
        let social = family == .stream && !tiled
        let titleSize:Font.TextStyle = compact ? .headline : .title3
        let headline:Font = mode == .grid ? .subheadline.weight(.semibold) : .system(titleSize,design:family.design,weight:.bold)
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

                    if c.personal.readAt == nil { Circle().fill(accent).frame(width:6,height:6).accessibilityLabel("未读") }
                    Text(c.displayTitle).font(headline).lineLimit(type.isAccessibilitySize ? nil : 3)
                    if c.isStarred { Image(systemName:"star.fill").font(.caption).foregroundStyle(.tint).accessibilityLabel("星标") }
                }
                if group == .excerpts {
                    Text(c.personal.highlights + "\n" + c.personal.notes).font(.callout).lineLimit(5)
                } else if mode != .grid && length > 0 && !summary(c).isEmpty {
                    Text(summary(c)).font(.subheadline)
                        .lineLimit(compact ? 2 : (mode == .waterfall ? 8 : 4)).foregroundStyle(.secondary)
                }
                if social && !compact && pictures > 0 { picturesFor(c) }
                if social && !c.tagNames.isEmpty {
                    Text(c.tagNames.prefix(4).map { "#" + $0 }.joined(separator:"  ")).font(.footnote).foregroundStyle(accent).lineLimit(2)
                }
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
        .overlay(alignment:.bottom) { if family != .glass && !tiled && !social { Divider() } }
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
        VStack(spacing:0) {
        Button {
            if store.selecting {
                if !store.selectedItems.insert(c.item).inserted { store.selectedItems.remove(c.item) }
            } else {
                position = c.id.uuidString
                store.open(c,list:group == .trash ? nil : rows)
            }
        } label: {
            HStack(spacing:6) {
                if store.selecting {
                    Image(systemName:store.selectedItems.contains(c.item) ? "checkmark.circle.fill" : "circle").foregroundStyle(accent)
                }
                cardBody(c)
            }
            .overlay(alignment:.topTrailing) {
                if Grouping.failures.includes(c) && (searching || mode == .timeline || mode == .waterfall) {
                    Image(systemName:"exclamationmark.circle.fill").foregroundStyle(.orange).background(.background,in:Circle()).accessibilityLabel("待补全")
                }
            }
        }
        .buttonStyle(.plain).accessibilityIdentifier("shelf.open")
        .contextMenu { commands(c) }
        .overlay(alignment:.bottomTrailing) {
            if mode == .waterfall && !store.selecting {
                Menu {
                    commands(c)
                } label: {
                    Image(systemName:"ellipsis").font(.system(size:14,weight:.semibold))
                        .foregroundStyle(.secondary).frame(width:40,height:38).contentShape(Rectangle())
                }.buttonStyle(.plain).accessibilityLabel("更多操作")
            }
        }
        if family == .stream && !store.selecting && mode == .cards && !c.isTrashed {
            HStack {
                Button("整理",systemImage:"tag") { store.organizing = [c] }
                Spacer()
                Button("星标",systemImage:c.isStarred ? "star.fill" : "star") { store.change([c]) { $0.starred = !c.isStarred } }
                Spacer()
                Button("复制",systemImage:"doc.on.doc") { UIPasteboard.general.string = c.original ?? c.displayBody; store.notice = "已复制" }
                Spacer()
                Menu("更多",systemImage:"ellipsis") { commands(c) }
            }.labelStyle(.iconOnly).foregroundStyle(.secondary).padding(.leading,50).frame(height:42)
            Divider()
        }
        }
        .draggable(c.item.uuidString)
        .id(c.id.uuidString)
    }
    @ViewBuilder private func commands(_ c:Clip) -> some View {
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
        Menu("视图与筛选",systemImage:home ? (family == .glass ? "square.grid.2x2" : "ellipsis") : "slider.horizontal.3") {
            if home && family == .glass && sizeClass != .regular {
                Button("侧栏",systemImage:"sidebar.left") { store.sidebar = true }
            }
            if !searching && group != .images {
                Picker("显示方式",selection:layout) {
                    ForEach(LayoutStyle.allCases,id:\.self) { Text($0.rawValue).tag($0) }
                }
            }
            Button("多选",systemImage:"checkmark.circle") { store.selecting = true }
            Button("来源与标签",systemImage:"line.3.horizontal.decrease") { showSources = true }
            if home {
                Button("随机重逢",systemImage:"shuffle") { if let item = rows.randomElement() { store.open(item,list:rows) } }.disabled(rows.isEmpty)
                Button("收藏足迹",systemImage:"chart.bar") { store.go(.statistics) }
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
/// Keep search outside the system toolbar so that the floating tab bar can never cover it.
struct ShelfSearchField:View {
    @Binding var text:String
    let prompt:String
    @FocusState private var focused:Bool
    var body:some View {
        HStack(spacing:9) {
            Image(systemName:"magnifyingglass").foregroundStyle(.secondary).accessibilityHidden(true)
            TextField(prompt,text:$text)
                .textFieldStyle(.plain).focused($focused).submitLabel(.search)
                .textInputAutocapitalization(.never).autocorrectionDisabled()
                .accessibilityIdentifier("library.query")
            if !text.isEmpty {
                Button {
                    text = ""
                } label: {
                    Image(systemName:"xmark.circle.fill").foregroundStyle(.secondary).frame(width:36,height:44)
                }.accessibilityLabel("清空搜索").accessibilityIdentifier("library.clear")
            }
        }.padding(.leading,16).padding(.trailing,7).frame(minHeight:46)
            .background(Color.secondary.opacity(0.12),in:Capsule())
            .contentShape(Capsule()).onTapGesture { focused = true }
            .toolbar {
                ToolbarItemGroup(placement:.keyboard) {
                    Spacer()
                    Button("完成") { focused = false }.accessibilityIdentifier("library.done")
                }
            }
    }
}
struct LocalThumb:View {
    @Environment(\.flowTheme) private var family
    let file:URL
    var radius:CGFloat? = nil
    @State private var image:UIImage?
    var body:some View {
        Color.secondary.opacity(0.07).overlay {
            if let image { Image(uiImage:image).resizable().scaledToFill().accessibilityHidden(true) }
            else { Image(systemName:"photo").foregroundStyle(.secondary) }
        }.clipShape(RoundedRectangle(cornerRadius:radius ?? min(16,family.radius)))
            .task(id:file) {
                image = nil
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

private struct MintBackdrop:View {
    var body:some View {
        GeometryReader { geo in
            ZStack(alignment:.topLeading) {
                FlowTheme.focus.canvas
                RadialGradient(colors:[Color.mint.opacity(0.53),.clear],center:.center,startRadius:0,endRadius:geo.size.width * 0.6)
                    .frame(width:geo.size.width,height:420).offset(x:-geo.size.width * 0.21,y:-164)
            }
        }.ignoresSafeArea().allowsHitTesting(false)
    }
}

struct PlatformMark:View {
    let name:String
    let side:CGFloat
    var muted = false
    @AppStorage("flow.colorPlatforms") private var colorful = true
    private var mark:(String,Color) {
        switch name.lowercased() {
        case "github","github.com": return ("chevron.left.forwardslash.chevron.right",.flow(0x24292E,0x55565C))
        case "x","twitter": return ("xmark",.black)
        case "哔哩哔哩","bilibili","b23.tv": return ("tv",.cyan)
        case "youtube","油管": return ("play.rectangle.fill",.red)
        case "instagram": return ("camera",.pink)
        case "小红书": return ("book.closed.fill",.red)
        case "微博": return ("dot.radiowaves.left.and.right",.orange)
        case "本机": return ("note.text",.indigo)
        default:
            let colors:[Color] = [.purple,.teal,.blue,.indigo,.orange,.pink]
            return ("",colors[name.utf8.reduce(0){ ($0 + Int($1)) % colors.count }])
        }
    }
    var body:some View {
        Group {
            if mark.0.isEmpty { Text(String(name.prefix(1))) }
            else { Image(systemName:mark.0) }
        }.font(.system(size:side * 0.5,weight:.semibold)).foregroundStyle(.white)
            .frame(width:side,height:side)
            .background((muted || !colorful ? Color.gray : mark.1).gradient,in:RoundedRectangle(cornerRadius:side * 0.28))
            .accessibilityLabel(name)
    }
}

private struct SourceChooser:View {
    let rows:[Clip]
    @Binding var filters:Set<Grouping>
    @Environment(\.dismiss) private var dismiss
    @State private var query = ""
    @State private var multiple = false
    var body:some View {
        NavigationStack {
            ScrollView {
                VStack(alignment:.leading,spacing:18) {
                    ForEach(ShelfGroup.make(rows).filter { ["平台","标签","类型"].contains($0.name) }) { section in
                        let choices = section.groups.filter { query.isEmpty || $0.title.localizedCaseInsensitiveContains(query) }
                        if !choices.isEmpty {
                            Text(section.name).font(.headline)
                            LazyVGrid(columns:[GridItem(.adaptive(minimum:96),spacing:8)],spacing:9) {
                                ForEach(choices,id:\.self) { key in
                                    Button {
                                        if filters.contains(key) { filters.remove(key) }
                                        else {
                                            if !multiple { filters = [] }
                                            if section.name != "标签" { filters.subtract(section.groups) }
                                            filters.insert(key)
                                        }
                                        if !multiple { dismiss() }
                                    } label: {
                                        VStack(spacing:5) {
                                            if section.name == "平台" { PlatformMark(name:key.title,side:28) }
                                            Text(key.title).font(.footnote.weight(.medium)).lineLimit(2)
                                            Text("\(rows.lazy.filter(key.includes).count)").font(.caption2).foregroundStyle(.secondary)
                                        }.padding(8).frame(maxWidth:.infinity,minHeight:55)
                                            .background(filters.contains(key) ? Color.accentColor.opacity(0.18) : Color.secondary.opacity(0.08),in:RoundedRectangle(cornerRadius:14))
                                    }.buttonStyle(.plain)
                                }
                            }
                        }
                    }
                    if rows.isEmpty { ContentUnavailableView("暂无来源",systemImage:"globe") }
                }.padding()
            }.navigationTitle("来源与标签").navigationBarTitleDisplayMode(.inline)
                .searchable(text:$query,prompt:"平台、类型或标签")
                .safeAreaInset(edge:.bottom) {
                    HStack {
                        Toggle("组合筛选",isOn:$multiple)
                        Spacer()
                        Button("清除") { filters.removeAll() }.disabled(filters.isEmpty)
                    }.padding().background(.bar)
                }
                .toolbar { Button("完成") { dismiss() } }
        }.presentationDetents([.medium,.large]).presentationDragIndicator(.visible)
    }
}

private struct EmptyShelf:View {
    let theme:FlowTheme
    let add:()->Void
    @Environment(\.flowAccent) private var accent
    @Environment(\.verticalSizeClass) private var height
    @ScaledMetric(relativeTo:.body) private var scale:CGFloat = 1
    private var title:String {
        switch theme {
        case .glass: return "还没有收藏"
        case .focus: return "今天的第一条收藏"
        case .paper: return "书架尚空"
        case .stream: return "还没有动态"
        }
    }
    private func tile(_ symbol:String,_ tone:Color,_ h:CGFloat) -> some View {
        Image(systemName:symbol).font(.system(size:21,weight:.medium))
            .foregroundStyle(tone).frame(width:59,height:h)
            .background(tone.opacity(0.12),in:RoundedRectangle(cornerRadius:13))
    }
    @ViewBuilder private var artwork:some View {
        switch theme {
        case .glass:
            HStack(spacing:6) {
                VStack(spacing:6) { tile("photo",accent,72); tile("link",.indigo,42) }
                VStack(spacing:6) { tile("text.alignleft",.orange,42); tile("play.fill",.teal,72) }
            }.rotationEffect(.degrees(-7))
        case .focus:
            HStack(spacing:18) {
                VStack(spacing:5) {
                    Circle().stroke(accent,lineWidth:2).frame(width:9,height:9)
                    Rectangle().fill(accent.opacity(0.4)).frame(width:1,height:62)
                }
                VStack(alignment:.leading,spacing:3) {
                    Text(Date.now,format:.dateTime.year().month(.wide)).font(.caption).foregroundStyle(.secondary)
                    Text(Date.now,format:.dateTime.day()).font(.system(size:40,weight:.bold,design:.rounded))
                    Text(Date.now,format:.dateTime.weekday(.wide)).font(.caption).foregroundStyle(.secondary)
                }
                Image(systemName:"leaf.fill").font(.largeTitle).foregroundStyle(accent.gradient)
            }.padding(22).background(theme.panel,in:RoundedRectangle(cornerRadius:28))
        case .paper:
            Image(systemName:"book.pages").font(.system(size:68,weight:.thin)).foregroundStyle(accent)
        case .stream:
            VStack(spacing:14) {
                ForEach(0..<3,id:\.self) { i in
                    HStack(spacing:10) {
                        Image(systemName:["camera","quote.bubble","link"][i])
                            .frame(width:32,height:32).background(accent.opacity(0.12),in:Circle())
                        VStack(alignment:.leading,spacing:6) {
                            Capsule().frame(width:i == 1 ? 72 : 100,height:5)
                            Capsule().frame(width:45,height:4).opacity(0.4)
                        }.frame(width:100,alignment:.leading)
                    }.opacity(1-Double(i)*0.27)
                }
            }.foregroundStyle(accent)
        }
    }
    var body:some View {
        VStack(spacing:22) {
            if height != .compact && scale < 1.6 { artwork.accessibilityHidden(true) }
            Text(title).font(.system(.title3,design:theme.design,weight:.semibold))
            Button(action:add) {
                Label("添加收藏",systemImage:"plus").font(.headline).padding(.horizontal,22).frame(minHeight:48)
            }.buttonStyle(.plain).foregroundStyle(accent).flowGlass()
        }.padding()
    }
}
