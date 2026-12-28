import SwiftUI
import UIKit
import ClipCore

private extension MagicCommand {
    var icon: String {
        switch self {
        case .add: return "plus"
        case .search: return "magnifyingglass"
        case .favorite: return "star"
        case .organize: return "folder"
        case .note: return "square.and.pencil"
        case .export: return "square.and.arrow.up"
        case .random: return "shuffle"
        case .tasks: return "checklist"
        case .review: return "calendar"
        case .menu: return "ellipsis"
        case .close: return "bookmark"
        case .categories: return "square.grid.2x2"
        case .starred: return "star.fill"
        case .gallery: return "photo.on.rectangle"
        case .statistics: return "chart.bar"
        case .excerpts: return "quote.opening"
        case .archive: return "archivebox"
        case .unread: return "envelope.badge"
        case .endSelection: return "checkmark.circle"
        case .copySource: return "link"
        case .saveDraft: return "checkmark"
        case .hideKeyboard: return "keyboard.chevron.compact.down"
        case .copyDraft: return "doc.on.doc"
        case .copyNotes: return "note.text"
        case .closeDraft: return "xmark"
        case .axis: return "arrow.up.and.down.and.arrow.left.and.right"
        case .none: return "circle"
        }
    }

    func matches(_ query: String) -> Bool {
        query.isEmpty || rawValue.localizedCaseInsensitiveContains(query)
            || module?.rawValue.localizedCaseInsensitiveContains(query) == true
    }
}

private struct MagicBoundsKey: EnvironmentKey {
    static let defaultValue: MagicBounds? = nil
}

private extension EnvironmentValues {
    var magicBounds: MagicBounds? {
        get { self[MagicBoundsKey.self] }
        set { self[MagicBoundsKey.self] = newValue }
    }
}

extension View {
    /// Keep the hit area inside its actual pane. The system changes this pane's
    /// safe area for the keyboard, bottom navigation and split-view resizing.
    func magicOverlay<Control:View>(_ visible:Bool, size:Double, top:CGFloat = 0,
                                    @ViewBuilder control:@escaping () -> Control) -> some View {
        overlay {
            if visible {
                GeometryReader { proxy in
                    let inset = proxy.safeAreaInsets
                    let bounds = MagicBounds(width:proxy.size.width,height:proxy.size.height,size:size,
                                             left:inset.leading,right:inset.trailing,top:inset.top + top,bottom:inset.bottom)
                    control().environment(\.magicBounds,bounds)
                }
            }
        }
    }
}

struct MagicDraftActions {
    let body: String
    let notes: String
    let changed: Bool
    let save: () -> Void
    let close: () -> Void
}

struct MagicEditorButton: ViewModifier {
    @AppStorage("magic.placement") private var placement = MagicPlacement.bar
    @AppStorage("magic.leading") private var leading = false
    @AppStorage("magic.size") private var size = 54.0
    @AppStorage("magic.showEditor") private var enabled = true
    let draft: MagicDraftActions
    private var control: some View { MagicButton(context:.bodyEditor,clip:nil,draft:draft) }
    func body(content:Content) -> some View {
        content
            .magicOverlay(enabled && placement != .bar,size:size) { control }
            .safeAreaInset(edge:.bottom,alignment:leading ? .leading : .trailing,spacing:0) {
                if enabled && placement == .bar { control.padding(.horizontal,14).padding(.vertical,4) }
            }
    }
}

@MainActor private enum CardDestination {
    static func groups(_ store: Store) -> [(title:String,items:[Grouping])] {
        let clips = store.items
        let pinned = store.organization.entries.compactMap { $0.hidden ? nil : $0.folder?.title }
        let folders = Set(clips.map(\.personal.collection) + pinned).sorted().map(Grouping.folder)
        let tags = Set(clips.flatMap(\.tagNames)).sorted().map(Grouping.tag)
        let spaces = Set(clips.compactMap(\.personal.space)).sorted().map(Grouping.space)
        let albums = Set(clips.flatMap { $0.personal.albums ?? [] }).sorted().map(Grouping.album)
        return [("文件夹",folders),("标签",tags),("空间",spaces),("合集",albums)]
    }
    static func resolve(_ data:Data,store:Store) -> Grouping? {
        guard let key = try? JSONDecoder().decode(Grouping.self,from:data),
              groups(store).contains(where:{ $0.items.contains(key) }) else { return nil }
        return key
    }
}

