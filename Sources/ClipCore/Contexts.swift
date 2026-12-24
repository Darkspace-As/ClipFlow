import Foundation

public struct ContextRules:Codable,Equatable {
    public enum Mode:String,Codable,CaseIterable {
        case normal = "常规", economy = "节省流量", privacy = "遮挡内容", night = "夜间"
    }
    public enum Signal:String,Codable,CaseIterable {
        case capture = "正在投屏或录屏", power = "低电量", limited = "低数据模式", cellular = "蜂窝网络"
        case earphones = "耳机已连接", dark = "深色外观", light = "浅色外观"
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
    public func resolve(_ current:Set<Signal>) -> Mode {
        manual ?? entries.first { $0.enabled && !$0.required.isEmpty && current.isSuperset(of:$0.required) }?.mode ?? .normal
    }
}
