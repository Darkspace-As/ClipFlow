import Foundation

/// The localized values are the keys already stored in the v1 magic.map preference.
public enum MagicContext: String, CaseIterable, Codable, Sendable {
    case list = "列表", reading = "阅读", selection = "多选", editing = "收录编辑"
    case search = "搜索", coverFlow = "封面流", bodyEditor = "正文编辑"
}

public enum MagicTrigger: String, CaseIterable, Sendable {
    case tap = "单击", twice = "双击", triple = "三击", up = "上扫", down = "下扫", left = "左扫", right = "右扫"
    case upLeft = "左上扫", upRight = "右上扫", downLeft = "左下扫", downRight = "右下扫"

    public var diagonal: Bool { [.upLeft,.upRight,.downLeft,.downRight].contains(self) }
    static func direction(dx: Double, dy: Double, diagonals: Bool) -> Self? {
        guard dx.isFinite, dy.isFinite, hypot(dx,dy) >= 20 else { return nil }
        let x = abs(dx), y = abs(dy)
        if diagonals && min(x,y) >= max(x,y) * 0.5 {
            if dy < 0 { return dx < 0 ? .upLeft : .upRight }
            return dx < 0 ? .downLeft : .downRight
        }
        return x > y ? (dx > 0 ? .right : .left) : (dy > 0 ? .down : .up)
    }
}

public enum MagicModule: String, CaseIterable, Sendable {
    case capture = "收录与任务", organize = "整理", read = "阅读与导出", navigate = "导航", draft = "编辑草稿"
}

public enum MagicCommand: String, CaseIterable, Sendable {
    case add = "收录", search = "搜索", favorite = "星标", organize = "整理", note = "编辑笔记", export = "导出 ZIP"
    case random = "随机阅读", tasks = "任务", review = "回顾", menu = "动作菜单", close = "返回收藏", none = "无"
    case categories = "分类", starred = "查看星标", gallery = "图库", statistics = "统计", excerpts = "摘录"
    case archive = "归档所选", unread = "标为未读", endSelection = "结束多选", copySource = "复制原文链接"
    case saveDraft = "保存修改", hideKeyboard = "收起键盘", copyDraft = "复制正文草稿", copyNotes = "复制笔记草稿"
    case closeDraft = "结束编辑", axis = "沿用横向或纵向"

    public var module: MagicModule? {
        switch self {
        case .add,.tasks: return .capture
        case .organize,.favorite,.archive,.unread,.endSelection: return .organize
        case .note,.copySource,.export,.random: return .read
        case .close,.search,.categories,.starred,.gallery,.statistics,.review,.excerpts: return .navigate
        case .saveDraft,.hideKeyboard,.copyDraft,.copyNotes,.closeDraft: return .draft
        case .none,.menu,.axis: return nil
        }
    }

    public static func available(_ context: MagicContext) -> [Self] {
        let common: [Self] = [.add,.search,.random,.tasks,.review,.close,.categories,.starred,.gallery,.statistics,.excerpts]
        switch context {
        case .reading: return [.note,.favorite,.export,.copySource] + common
        case .selection: return [.organize,.favorite,.export,.archive,.unread,.endSelection] + common
        case .bodyEditor: return [.saveDraft,.hideKeyboard,.copyDraft,.copyNotes,.closeDraft]
        default: return common
        }
    }

    static func standard(_ context: MagicContext, _ trigger: MagicTrigger) -> Self {
        if trigger.diagonal { return .axis }
        if context == .bodyEditor {
            switch trigger {
            case .tap: return .hideKeyboard
            case .twice: return .saveDraft
            case .triple: return .copyDraft
            case .down: return .hideKeyboard
            case .left: return .copyNotes
            case .right: return .copyDraft
            default: return .menu
            }
        }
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
        default: return .axis
        }
    }
}

