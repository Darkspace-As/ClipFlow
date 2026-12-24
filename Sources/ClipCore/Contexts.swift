import Foundation

public struct ContextRules:Codable,Equatable {
    public enum Mode:String,Codable,CaseIterable {
        case normal = "常规", economy = "节省流量", privacy = "遮挡内容", night = "夜间"
    }
    public enum Signal:String,Codable,CaseIterable {
        case capture = "正在投屏或录屏", power = "低电量", limited = "低数据模式", cellular = "蜂窝网络"
        case earphones = "耳机已连接", dark = "深色外观", light = "浅色外观"
        case focus = "已启用摘存专注过滤器"
        /// Keep encoded v1 names stable. An audio port cannot distinguish a
        /// Bluetooth speaker from a headset.
        public var label:String { self == .earphones ? "耳机或蓝牙音频输出" : rawValue }
    }
    public enum Focus: String, Equatable, Sendable {
        case rules = "加入自动条件", economy = "节省流量", privacy = "遮挡内容", night = "夜间"
        var override: Mode? {
            switch self {
            case .rules: return nil
            case .economy: return .economy
            case .privacy: return .privacy
            case .night: return .night
            }
        }
    }
    public struct Entry:Identifiable,Codable,Equatable {
        public var id = UUID()
        public var enabled = true
        public var required:Set<Signal>
        public var mode:Mode
        public init(_ required:Set<Signal>,mode:Mode) {
            self.required = required
            self.mode = mode
        }
    }
    public var manual:Mode?
    public var entries:[Entry] = []
    public init() {}
    public func resolve(_ current:Set<Signal>, focus:Focus? = nil) -> Mode {
        if let manual { return manual }
        if let selection = focus?.override { return selection }
        let active = focus == nil ? current : current.union([.focus])
        return entries.first { $0.enabled && !$0.required.isEmpty && active.isSuperset(of:$0.required) }?.mode ?? .normal
    }
}

/// Only the filter delivered to this app is known, never the user's system Focus.
/// A delayed foreground lookup cannot undo a newer perform() delivery or exit.
public struct FocusSession: Equatable {
    public enum Status: Equatable { case idle, loading, ready, unavailable }
    public private(set) var selection: ContextRules.Focus?
    public private(set) var status: Status = .idle
    public var checkingOnReturn:Bool { status == .idle || (status == .loading && foreground) }
    private var foreground = false
    private var pending: UUID?
    public init() {}

    public mutating func start(onReturn:Bool = true) -> UUID {
        let id = UUID()
        pending = id
        foreground = onReturn
        status = .loading
        return id
    }

    public mutating func receive(_ value: ContextRules.Focus?, request: UUID? = nil) {
        guard request == nil || request == pending else { return }
        pending = nil
        selection = value
        status = .ready
    }

    public mutating func failed(_ request: UUID) {
        guard request == pending else { return }
        pending = nil
        status = .unavailable
        // A transient failure isn't permission to expose previously obscured content.
    }
    public mutating func timedOut(_ request:UUID) {
        guard request == pending else { return }
        // Release the foreground spinner, but still accept a late result if
        // no subsequent activation, delivery or manual refresh superseded it.
        status = .unavailable
    }
    public mutating func suspend() {
        pending = nil
        status = .idle
        // Keep the last selection until the next current() result is verified.
    }
}
