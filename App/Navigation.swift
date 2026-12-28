import SwiftUI
import Combine
import ClipCore
import Intake
import CoreSpotlight
import Darwin

/// The directory is a wakeup signal only. Receipt.commit publishes by rename.
/// No polling, and no file descriptor while locked or in the background.
private enum DeliveryChanges {
    @MainActor static func observe(_ store:Store) async {
        let directory = store.library.inbox.pending
        let fd = directory.withUnsafeFileSystemRepresentation { path in
            path.map { Darwin.open($0,O_EVTONLY) } ?? -1
        }
        guard fd >= 0 else { return }
        let source = DispatchSource.makeFileSystemObjectSource(fileDescriptor:fd,eventMask:.write,
                                                               queue:.global(qos:.utility))
        let (updates,stream) = AsyncStream<Void>.makeStream(bufferingPolicy:.bufferingNewest(1))
        source.setEventHandler { _ = stream.yield(()) }
        source.setCancelHandler { _ = Darwin.close(fd) }
        source.activate()
        defer { source.cancel(); stream.finish() }
        // Close the race between the initial scan and enabling notifications.
        stream.yield(())
        for await _ in updates {
            do { try await Task.sleep(for:.milliseconds(180)) } catch { return }
            await store.receivePublished()
        }
    }
}

enum Area:String,CaseIterable,Identifiable {
    case favorites = "收藏", categories = "分类", search = "搜索", inbox = "收录", tasks = "任务", starred = "星标"
    case review = "回顾", statistics = "统计", excerpts = "摘录", gallery = "图库", archive = "已归档", trash = "回收站"
    case rules = "自动化", settings = "设置"
    var id:Self { self }
    static let primary:[Self] = [.favorites,.categories,.search]
    var tabName:String { self == .favorites ? "首页" : self == .categories ? "文件夹" : rawValue }
    var icon:String {
        switch self {
        case .favorites: return "list.bullet"
        case .categories: return "folder.fill"
        case .search: return "magnifyingglass"
        case .inbox: return "tray.and.arrow.down"
        case .tasks: return "checklist"
        case .starred: return "star"
        case .review: return "calendar"
        case .statistics: return "chart.bar"
        case .gallery: return "photo.on.rectangle"
        case .excerpts: return "quote.opening"
        case .archive: return "archivebox"
        case .trash: return "trash"
        case .rules: return "bolt"
        case .settings: return "gearshape"
        }
    }
    var filter:Grouping? {
        switch self {
        case .gallery: return .images
        case .starred: return .starred
        case .archive: return .archived
        case .trash: return .trash
        case .excerpts: return .excerpts
        default: return nil
        }
    }
}
struct Home:View {
    @EnvironmentObject private var store:Store
    @EnvironmentObject var context:ContextState
    @Environment(\.scenePhase) private var phase
    @Environment(\.horizontalSizeClass) private var size
    @AppStorage("flow.family") private var family = FlowTheme.glass
    @AppStorage("flow.mode") private var mode = FlowMode.system
    @AppStorage("flow.accent") private var theme = Palette.automatic
    @Environment(\.colorScheme) private var scheme
    private var displayMode:ColorScheme? { context.mode == .night ? .dark : mode.scheme }
    private var accent:Color { theme.tint(family,hue:hue,cover:cover,scheme:displayMode ?? scheme) }
    @AppStorage("magic.leading") var leading = false
    @AppStorage("magic.placement") private var magicPlacement = MagicPlacement.bar
    @AppStorage("magic.size") private var magicSize = 54.0