@MainActor struct MagicButton: View {
    @EnvironmentObject private var store: Store
    @Environment(\.accessibilityReduceTransparency) private var reduce
    @Environment(\.accessibilityReduceMotion) private var staticMotion
    @Environment(\.magicBounds) private var bounds
    @AppStorage("magic.map") private var map = Data()
    @AppStorage("magic.receiver") private var receiver = Data()
    @AppStorage("magic.size") private var size = 54.0
    @AppStorage("magic.hue") private var personalHue:Double?
    @Environment(\.flowAccent) private var accent
    @Environment(\.colorScheme) private var scheme
    private var buttonFill:Color {
        guard let hue = personalHue else { return accent }
        return Color(hue:hue,saturation:0.8,brightness:0.48)
    }
    private var buttonInk:Color { personalHue == nil && scheme == .dark ? .black : .white }
    @AppStorage("magic.name") private var name = "快捷操作"
    @AppStorage("magic.haptic") private var haptic = true
    @AppStorage("magic.translucent") private var translucent = false
    @AppStorage("magic.leading") private var leading = false
    @AppStorage("magic.placement") private var placement = MagicPlacement.bar
    @State private var menu = false
    @State private var message: String?
    @State private var targeting = false
    @State private var pressing = false
    @GestureState private var drag: CGSize? = nil
    let context: MagicContext
    let clip: Clip?
    var draft: MagicDraftActions? = nil
    private var config: MagicMap { .load(map) }
    @State private var navigationOnly = false
    private var dock:Bool { Area.primary.contains(store.area) && [.list,.search,.coverFlow].contains(context) }
    private var primary: MagicCommand { dock ? .add : config.binding(context,.tap) }
    private func activateDock() {
        if store.area == .categories { store.createFolder = true }
        else { store.captureFromButton() }
    }
    private func openDock(_ navigation:Bool) {
        navigationOnly = navigation
        run(.menu)
    }
    private var title: String { name.isEmpty ? "快捷操作" : name }
    private var anchor: MagicAnchor { config.anchor(context,leading:leading).snapped(placement) }

    @ViewBuilder var body: some View {
        if let bounds {
            let translated = bounds.moved(anchor,dx:Double(drag?.width ?? 0),dy:Double(drag?.height ?? 0))
            let center = bounds.center(translated)
            control.position(x:center.x,y:center.y)
        } else {
            control
        }
    }

    @Environment(\.flowTheme) private var family
    private var frosted:Bool { !reduce }
    @ViewBuilder private var touchTarget:some View {
        if dock {
            surface.overlay {
                DockTouch(pressed:$pressing,tap:activateDock,twice:{ openDock(true) },hold:{ openDock(false) })
            }
        } else { surface.gesture(gestures) }
    }
    private var surface: some View {
        let diameter = min(70,max(44,size))
        return Image(systemName:primary.icon).font(.system(size:24,weight:.medium))
            .foregroundStyle(frosted ? (personalHue == nil && family == .glass ? Color.primary : buttonFill) : buttonInk)
            .frame(width:diameter,height:diameter)
            .background {
                if frosted { Color.clear.flowGlass().clipShape(Circle()) }
                else { Circle().fill(buttonFill.opacity(translucent && !reduce ? 0.78 : 1)) }
            }
            .contentShape(Circle())
            .overlay { if targeting || drag != nil { Circle().stroke(.tint,lineWidth:3) } }
            .scaleEffect(!staticMotion && (targeting || drag != nil) ? 1.08 : 1)
            .scaleEffect(pressing && !staticMotion ? 0.90 : 1)
            .animation(staticMotion ? nil : .spring(duration:0.28,bounce:0.32),value:pressing)
            .focusable()
            .onKeyPress(.space,phases:.down) { key in
                guard key.modifiers.isEmpty || key.modifiers == .shift else { return .ignored }
                run(key.modifiers == .shift ? .menu : primary)
                return .handled
            }
    }

