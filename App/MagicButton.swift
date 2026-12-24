import SwiftUI
import ClipCore

enum MagicContext:String,CaseIterable {
    case list = "列表", reading = "阅读", selection = "多选", editing = "收录编辑", search = "搜索", coverFlow = "封面流"
}
private enum Trigger:String,CaseIterable {
    case tap = "单击", twice = "双击", triple = "三击", up = "上扫", down = "下扫", left = "左扫", right = "右扫"
}
private enum ShortcutAction:String,CaseIterable {
    case add = "收录", search = "搜索", favorite = "星标", organize = "整理", note = "编辑笔记", export = "导出 ZIP"
    case random = "随机阅读", tasks = "任务", review = "回顾", menu = "动作菜单", close = "返回收藏", none = "无"
    var icon:String {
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
        case .none: return "circle"
        }
    }
    static func available(_ context:MagicContext) -> [Self] {
        var list:[Self] = [.add,.search,.random,.tasks,.review,.close]
        if context == .reading { list = [.note,.favorite,.export] + list }
        if context == .selection { list = [.organize,.favorite,.export] + list }
        return list
    }
    static func preset(_ context:MagicContext,_ trigger:Trigger) -> Self {
        switch trigger {
        case .tap:
            switch context {
            case .reading: return .note
            case .selection: return .organize
            case .editing: return .menu
            default: return .add
            }
        case .twice: return context == .reading ? .favorite : .search
        case .triple: return .random
        case .up: return .menu
        case .down: return .close
        case .left: return .review
        case .right: return .tasks
        }
    }
}
private struct ShortcutMap:Codable {
    var assignments:[String:String] = [:]
    var disabled:[String:[String]] = [:]
    func get(_ context:MagicContext,_ gesture:Trigger) -> ShortcutAction {
        let key = context.rawValue + gesture.rawValue
        return assignments[key].flatMap(ShortcutAction.init(rawValue:)) ?? .preset(context,gesture)
    }
    static func load(_ data:Data) -> Self { (try? JSONDecoder().decode(Self.self,from:data)) ?? Self() }
}
struct MagicButton:View {
    @EnvironmentObject var store:Store
    @Environment(\.accessibilityReduceTransparency) var reduce
    @Environment(\.accessibilityReduceMotion) var staticMotion
    @AppStorage("magic.map") private var map = Data()
    @AppStorage("magic.size") private var size = 54.0
    @AppStorage("magic.hue") private var hue = 0.48
    @AppStorage("magic.delay") private var delay = 5
    @AppStorage("magic.name") private var name = "快捷操作"
    @AppStorage("magic.haptic") private var haptic = true
    @AppStorage("magic.translucent") private var translucent = false
    @State private var menu = false
    let context:MagicContext
    let clip:Clip?
    private var config:ShortcutMap { .load(map) }
    private var primary:ShortcutAction { config.get(context,.tap) }
    var body:some View {
        Image(systemName:primary.icon).font(.title3.weight(.semibold))
            .foregroundStyle(Color.white)
            .frame(width:size,height:size)
            .background(Color(hue:hue,saturation:0.8,brightness:0.48).opacity(translucent && !reduce ? 0.78 : 1),in:Circle())
            .contentShape(Circle()).flowGlass()
            .gesture(LongPressGesture(minimumDuration:0.45).onEnded { _ in run(.menu) }
                .exclusively(before:DragGesture(minimumDistance:20).onEnded { value in
                    let d = value.translation
                    let key:Trigger = abs(d.width) > abs(d.height) ? (d.width > 0 ? .right : .left) : (d.height > 0 ? .down : .up)
                    run(config.get(context,key))
                }).exclusively(before:taps))
            .accessibilityElement(children:.ignore).accessibilityAddTraits(.isButton)
            .accessibilityLabel(name + " · " + primary.rawValue)
            .accessibilityIdentifier("magic.action")
            .accessibilityAction { run(primary) }
            .accessibilityAction(named:"动作菜单") { run(.menu) }
            .dropDestination(for:String.self) { items,_ in
                if store.accept(items) { return true }
                guard !items.isEmpty else { return false }
                store.pendingDrop = items.joined(separator:"\n"); store.go(.inbox); return true
            }
            .popover(isPresented:$menu) {
                VStack(alignment:.leading,spacing:0) {
                    Text(name.isEmpty ? context.rawValue : name).font(.caption).foregroundStyle(.secondary).padding(.bottom,6)
                    ForEach(ShortcutAction.available(context),id:\.self) { action in
                        if !(config.disabled[context.rawValue] ?? []).contains(action.rawValue) {
                            Button(action.rawValue,systemImage:action.icon) { run(action) }
                                .frame(minHeight:44)
                        }
                    }
                    Button("关闭",role:.cancel) { menu = false }.frame(minHeight:44)
                }.padding().presentationCompactAdaptation(.popover)
                    .task(id:delay) {
                        guard delay > 0, !UIAccessibility.isVoiceOverRunning else { return }
                        do { try await Task.sleep(for:.seconds(delay)); menu = false } catch {}
                    }
            }
    }
    private var taps:some Gesture {
        TapGesture(count:3).onEnded { run(config.get(context,.triple)) }
            .exclusively(before:TapGesture(count:2).onEnded { run(config.get(context,.twice)) })
            .exclusively(before:TapGesture().onEnded { run(primary) })
    }
    private func run(_ action:ShortcutAction) {
        guard action != .none else { return }
        if haptic { UIImpactFeedbackGenerator(style:.light).impactOccurred() }
        if action == .menu { withAnimation(staticMotion ? nil : .default) { menu = true }; return }
        menu = false
        let rows = clip.map { [$0] } ?? store.items.filter { store.selectedItems.contains($0.item) }
        if [.favorite,.organize,.export].contains(action) && rows.isEmpty { store.alert = "请先选择收藏。"; return }
        switch action {
        case .add: store.showInbox()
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
            else { store.alert = "暂无其他可阅读收藏。" }
        case .review: store.go(.review)
        case .tasks: store.go(.tasks)
        case .close: store.go(.favorites)
        case .none,.menu: break
        }
    }
}
struct MagicPreferences:View {
    @AppStorage("magic.map") private var map = Data()
    @AppStorage("magic.size") private var size = 54.0
    @AppStorage("magic.hue") private var hue = 0.48
    @AppStorage("magic.delay") private var delay = 5
    @AppStorage("magic.name") private var name = "快捷操作"
    @AppStorage("magic.haptic") private var haptic = true
    @AppStorage("magic.translucent") private var translucent = false
    @AppStorage("magic.leading") private var leading = false
    @State private var context = MagicContext.list
    @State private var query = ""
    private var config:ShortcutMap { .load(map) }
    private func edit(_ change:(inout ShortcutMap)->Void) {
        var updated = config
        change(&updated)
        if let data = try? JSONEncoder().encode(updated) { map = data }
    }
    var body:some View {
        Form {
            Picker("使用位置",selection:$context) {
                ForEach(MagicContext.allCases,id:\.self) { Text($0.rawValue).tag($0) }
            }
            Section("手势") {
                ForEach(Trigger.allCases,id:\.self) { key in
                    Picker(key.rawValue,selection:Binding(get:{ config.get(context,key) },set:{ value in
                        edit { $0.assignments[context.rawValue + key.rawValue] = value.rawValue }
                    })) {
                        ForEach(ShortcutAction.available(context) + [.menu,.none],id:\.self) { Text($0.rawValue).tag($0) }
                    }
                }
                Button("还原此位置预设") {
                    edit { value in
                        for key in Trigger.allCases { value.assignments[context.rawValue + key.rawValue] = nil }
                        value.disabled[context.rawValue] = nil
                    }
                }
            }
            Section("长按动作菜单") {
                ForEach(ShortcutAction.available(context).filter { query.isEmpty || $0.rawValue.contains(query) },id:\.self) { action in
                    Toggle(action.rawValue,isOn:Binding(get:{
                        !(config.disabled[context.rawValue] ?? []).contains(action.rawValue)
                    },set:{ enabled in
                        edit {
                            var items = Set($0.disabled[context.rawValue] ?? [])
                            if enabled { items.remove(action.rawValue) } else { items.insert(action.rawValue) }
                            $0.disabled[context.rawValue] = Array(items)
                        }
                    }))
                }
                Picker("收起菜单",selection:$delay) { Text("3 秒").tag(3); Text("5 秒").tag(5); Text("手动").tag(0) }
            }
            Section("外观与反馈") {
                TextField("名称",text:$name)
                Slider(value:$size,in:44...70) { Text("尺寸") }
                Slider(value:$hue,in:0...1) { Text("颜色") }
                Toggle("主导航左侧贴边",isOn:$leading)
                Toggle("半透明",isOn:$translucent)
                Toggle("触感反馈",isOn:$haptic)
            }
        }.navigationTitle("Magic Button").searchable(text:$query,prompt:"搜索菜单动作")
    }
}