    @AppStorage("customHue") var hue = 0.51
    @AppStorage("automaticPaste") var paste = false
    @AppStorage("lastPasteChange") var previous = -1
    @State private var cover:Color = .teal
    @State private var deferredURLs = [URL]()
    @State private var unlocked = false
    @AppStorage("lockEnabled") var protect = false
    private var compact:Bool { size != .regular }
    private var locked:Bool { protect && (!unlocked || phase == .background) }
    private var showingReader:Binding<Bool> {
        Binding(get:{ compact && store.selection != nil },set:{ if !$0 && compact { store.closeReader() } })
    }
    var body:some View {
        protectedWindow
            .modifier(WidgetSharing())
            .onReceive(NotificationCenter.default.publisher(for:OpenClipFlowArea.notification)) { _ in if !locked { consumeLaunch() } }
            .onReceive(NotificationCenter.default.publisher(for:.inboxUpdated)) { _ in if !locked { store.showInbox() } }
            .onChange(of:phase) { _,p in if p == .background { unlocked = false } }
            .onChange(of:protect) { _,enabled in
                store.index.sync(store.clips)
                if enabled { unlocked = true }
            }
            .onOpenURL { url in
                if locked { deferredURLs.append(url) } else { handleURL(url) }
            }
            .onContinueUserActivity(CSSearchableItemActionType) { activity in
                if !locked, let value = activity.userInfo?[CSSearchableItemActivityIdentifier] as? String,
                   let id = UUID(uuidString:value) { store.openIndexed(id) }
            }
            .task(id:canObserveInbox) {
                guard canObserveInbox else { return }
                await DeliveryChanges.observe(store)
            }
            .task(id:coverSource) { await updateCover() }
            .environment(\.flowTheme,family)
            .environment(\.flowAccent,accent)
            .preferredColorScheme(displayMode)
            .tint(accent)
            .fontDesign(family.design)
    }

    private var protectedWindow:some View {
        Group {
            if locked { UnlockPage(unlocked:$unlocked) }
            else {
                libraryWindow
            }
        }
        .modifier(ContextShield(enabled:!locked))
    }

    private var libraryWindow:some View {
        layout
            .modifier(PlaybackHost())
            .overlay(alignment:.bottom) {
                if store.pastePanel {
                    LinkPanel()
                        .transition(reduceMotion ? .opacity : .move(edge:.bottom).combined(with:.opacity))
                }
            }
            .animation(reduceMotion ? nil : .snappy(duration:0.30),value:store.pastePanel)
            .sheet(isPresented:Binding(get:{ !store.organizing.isEmpty },set:{ if !$0 { store.organizing = [] } })) {
                OrganizeSheet(rows:store.organizing).modifier(ContextShield())
            }
            .fullScreenCover(isPresented:showingReader) {
                NavigationStack { detail }.modifier(Feedback()).modifier(ContextShield())
            }
            .modifier(Feedback(active:!showingReader.wrappedValue))
            .modifier(AutomaticLibraryBackup())
            .modifier(ICloudLibrarySync())
            .onChange(of:phase,initial:true) { _,p in if p == .active { activate() } }
    }

    private var canObserveInbox:Bool {
        phase == .active && !locked && !store.localOnly && !store.loadingLibrary
    }

    private var coverSource:URL? {
        guard theme == .cover, !locked, let row = store.items.first(where:{ !$0.localImages.isEmpty }),
              let path = row.cardImages.first?.path else { return nil }
        return store.library.saved(row.id).appending(path:path)
    }
    private func updateCover() async {
        guard let file = coverSource else { cover = .teal; return }
        let shade = await Palette.sample(file)
        if !Task.isCancelled { cover = shade }
    }

    private func consumeLaunch() {
        guard let value = OpenClipFlowArea.defaults.string(forKey:OpenClipFlowArea.key), let area = LaunchArea(rawValue:value) else { return }
        OpenClipFlowArea.defaults.removeObject(forKey:OpenClipFlowArea.key)
        if area == .capture { store.captureFromButton() } else { store.go(.search) }
    }
    private func handleURL(_ url:URL) {
        if url.isFileURL { store.openDocument(url) }
        else { store.route(url) }
    }