    private var control: some View {
        touchTarget
            .accessibilityElement(children:.ignore).accessibilityAddTraits(.isButton)
            .accessibilityLabel(title + " · " + primary.rawValue)
            .accessibilityIdentifier("magic.action")
            .accessibilityAction { if dock { activateDock() } else { run(primary == .none ? .menu : primary) } }
            .accessibilityActions {
                Button("动作菜单") { openDock(false) }
                if dock { Button("导航") { openDock(true) } }
                if bounds != nil {
                    Button("移至左侧") { move(MagicAnchor(x:0,y:anchor.y)) }
                    Button("移至右侧") { move(MagicAnchor(x:1,y:anchor.y)) }
                    Button("上移") { move(MagicAnchor(x:anchor.x,y:anchor.y - 0.15)) }
                    Button("下移") { move(MagicAnchor(x:anchor.x,y:anchor.y + 0.15)) }
                }
            }
            .dropDestination(for:String.self) { items,_ in
                guard draft == nil, !items.isEmpty else { return false }
                let destination = CardDestination.resolve(receiver,store:store)
                if store.accept(items,group:destination) {
                    if destination == nil && clip != nil { store.closeReader() }
                    if let destination { store.notice = "正在整理到“\(destination.title)”" }
                    return true
                }
                guard !items.allSatisfy({ UUID(uuidString:$0) != nil }) else { return false }
                store.pendingDrop = items.joined(separator:"\n")
                store.go(.inbox)
                return true
            } isTargeted: { targeting = draft == nil && $0 }
            .popover(isPresented:$menu) {
                Group {
                    if dock {
                        DockCommands(navigation:navigationOnly,context:context,config:config) { action in
                            menu = false
                            Task { @MainActor in
                                try? await Task.sleep(for:.milliseconds(350))
                                run(action)
                            }
                        }
                    } else {
                        MagicActionMenu(context:context,title:title,config:config,choose:run)
                    }
                }.presentationCompactAdaptation(.popover)
            }
            .alert("快捷操作",isPresented:Binding(get:{ message != nil },set:{ if !$0 { message = nil } })) {
                Button("好",role:.cancel) {}
            } message: { Text(message ?? "") }
    }

    private var gestures: some Gesture {
        let hold = LongPressGesture(minimumDuration:0.45,maximumDistance:14)
            .sequenced(before:DragGesture(minimumDistance:0,coordinateSpace:.global))
            .updating($drag) { value,state,_ in
                if bounds != nil, case .second(true,let move) = value { state = move?.translation ?? .zero }
            }
            .onEnded { value in
                if let bounds, case .second(true,let move?) = value,
                   hypot(move.translation.width,move.translation.height) >= 10 {
                    self.move(bounds.moved(anchor,dx:Double(move.translation.width),dy:Double(move.translation.height)))
                } else { run(.menu) }
            }
        let swipe = DragGesture(minimumDistance:20,coordinateSpace:.global).onEnded { value in
            run(config.swipe(context,dx:value.translation.width,dy:value.translation.height))
        }
        return hold.exclusively(before:swipe).exclusively(before:taps)
    }

    private var taps: some Gesture {
        TapGesture(count:3).onEnded { run(config.binding(context,.triple)) }
            .exclusively(before:TapGesture(count:2).onEnded { run(config.binding(context,.twice)) })
            .exclusively(before:TapGesture().onEnded { run(primary) })
    }

    private func move(_ anchor:MagicAnchor) {
        var updated = config
        updated.position(anchor.snapped(placement),in:context)
        guard let data = try? JSONEncoder().encode(updated) else { return }
        if haptic { UIImpactFeedbackGenerator(style:.light).impactOccurred() }
        withAnimation(staticMotion ? nil : .easeOut(duration:0.16)) { map = data }
    }