public enum MagicPreset: String, CaseIterable, Sendable {
    case standard = "默认手势", capture = "快速收录", browse = "回顾浏览", organize = "批量整理", edit = "专注编辑"
    public static func available(_ context: MagicContext) -> [Self] {
        if context == .bodyEditor { return [.standard,.edit] }
        return context == .selection ? [.standard,.organize,.browse,.capture] : [.standard,.capture,.browse]
    }
    fileprivate var slots: [MagicCommand] {
        switch self {
        case .standard: return []
        case .capture: return [.add,.tasks,.categories,.search]
        case .browse: return [.random,.review,.gallery,.starred]
        case .organize: return [.organize,.favorite,.export,.unread]
        case .edit: return [.saveDraft,.hideKeyboard,.copyNotes,.copyDraft]
        }
    }
}

public enum MagicPlacement: String, CaseIterable, Sendable {
    case bar = "跟随工具栏", free = "自由悬浮", edge = "左右贴边"
}

/// Persist relative coordinates, never a physical screen size or keyboard height.
public struct MagicAnchor: Codable, Equatable, Sendable {
    public let x: Double
    public let y: Double
    public init(x: Double, y: Double) {
        self.x = x.isFinite ? min(max(x,0),1) : 1
        self.y = y.isFinite ? min(max(y,0),1) : 1
    }
    public func snapped(_ placement: MagicPlacement) -> Self {
        Self(x:placement == .edge ? (x < 0.5 ? 0 : 1) : x,y:y)
    }
}

public struct MagicBounds: Sendable {
    private let left: Double
    private let top: Double
    private let width: Double
    private let height: Double

    public init(width:Double, height:Double, size:Double, left:Double, right:Double, top:Double, bottom:Double) {
        func axis(_ length:Double,_ start:Double,_ end:Double) -> (Double,Double) {
            let length = length.isFinite ? max(0,length) : 0
            let margin = min(70,max(size,44))/2 + 10
            let low = max(start,0), high = max(0,length - max(end,0))
            if high - low < margin * 2 { return (min(length,(max(low,0) + high)/2),0) }
            return (low + margin,high - low - margin*2)
        }
        (self.left,self.width) = axis(width,left,right)
        (self.top,self.height) = axis(height,top,bottom)
    }

    public func center(_ anchor:MagicAnchor) -> (x:Double,y:Double) {
        let safe = MagicAnchor(x:anchor.x,y:anchor.y)
        return (left + safe.x * width,top + safe.y * height)
    }

    public func moved(_ anchor:MagicAnchor, dx:Double, dy:Double) -> MagicAnchor {
        MagicAnchor(x:width > 0 ? anchor.x + dx/width : anchor.x,
                    y:height > 0 ? anchor.y + dy/height : anchor.y)
    }
}

public struct MagicMap: Codable, Sendable {
    private var assignments: [String:String] = [:]
    private var disabled: [String:[String]] = [:]
    // Optional for existing preferences. Keep unknown keys when editing another context.
    private var slots: [String:[String]]?
    private var anchors: [String:MagicAnchor]?
    private var moduleOrder: [String:[String]]?
    public static let slotCount = 4
    public init() {}
    public static func load(_ data:Data) -> Self { (try? JSONDecoder().decode(Self.self,from:data)) ?? Self() }

    public func binding(_ context:MagicContext, _ trigger:MagicTrigger) -> MagicCommand {
        if let raw = assignments[context.rawValue + trigger.rawValue], let value = MagicCommand(rawValue:raw),
           Self.choices(context,trigger).contains(value) { return value }
        return .standard(context,trigger)
    }

    public static func choices(_ context:MagicContext, _ trigger:MagicTrigger) -> [MagicCommand] {
        (trigger.diagonal ? [.axis] : []) + MagicCommand.available(context) + [.menu,.none]
    }

    public mutating func bind(_ action:MagicCommand, to trigger:MagicTrigger, in context:MagicContext) {
        guard Self.choices(context,trigger).contains(action) else { return }
        assignments[context.rawValue + trigger.rawValue] = action.rawValue
    }

    public func swipe(_ context:MagicContext, dx:Double, dy:Double) -> MagicCommand {
        guard let key = MagicTrigger.direction(dx:dx,dy:dy,diagonals:true) else { return .none }
        let action = binding(context,key)
        if action == .axis, let direct = MagicTrigger.direction(dx:dx,dy:dy,diagonals:false) {
            return binding(context,direct)
        }
        return action
    }