    private func activate() {
        consumeLaunch()
        store.resume()
        if !deferredURLs.isEmpty {
            let pending = deferredURLs
            deferredURLs.removeAll()
            for url in pending { handleURL(url) }
            return
        }
        if paste && phase == .active {
            let board = UIPasteboard.general
            if board.changeCount != previous {
                previous = board.changeCount
                if board.hasStrings, let value = board.string, !Inbox.links(value).isEmpty {
                    store.saveLinks(value)
                }
            }
        }
    }
    @ViewBuilder private var layout:some View {
        if compact {
            GeometryReader { geo in
                let width = min(355,geo.size.width * 0.84)
                ZStack(alignment:.leading) {
                    family.canvas.ignoresSafeArea()
                    if store.sidebar {
                        NavigationStack { Sidebar() }.frame(width:width)
                            .transition(.move(edge:.leading))
                    }
                    compactPage
                        .allowsHitTesting(!store.sidebar)
                        .accessibilityHidden(store.sidebar)
                        .overlay {
                            if store.sidebar {
                                Color.black.opacity(0.08).ignoresSafeArea().onTapGesture { store.sidebar = false }
                                    .gesture(DragGesture().onEnded { if $0.translation.width < -24 { store.sidebar = false } })
                            }
                        }
                        .clipShape(RoundedRectangle(cornerRadius:store.sidebar ? 34 : 0).inset(by:store.sidebar ? 0 : -160))
                        .shadow(color:.black.opacity(store.sidebar ? 0.14 : 0),radius:20)
                        .offset(x:store.sidebar ? width : 0)
                }.animation(reduceMotion ? nil : .snappy(duration:0.29),value:store.sidebar)
            }
        } else {
            NavigationSplitView {
                Sidebar().navigationSplitViewColumnWidth(min:190,ideal:226,max:280)
            } content: {
                page.magicOverlay(!store.pastePanel && magicPlacement != .bar,size:magicSize,top:48) { magic }
                    .safeAreaInset(edge:.bottom,alignment:leading ? .leading : .trailing,spacing:0) {
                        if !store.pastePanel && magicPlacement == .bar { magic.padding(12) }
                    }
                    .navigationSplitViewColumnWidth(min:290,ideal:410)
            } detail: {
                NavigationStack { detail }
            }
        }
    }
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var type
    @GestureState private var slide:CGFloat? = nil
    private var slidingTabs:some View {
        GeometryReader { geometry in
            let width = max(1,geometry.size.width / CGFloat(Area.primary.count))
            let position = CGFloat(Area.primary.firstIndex(of:store.area) ?? 0) * width
            ZStack(alignment:.leading) {
                Capsule().fill(accent.opacity(0.16))
                    .frame(width:width,height:50)
                    .scaleEffect(x:slide == nil ? 1 : 1.10,y:slide == nil ? 1 : 1.04)
                    .animation(reduceMotion ? nil : .spring(duration:0.32,bounce:0.30),value:slide != nil)
                    .offset(x:slide ?? position)
                    .animation(reduceMotion || slide != nil ? nil : .spring(duration:0.42,bounce:0.20),value:slide ?? position)
                HStack(spacing:0) {
                    ForEach(Area.primary) { choice in tab(choice).frame(width:width) }
                }
            }.contentShape(Capsule())
            .simultaneousGesture(DragGesture(minimumDistance:6,coordinateSpace:.local)
                .updating($slide) { value,state,_ in
                    state = min(2 * width,max(0,value.location.x - width / 2))
                }.onEnded { value in
                    let target = Area.primary[max(0,min(2,Int(value.location.x / width)))]
                    selectTab(target)
                })
        }.frame(height:50)
    }
    private var mainArea:Bool { Area.primary.contains(store.area) && store.group == nil && store.definition == nil }
    private var compactPage:some View {
        page
            .transition(reduceMotion ? .identity : .opacity.combined(with:.scale(scale:0.977)))
            .animation(reduceMotion ? nil : .smooth(duration:0.29),value:store.area)
            .magicOverlay(!store.pastePanel && mainArea && magicPlacement != .bar && !store.selecting,size:magicSize,top:48) { magic }
            .safeAreaInset(edge:.bottom,spacing:0) {
                if mainArea && !store.selecting && !store.pastePanel {
                    VStack(spacing:4) {
                        if let id = store.current ?? store.savingID, let input = store.queue.first(where:{ $0.id == id }) {
                            Button { store.go(.tasks) } label: {
                                HStack(spacing:12) {
                                    ProgressView()
                                    VStack(alignment:.leading,spacing:4) {
                                        Text(store.current == nil ? "正在保存…" : "正在读取内容…").font(.subheadline.weight(.semibold))
                                        Text(input.link.flatMap { URL(string:$0)?.host } ?? "本机内容").font(.caption).foregroundStyle(.secondary)
                                    }
                                    Spacer()
                                    Image(systemName:"chevron.right").foregroundStyle(.secondary)
                                }.padding(.horizontal,18).padding(.vertical,11).flowGlass()
                            }.buttonStyle(.plain).padding(.horizontal,18)
                        }
                        HStack(spacing:10) {
                            if magicPlacement == .bar && leading { magic }
                            slidingTabs.padding(4).flowGlass()
                            if magicPlacement == .bar && !leading { magic }
                        }.padding(.horizontal,18).padding(.vertical,6)
                    }
                }
            }
    }
    private func selectTab(_ target:Area) {
        guard store.area != target else { return }
        withAnimation(reduceMotion ? nil : .snappy(duration:0.36,extraBounce:0.10)) {
            store.go(target)
        }
    }
    private func tab(_ choice:Area) -> some View {
        let active = store.area == choice
        return Button {
            selectTab(choice)
        } label: {
            VStack(spacing:3) {
                Group {
                    Image(systemName:choice.icon).font(.system(size:21,weight:active ? .semibold : .regular))
                        .scaleEffect(active && !reduceMotion ? 1.10 : 1)
                        .symbolEffect(.bounce,value:active && !reduceMotion ? choice.icon : "")
                }
                if !type.isAccessibilitySize {
                    Text(choice.tabName).font(.caption2.weight(.medium)).lineLimit(1)
                }
            }.frame(maxWidth:.infinity,minHeight:48).contentShape(Capsule())
                .foregroundStyle(active ? accent : Color.primary)
        }.buttonStyle(FlowPressStyle()).accessibilityLabel(choice.tabName).accessibilityIdentifier(choice.rawValue)
            .accessibilityAddTraits(active ? .isSelected : [])
    }
    private var magic:some View {
        let group = store.group ?? store.area.filter
        let key = Shelf.scope(store.area,group,store.definition)
        return ShelfMagic(area:store.area,group:group,selection:store.selecting,key:key,theme:family).id(key + family.rawValue)
    }
    @ViewBuilder private var detail:some View {
        if let clip = store.selection { Reader(initial:clip).id(clip.id) }
        else { ContentUnavailableView("选择一条收藏",systemImage:"text.book.closed",description:Text("从列表打开文章、照片或视频。")) }
    }
    private var page:some View {
        NavigationStack {
            Group {
                switch store.area {
                case .inbox: CaptureList()
                case .categories: Categories()
                case .review: ReviewPage()
                case .statistics: StatisticsPage()
                case .rules: RulePage()
                case .tasks: Jobs()
                case .settings: Preferences()
                default: Shelf(group:store.group ?? store.area.filter,area:store.area,definition:store.definition,theme:family)
                }
            }
            .safeAreaInset(edge:.top) {
                if store.loadingLibrary {
                    ProgressView("正在读取本机收藏").padding(8)
                } else if let issue = store.recoveryNotice {
                    HStack {
                        Text(issue).font(.footnote)
                        Button("重新读取") { store.resume() }
                    }.padding(10).background(.regularMaterial)
                }
            }
            .flowPage()
            .navigationTitle(store.definition?.name ?? store.group?.title ?? (store.area == .favorites ? "" : store.area.tabName))
            .navigationBarTitleDisplayMode(mainArea && (store.area == .search || store.area == .categories) ? .large : .inline)
            .toolbar {
                if store.group != nil || store.definition != nil {
                    ToolbarItem(placement:.topBarLeading) {
                        Button("返回文件夹",systemImage:"chevron.backward") { store.go(.categories) }
                    }
                } else if compact && !mainArea {
                    ToolbarItem(placement:.topBarLeading) {
                        Button("返回",systemImage:"chevron.backward") { store.go(.favorites) }
                    }
                } else if compact && mainArea && store.area != .favorites {
                    ToolbarItem(placement:.topBarLeading) {
                        Button("侧栏",systemImage:"line.3.horizontal") { store.sidebar = true }
                    }
                }

            }
        }
        .id(store.pathID)
        .dropDestination(for:URL.self) { values,_ in
            let remote = values.filter { $0.web }
            if !remote.isEmpty { store.saveLinks(remote.map(\.absoluteString).joined(separator:"\n")) }
            let local = values.filter { $0.isFileURL }
            if !local.isEmpty { store.receive(local,screenshots:false,stageZIP:true) }
            if !local.isEmpty { store.go(.inbox) }
            return !remote.isEmpty || !local.isEmpty
        }
    }
}

