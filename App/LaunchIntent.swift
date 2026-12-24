import Foundation
import AppIntents

enum LaunchArea:String,AppEnum {
    case capture, search
    static var typeDisplayRepresentation = TypeDisplayRepresentation(name:"摘存页面")
    static var caseDisplayRepresentations:[LaunchArea:DisplayRepresentation] = [
        .capture:DisplayRepresentation(title:"收录"), .search:DisplayRepresentation(title:"搜索")
    ]
}
struct OpenClipFlowArea:OpenIntent {
    static var title:LocalizedStringResource = "打开摘存页面"
    @Parameter(title:"打开") var target:LaunchArea
    init() {}
    init(_ area:LaunchArea) { target = area }
    static let notification = Notification.Name("ClipFlow.open.area")
    static let key = "ClipFlow.requestedArea"
    static var defaults:UserDefaults {
        (Bundle.main.object(forInfoDictionaryKey:"GroupIdentifier") as? String)
            .flatMap { UserDefaults(suiteName:$0) } ?? .standard
    }
    @MainActor func perform() async throws -> some IntentResult {
        Self.defaults.set(target.rawValue,forKey:Self.key)
        NotificationCenter.default.post(name:Self.notification,object:nil)
        return .result()
    }
}