    public func enabled(_ action:MagicCommand, in context:MagicContext) -> Bool {
        MagicCommand.available(context).contains(action) && !(disabled[context.rawValue] ?? []).contains(action.rawValue)
    }

    public mutating func show(_ action:MagicCommand, _ visible:Bool, in context:MagicContext) {
        guard MagicCommand.available(context).contains(action) else { return }
        var hidden = Set(disabled[context.rawValue] ?? [])
        if visible { hidden.remove(action.rawValue) }
        else {
            hidden.insert(action.rawValue)
            if let index = shortcuts(context).firstIndex(of:action) { setSlot(index,to:.none,in:context) }
        }
        disabled[context.rawValue] = hidden.sorted()
    }

    public func shortcuts(_ context:MagicContext) -> [MagicCommand] {
        let raw = slots?[context.rawValue] ?? []
        var seen = Set<MagicCommand>()
        return (0..<Self.slotCount).map { index in
            guard raw.indices.contains(index), let action = MagicCommand(rawValue:raw[index]),
                  enabled(action,in:context), seen.insert(action).inserted else { return .none }
            return action
        }
    }

    public mutating func setSlot(_ index:Int, to value:MagicCommand, in context:MagicContext) {
        guard (0..<Self.slotCount).contains(index), value == .none || MagicCommand.available(context).contains(value) else { return }
        var actions = shortcuts(context)
        if value != .none {
            if let previous = actions.firstIndex(of:value) { actions[previous] = actions[index] }
            show(value,true,in:context)
        }
        actions[index] = value
        if slots == nil { slots = [:] }
        slots?[context.rawValue] = actions.map(\.rawValue)
    }

    public func menu(_ module:MagicModule, in context:MagicContext, matching query:String = "") -> [MagicCommand] {
        let pinned = shortcuts(context)
        return MagicCommand.available(context).filter {
            $0.module == module && enabled($0,in:context) && !pinned.contains($0) &&
            (query.isEmpty || $0.rawValue.localizedCaseInsensitiveContains(query) ||
             module.rawValue.localizedCaseInsensitiveContains(query))
        }
    }

    public func modules(_ context:MagicContext) -> [MagicModule] {
        let available = Set(MagicCommand.available(context).compactMap(\.module))
        let saved = (moduleOrder?[context.rawValue] ?? []).compactMap(MagicModule.init(rawValue:))
        var seen = Set<MagicModule>()
        return (saved + MagicModule.allCases).filter { available.contains($0) && seen.insert($0).inserted }
    }

    public mutating func move(_ module:MagicModule, up:Bool, in context:MagicContext) {
        var modules = self.modules(context)
        guard let index = modules.firstIndex(of:module) else { return }
        let destination = index + (up ? -1 : 1)
        guard modules.indices.contains(destination) else { return }
        modules.swapAt(index,destination)
        if moduleOrder == nil { moduleOrder = [:] }
        moduleOrder?[context.rawValue] = modules.map(\.rawValue)
    }

    public mutating func showModule(_ module:MagicModule, _ visible:Bool, in context:MagicContext) {
        for command in MagicCommand.available(context) where command.module == module {
            show(command,visible,in:context)
        }
    }

    public mutating func apply(_ preset:MagicPreset, in context:MagicContext) {
        guard MagicPreset.available(context).contains(preset) else { return }
        for trigger in MagicTrigger.allCases { assignments[context.rawValue + trigger.rawValue] = nil }
        disabled[context.rawValue] = nil
        slots?[context.rawValue] = nil
        moduleOrder?[context.rawValue] = nil
        for (index,command) in preset.slots.enumerated() {
            setSlot(index,to:command,in:context)
            let trigger: MagicTrigger = [.tap,.twice,.triple,.right][index]
            bind(command,to:trigger,in:context)
        }
    }

    public func anchor(_ context:MagicContext, leading:Bool) -> MagicAnchor {
        anchors?[context.rawValue] ?? MagicAnchor(x:leading ? 0 : 1,y:1)
    }
    public mutating func position(_ value:MagicAnchor?, in context:MagicContext) {
        if anchors == nil { anchors = [:] }
        anchors?[context.rawValue] = value
    }
}