struct Sidebar:View {
    @Environment(\.flowAccent) private var accent
    @Environment(\.horizontalSizeClass) private var size
    @EnvironmentObject var store:Store
    var body:some View {
        List {
            Section { ForEach(Area.primary) { row($0) } }
            let folders = Set(store.items.map(\.personal.collection).filter { !$0.isEmpty && $0 != "默认收藏" })
            if !folders.isEmpty {
                Section("文件夹") {
                    ForEach(folders.sorted().prefix(6),id:\.self) { name in
                        Button(name,systemImage:"folder") { store.go(.favorites,group:.folder(name)) }
                    }
                }
            }
            Section {
                row(.tasks).badge(store.queue.count)
                row(.starred)
                row(.review)
                row(.statistics)
                row(.excerpts)
                row(.gallery)
            }
            Section { row(.archive); row(.trash); row(.settings).keyboardShortcut(",") }
        }.navigationTitle("摘存")
        .toolbar {
            if size != .regular {
                ToolbarItem(placement:.confirmationAction) { Button("关闭",systemImage:"xmark") { store.sidebar = false } }
            }
        }.listStyle(.sidebar).flowPage()
    }
    private func row(_ area:Area) -> some View {
        Button(area.tabName,systemImage:area.icon) { store.go(area) }
            .listRowBackground(store.area == area ? accent.opacity(0.12) : Color.clear)
    }
}