    private func copy(_ text:String?) {
        guard let text, !text.isEmpty else { message = "没有可复制的内容。"; return }
        UIPasteboard.general.string = text
        if draft != nil { message = "已复制。" } else { store.notice = "已复制" }
    }

    private func run(_ action:MagicCommand) {
        guard action != .none, action != .axis else { return }
        if haptic { UIImpactFeedbackGenerator(style:.light).impactOccurred() }
        if action == .menu { withAnimation(staticMotion ? nil : .default) { menu = true }; return }
        guard MagicCommand.available(context).contains(action) else { return }
        menu = false
        let rows = clip.map { [$0] } ?? store.items.filter { store.selectedItems.contains($0.item) }
        if [.favorite,.organize,.export,.archive,.unread].contains(action) && rows.isEmpty {
            message = "请先选择收藏。"
            return
        }
        switch action {
        case .add: store.captureFromButton()
        case .search: store.go(.search)
        case .favorite:
            let star = rows.contains { !$0.isStarred }
            store.change(rows) { $0.starred = star }
        case .organize: store.organizing = rows
        case .note: store.editTarget = clip?.id
        case .export: store.perform {
            if rows.count == 1 { store.exportURL = try await store.library.export(rows[0],zipped:true) }
            else { store.exportURL = try await store.library.batchExport(rows) }
        }
        case .random:
            if let choice = store.items.filter({ !$0.isArchived && $0.id != clip?.id }).randomElement() { store.open(choice) }
            else { message = "暂无其他可阅读收藏。" }
        case .review: store.go(.review)
        case .tasks: store.go(.tasks)
        case .close: store.go(.favorites)
        case .categories: store.go(.categories)
        case .starred: store.go(.starred)
        case .gallery: store.go(.gallery)
        case .statistics: store.go(.statistics)
        case .excerpts: store.go(.excerpts)
        case .archive: store.change(rows) { $0.archived = true }
        case .unread: store.change(rows) { $0.readAt = nil }
        case .endSelection: store.endSelection()
        case .copySource: copy(clip?.original ?? clip?.canonical)
        case .saveDraft:
            guard let draft, draft.changed else { message = "暂无待保存的修改。"; return }
            draft.save()
        case .hideKeyboard:
            UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder),to:nil,from:nil,for:nil)
        case .copyDraft: copy(draft?.body)
        case .copyNotes: copy(draft?.notes)
        case .closeDraft: draft?.close()
        case .none,.menu,.axis: break
        }
    }
}

