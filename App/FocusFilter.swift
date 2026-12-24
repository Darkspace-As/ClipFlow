import Foundation
import AppIntents
import Combine
import ClipCore

enum ClipFocusAction: String, AppEnum {
    case rules, privacy, economy, night

    static let typeDisplayRepresentation = TypeDisplayRepresentation(name: "摘存情景")
    static let caseDisplayRepresentations: [ClipFocusAction: DisplayRepresentation] = [
        .rules: DisplayRepresentation(title: "加入自动条件"),
        .privacy: DisplayRepresentation(title: "遮挡内容"),
        .economy: DisplayRepresentation(title: "节省流量"),
        .night: DisplayRepresentation(title: "夜间")
    ]

    var selection: ContextRules.Focus {
        switch self {
        case .rules: return .rules
        case .privacy: return .privacy
        case .economy: return .economy
        case .night: return .night
        }
    }
}

struct ClipFlowFocusFilter: SetFocusFilterIntent {
    static let title: LocalizedStringResource = "切换摘存情景"
    static let description: IntentDescription? = IntentDescription("专注模式期间临时切换摘存情景，或与其他自动条件组合。摘存内的手动设置优先。")

    // The system supplies the default (nil) configuration again when a filter ends.
    @Parameter(title: "专注期间") var action: ClipFocusAction?

    init() {}
    init(_ setting: ClipFocusAction) { action = setting }

    var displayRepresentation: DisplayRepresentation {
        let label = action?.selection.rawValue ?? "不切换"
        return DisplayRepresentation(title: "摘存情景", subtitle: "\(label)")
    }

    static func suggestedFocusFilters(for context: FocusFilterSuggestionContext) async -> [Self] {
        [Self(.night), Self(.privacy), Self(.economy), Self(.rules)]
    }

    @MainActor static let changes = PassthroughSubject<ContextRules.Focus?, Never>()

    @MainActor func perform() async throws -> some IntentResult {
        Self.changes.send(action?.selection)
        return .result()
    }
}