struct Feedback:ViewModifier {
    @EnvironmentObject var store:Store
    var active = true
    @State private var temporary:URL?
    func body(content:Content) -> some View {
        content
            .sheet(isPresented:Binding(get:{ active && store.exportURL != nil },set:{ if !$0 { store.exportURL = nil } }),
                   onDismiss:cleanup) {
                if let url = store.exportURL { Activity(url:url).onAppear { temporary = url } }
            }
            .alert("摘存",isPresented:Binding(get:{ active && store.alert != nil },set:{ if !$0 { store.alert = nil } })) {
                Button("好",role:.cancel) {}
            } message: { Text(store.alert ?? "") }
            .overlay(alignment:.bottom) {
                if let notice = store.notice, active {
                    Text(notice).font(.callout).padding().flowGlass().padding(.horizontal,16).padding(.bottom,80).allowsHitTesting(false).task(id:notice) {
                        do { try await Task.sleep(for:.seconds(2)); store.notice = nil } catch {}
                    }
                }
            }
    }
    private func cleanup() {
        guard let url = temporary else { return }
        temporary = nil
        let dir = url.deletingLastPathComponent().resolvingSymlinksInPath()
        if UUID(uuidString:dir.lastPathComponent) != nil,
           dir.deletingLastPathComponent().path == FileManager.default.temporaryDirectory.resolvingSymlinksInPath().path {
            try? FileManager.default.removeItem(at:dir)
        }
    }
}
struct ContextShield:ViewModifier {
    @EnvironmentObject var context:ContextState
    var enabled = true
    func body(content:Content) -> some View {
        let checking = enabled && context.checkingOnReturn
        let covered = enabled && context.concealsContent
        content.accessibilityHidden(covered).allowsHitTesting(!covered).overlay {
            if covered {
                ZStack {
                    Color(uiColor:.systemBackground).ignoresSafeArea()
                    if checking {
                        ProgressView("正在核对情景")
                    } else {
                        ContentUnavailableView {
                            Label("已遮挡收藏",systemImage:"eye.slash")
                        } description: {
                            Text("情景模式已启用")
                        } actions: {
                            Button("临时显示") { context.reveal = true }
                        }
                    }
                }
            }
        }
    }
}