private struct DockTouch:UIViewRepresentable {
    @Binding var pressed:Bool
    let tap:()->Void
    let twice:()->Void
    let hold:()->Void
    @MainActor final class TouchView:UIView {
        var owner:DockTouch?
        override func touchesBegan(_ touches:Set<UITouch>,with event:UIEvent?) { owner?.pressed = true }
        override func touchesEnded(_ touches:Set<UITouch>,with event:UIEvent?) { owner?.pressed = false }
        override func touchesCancelled(_ touches:Set<UITouch>,with event:UIEvent?) { owner?.pressed = false }
        @objc func singleTap() { owner?.tap() }
        @objc func doubleTap() { owner?.twice() }
        @objc func held(_ gesture:UILongPressGestureRecognizer) {
            if gesture.state == .began {
                owner?.pressed = false
                owner?.hold()
            }
        }
    }
    func makeUIView(context:Context) -> TouchView {
        let view = TouchView(frame:.zero)
        view.owner = self
        let one = UITapGestureRecognizer(target:view,action:#selector(TouchView.singleTap))
        let two = UITapGestureRecognizer(target:view,action:#selector(TouchView.doubleTap))
        two.numberOfTapsRequired = 2
        let hold = UILongPressGestureRecognizer(target:view,action:#selector(TouchView.held(_:)))
        hold.minimumPressDuration = 1.2
        hold.allowableMovement = 24
        one.require(toFail:two)
        one.require(toFail:hold)
        view.addGestureRecognizer(one)
        view.addGestureRecognizer(two)
        view.addGestureRecognizer(hold)
        return view
    }
    func updateUIView(_ view:TouchView,context:Context) { view.owner = self }
}

private struct DockCommands:View {
    @Environment(\.dismiss) private var dismiss
    let navigation:Bool
    let context:MagicContext
    let config:MagicMap
    let choose:(MagicCommand)->Void
    private var actions:[MagicCommand] {
        if navigation { return [.close,.starred,.gallery,.statistics,.excerpts] }
        let pinned = config.shortcuts(context).filter { $0 != .none }
        let fallback:[MagicCommand] = [.add,.search,.categories,.random,.review,.tasks]
        return Array((pinned.isEmpty ? fallback.filter { config.enabled($0,in:context) } : pinned).prefix(8))
    }
    var body:some View {
        if navigation {
            VStack(spacing:0) {
                ForEach(actions,id:\.self) { action in
                    Button { choose(action) } label: {
                        Label(action == .close ? "首页" : action.rawValue,systemImage:action.icon)
                            .frame(maxWidth:.infinity,minHeight:46,alignment:.leading).contentShape(Rectangle())
                    }
                }
            }.buttonStyle(.plain).padding(.horizontal,20).padding(.vertical,8).frame(width:205)
        } else {
            ZStack {
                Button { dismiss() } label: {
                    Image(systemName:"xmark").frame(width:44,height:44).flowGlass()
                }.accessibilityLabel("收起")
                ForEach(actions.indices,id:\.self) { i in
                    let action = actions[i]
                    let angle = 2 * Double.pi * Double(i) / Double(max(1,actions.count))
                    Button { choose(action) } label: {
                        VStack(spacing:3) {
                            Image(systemName:action.icon).foregroundStyle(.white).frame(width:40,height:40)
                                .background(Color.accentColor.gradient,in:Circle())
                            Text(action == .add ? "粘贴" : action.rawValue).font(.caption2).lineLimit(1).minimumScaleFactor(0.65)
                        }.frame(width:66)
                    }.offset(x:94 * sin(angle),y:-94 * cos(angle))
                }
            }.buttonStyle(.plain).frame(width:264,height:264)
        }
    }
}

private struct MagicActionMenu: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver
    @Environment(\.accessibilitySwitchControlEnabled) private var switchControl
    @Environment(\.dynamicTypeSize) private var type
    @AppStorage("magic.delay") private var delay = 5
    @State private var query = ""
    @FocusState private var editing: Bool
    @GestureState private var browsing = false
    let context: MagicContext
    let title: String
    let config: MagicMap
    let choose: (MagicCommand) -> Void
    private var automatic: Bool { delay > 0 && !voiceOver && !switchControl && !editing && !browsing && query.isEmpty }
    private var shortcuts: [MagicCommand] {
        let pinned = config.shortcuts(context).filter { $0 != .none }
        let defaults:[MagicCommand] = [.add,.search,.categories,.random,.review,.tasks,.note,.favorite,.organize,.export,.saveDraft,.hideKeyboard,.copyDraft,.closeDraft]
        let valid = defaults.filter { MagicCommand.available(context).contains($0) && config.enabled($0,in:context) }
        return Array((pinned.isEmpty ? valid : pinned).prefix(8)).filter { $0.matches(query) }
    }
    private var wheel:some View {
        let entries = shortcuts
        let colors:[Color] = [.indigo,.blue,.orange,.teal,.pink,.purple,.green,.red]
        return ZStack {
            Button { dismiss() } label: {
                Image(systemName:"xmark").font(.headline).frame(width:46,height:46).flowGlass()
            }.accessibilityLabel("收起")
            ForEach(entries.indices,id:\.self) { i in
                let action = entries[i]
                let angle = 2 * Double.pi * Double(i) / Double(max(1,entries.count))
                Button { choose(action) } label: {
                    VStack(spacing:3) {
                        Image(systemName:action.icon).foregroundStyle(.white).frame(width:38,height:38)
                            .background(colors[i].gradient,in:Circle())
                        Text(action.rawValue).font(.caption2).lineLimit(1).minimumScaleFactor(0.65).frame(width:66)
                    }
                }.offset(x:99 * sin(angle),y:-99 * cos(angle))
            }
        }.buttonStyle(.plain).frame(maxWidth:.infinity).frame(height:260)
    }

    var body: some View {
        VStack(spacing:10) {
            HStack {
                Text(title).font(.headline).lineLimit(2)
                Spacer()
                Button("关闭",systemImage:"xmark.circle.fill") { dismiss() }
                    .labelStyle(.iconOnly).frame(minWidth:44,minHeight:44)
            }
            TextField("搜索动作",text:$query).textFieldStyle(.roundedBorder).focused($editing)
            ScrollView {
                VStack(alignment:.leading,spacing:8) {
                    if !shortcuts.isEmpty && !type.isAccessibilitySize && !voiceOver && !switchControl && query.isEmpty {
                        wheel
                    } else if !shortcuts.isEmpty {
                        let columns = Array(repeating:GridItem(.flexible()),count:type.isAccessibilitySize ? 1 : 2)
                        LazyVGrid(columns:columns) {
                            ForEach(shortcuts,id:\.self) { action in
                                Button { choose(action) } label: {
                                    Label(action.rawValue,systemImage:action.icon)
                                        .frame(maxWidth:.infinity,minHeight:44)
                                }.buttonStyle(.bordered)
                            }
                        }
                    }
                    ForEach(config.modules(context),id:\.self) { module in
                        let actions = config.menu(module,in:context,matching:query).filter { !shortcuts.contains($0) }
                        if !actions.isEmpty {
                            Text(module.rawValue).font(.caption).foregroundStyle(.secondary)
                            ForEach(actions,id:\.self) { action in
                                Button { choose(action) } label: {
                                    Label(action.rawValue,systemImage:action.icon)
                                        .frame(maxWidth:.infinity,minHeight:44,alignment:.leading)
                                        .contentShape(Rectangle())
                                }
                            }
                        }
                    }
                    if !MagicCommand.available(context).contains(where:{ config.enabled($0,in:context) && $0.matches(query) }) {
                        Text(query.isEmpty ? "菜单为空，可在 Magic Button 设置中添加动作。" : "没有匹配的动作。")
                            .foregroundStyle(.secondary)
                    }
                }
            }
            .scrollDismissesKeyboard(.interactively)
            .simultaneousGesture(DragGesture(minimumDistance:8).updating($browsing) { _,active,_ in active = true })
        }
        .padding()
        .frame(minWidth:240,idealWidth:302,maxWidth:360,minHeight:175,idealHeight:420,maxHeight:550)
        .task(id:automatic) {
            guard automatic else { return }
            do { try await Task.sleep(for:.seconds(delay)); dismiss() } catch {}
        }
    }
}

@MainActor struct MagicPreferences: View {
    @EnvironmentObject private var store: Store
    @AppStorage("magic.map") private var map = Data()
    @AppStorage("magic.size") private var size = 54.0
    @AppStorage("magic.hue") private var personalHue:Double?
    @Environment(\.flowAccent) private var accent
    @Environment(\.colorScheme) private var scheme
    private var buttonFill:Color {
        guard let hue = personalHue else { return accent }
        return Color(hue:hue,saturation:0.8,brightness:0.48)
    }
    private var buttonInk:Color { personalHue == nil && scheme == .dark ? .black : .white }
    @AppStorage("magic.delay") private var delay = 5
    @AppStorage("magic.name") private var name = "快捷操作"
    @AppStorage("magic.haptic") private var haptic = true
    @AppStorage("magic.translucent") private var translucent = false
    @AppStorage("magic.leading") private var leading = false
    @AppStorage("magic.showEditor") private var showEditor = true
    @AppStorage("magic.placement") private var placement = MagicPlacement.bar
    @AppStorage("magic.receiver") private var receiver = Data()
    @State private var context = MagicContext.list
    @State private var query = ""
    @State private var pending: MagicPreset?
    private var config: MagicMap { .load(map) }

    private func edit(_ change:(inout MagicMap)->Void) {
        var updated = config
        change(&updated)
        if let data = try? JSONEncoder().encode(updated) { map = data }
    }

    var body: some View {
        Form {
            Section {
                Picker("使用位置",selection:$context) {
                    ForEach(MagicContext.allCases,id:\.self) { Text($0.rawValue).tag($0) }
                }
                Menu("应用预设") {
                    ForEach(MagicPreset.available(context),id:\.self) { preset in
                        Button(preset.rawValue) { pending = preset }
                    }
                }
                .confirmationDialog("替换当前情境的手势、动作槽和菜单？",isPresented:Binding(
                    get:{ pending != nil },set:{ if !$0 { pending = nil } }
                ),titleVisibility:.visible,presenting:pending) { preset in
                    Button("应用“\(preset.rawValue)”") { edit { $0.apply(preset,in:context) } }
                    Button("取消",role:.cancel) {}
                }
            } footer: {
                Text("手势、动作槽、菜单和悬浮坐标分别按情境保存。正文编辑只提供当前草稿的操作。")
            }
            if query.isEmpty {
                placementSection
                gestureSection
                slotSection
            }
            moduleSections
            if query.isEmpty {
                dropSection
                appearance
            }
        }
        .navigationTitle("悬浮快捷按钮")
        .searchable(text:$query,prompt:"搜索菜单动作或模块")
    }

    private var placementSection: some View {
        Section {
            Picker("位置模式",selection:$placement) {
                ForEach(MagicPlacement.allCases,id:\.self) { Text($0.rawValue).tag($0) }
            }
            Toggle("默认靠左",isOn:$leading)
            Toggle("正文编辑时显示",isOn:$showEditor)
            if placement != .bar {
                Button("重置“\(context.rawValue)”的位置") { edit { $0.position(nil,in:context) } }
            }
        } header: {
            Text("显示位置")
        } footer: {
            Text(placement == .bar ? "跟随导航和阅读工具栏。主页面双击显示导航，按住约 1.2 秒显示快捷操作。" : "长按后拖动调整位置，直接轻扫执行手势。坐标随窗口和键盘高度调整。")
        }
    }

    private func gesturePicker(_ key:MagicTrigger) -> some View {
        Picker(key.rawValue,selection:Binding(
            get:{ config.binding(context,key) },
            set:{ value in edit { $0.bind(value,to:key,in:context) } }
        )) {
            ForEach(MagicMap.choices(context,key),id:\.self) { Text($0.rawValue).tag($0) }
        }
    }

    private var gestureSection: some View {
        Section {
            ForEach(MagicTrigger.allCases.filter { !$0.diagonal },id:\.self) { gesturePicker($0) }
            DisclosureGroup("斜向轻扫") {
                ForEach(MagicTrigger.allCases.filter(\.diagonal),id:\.self) { gesturePicker($0) }
            }
        } header: {
            Text("手势")
        } footer: {
            Text("斜扫默认沿用偏移较大的横向或纵向动作。长按始终可打开菜单。外接键盘聚焦按钮时，空格执行单击，Shift + 空格打开菜单。")
        }
    }

    private var slotSection: some View {
        Section {
            ForEach(0..<MagicMap.slotCount,id:\.self) { index in
                Picker("快捷位 \(index + 1)",selection:Binding(
                    get:{ config.shortcuts(context)[index] },
                    set:{ action in edit { $0.setSlot(index,to:action,in:context) } }
                )) {
                    ForEach([MagicCommand.none] + MagicCommand.available(context),id:\.self) { Text($0.rawValue).tag($0) }
                }
            }
            Picker("收起菜单",selection:$delay) {
                Text("3 秒").tag(3)
                Text("5 秒").tag(5)
                Text("手动").tag(0)
            }
        } header: {
            Text("长按菜单 · 动作槽")
        } footer: {
            Text("快捷位优先显示，重复选择会交换位置。搜索、滚动和使用旁白或切换控制时暂停自动收起。")
        }
    }

    @ViewBuilder private var moduleSections: some View {
        ForEach(config.modules(context),id:\.self) { module in
            let actions = MagicCommand.available(context).filter { $0.module == module && $0.matches(query) }
            if !actions.isEmpty {
                Section {
                    ForEach(actions,id:\.self) { action in
                        Toggle(isOn:Binding(get:{ config.enabled(action,in:context) },set:{ shown in
                            edit { $0.show(action,shown,in:context) }
                        })) {
                            Label(action.rawValue,systemImage:action.icon)
                        }
                    }
                } header: {
                    HStack {
                        Text("菜单模块 · \(module.rawValue)")
                        Spacer()
                        Menu {
                            Button("上移模块",systemImage:"arrow.up") { edit { $0.move(module,up:true,in:context) } }
                                .disabled(config.modules(context).first == module)
                            Button("下移模块",systemImage:"arrow.down") { edit { $0.move(module,up:false,in:context) } }
                                .disabled(config.modules(context).last == module)
                            Button("显示整个模块") { edit { $0.showModule(module,true,in:context) } }
                            Button("隐藏整个模块并清空对应快捷位") { edit { $0.showModule(module,false,in:context) } }
                        } label: {
                            Image(systemName:"ellipsis.circle").frame(minWidth:44,minHeight:44)
                        }.accessibilityLabel("调整\(module.rawValue)模块")
                    }
                }
            }
        }
        if !MagicCommand.available(context).contains(where:{ $0.matches(query) }) {
            Text("当前情境没有匹配的动作。").foregroundStyle(.secondary)
        } else {
            Text("关闭动作会从菜单和快捷位移除，已有手势绑定仍然有效。").font(.footnote).foregroundStyle(.secondary)
        }
    }

    private var dropSection: some View {
        let target = CardDestination.resolve(receiver,store:store)
        return Section {
            Menu {
                Button("每次打开整理面板") { receiver = Data() }
                ForEach(CardDestination.groups(store),id:\.title) { group in
                    if !group.items.isEmpty {
                        Menu(group.title) {
                            ForEach(group.items,id:\.self) { item in
                                Button(item.title) {
                                    if let data = try? JSONEncoder().encode(item) { receiver = data }
                                }
                            }
                        }
                    }
                }
            } label: {
                LabeledContent("卡片拖入",value:target?.title ?? "每次询问")
            }
        } header: {
            Text("接收分类")
        } footer: {
            Text("仅应用于拖入的收藏卡片。文件夹与空间替换当前归属，标签与合集追加。目标不存在时打开整理面板。")
        }
    }

    private var appearance: some View {
        Section("外观与反馈") {
            TextField("名称",text:$name)
            HStack {
                Image(systemName:config.binding(context,.tap).icon)
                    .font(.title3.weight(.semibold)).foregroundStyle(buttonInk)
                    .frame(width:size,height:size)
                    .background(buttonFill,in:Circle())
                    .accessibilityHidden(true)
                Text(name.isEmpty ? "快捷操作" : name)
            }
            LabeledContent("尺寸",value:"\(Int(size)) 点")
            Slider(value:$size,in:44...70,step:1) { Text("尺寸") }
            Toggle("跟随主题色",isOn:Binding(get:{ personalHue == nil },set:{ personalHue = $0 ? nil : 0.48 }))
            if personalHue != nil {
                Slider(value:Binding(get:{ personalHue ?? 0.48 },set:{ personalHue = $0 }),in:0...1) { Text("颜色") }
            }
            Toggle("半透明",isOn:$translucent)
            Toggle("触感反馈",isOn:$haptic)
        }
    }
}