private struct LinkPanel:View {
    @EnvironmentObject private var store:Store
    @FocusState private var focus:Bool
    private func dismiss() {
        focus = false
        store.pastePanel = false
    }
    @State private var text = ""
    @State private var sent = false
    @State private var invalid = false
    @State private var folder = Store.defaults.string(forKey:"futureDestination") ?? "默认收藏"
    private var names:[String] {
        let saved = store.items.map(\.personal.collection)
        let pinned = store.organization.entries.compactMap { $0.hidden ? nil : $0.folder?.title }
        return Set(saved + pinned + [folder,"默认收藏"]).filter { !$0.isEmpty }.sorted()
    }
    private func submit(_ value:String) {
        guard !sent else { return }
        sent = store.saveLinks(value,folder:folder)
        if sent { dismiss() } else { invalid = true }
    }
    var body:some View {
        ZStack(alignment:.bottom) {
            Color.clear.contentShape(Rectangle()).onTapGesture { dismiss() }
            VStack(spacing:5) {
                if invalid {
                    Text("请检查链接").font(.caption).padding(8).flowGlass()
                }
                HStack(spacing:0) {
                    Button("收起",systemImage:"chevron.down") { dismiss() }
                        .labelStyle(.iconOnly).frame(width:44,height:44)
                        .accessibilityIdentifier("link.close")
                    TextField("https://…",text:$text)
                        .keyboardType(.URL).textInputAutocapitalization(.never).autocorrectionDisabled()
                        .focused($focus).onSubmit { submit(text) }
                        .accessibilityIdentifier("link.input")
                    Menu {
                        Picker("保存到文件夹",selection:$folder) {
                            ForEach(names,id:\.self) { name in Text(name).tag(name) }
                        }
                    } label: {
                        Image(systemName:folder == "默认收藏" ? "folder" : "folder.fill")
                            .frame(width:44,height:44)
                    }.accessibilityLabel("保存到文件夹").accessibilityValue(folder)
                    PasteButton(payloadType:String.self) { values in submit(values.joined(separator:"\n")) }
                        .buttonBorderShape(.capsule).controlSize(.small).fixedSize()
                }
                .padding(.leading,2).padding(.trailing,8).padding(.vertical,3)
                .flowGlass()
            }.frame(maxWidth:580).padding(.horizontal,14).padding(.bottom,6)
        }
        .task {
            await Task.yield()
            if !Task.isCancelled { focus = true }
        }
        .task(id:text) {
            invalid = false
            guard !text.isEmpty else { return }
            do { try await Task.sleep(for:.milliseconds(1500)) } catch { return }
            if !Task.isCancelled { submit(text) }
        }
    }
}
