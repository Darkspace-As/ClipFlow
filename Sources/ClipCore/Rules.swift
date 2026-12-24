import Foundation
import Intake

public struct CaptureRule: Codable, Identifiable, Equatable {
    public enum Field: String, CaseIterable, Codable {
        case link = "含原文链接", host = "域名", platform = "平台", keyword = "标题或正文包含"
        case author = "作者", tag = "有标签", folder = "文件夹", category = "内容类型"
        case video = "含视频", failed = "解析失败", untagged = "没有标签", starred = "已星标"
        public var requiresValue: Bool {
            switch self {
            case .host, .platform, .keyword, .author, .tag, .folder, .category: return true
            default: return false
            }
        }
        var availableBeforeRequest: Bool { self == .link || self == .host || self == .platform }
    }

    public struct Condition: Codable, Identifiable, Equatable {
        public var id = UUID()
        public var field: Field
        public var value: String
        public init(_ field: Field, _ value: String = "") {
            self.field = field
            self.value = value
        }
        func matches(_ clip: Clip) -> Bool {
            let keyword = value.trimmingCharacters(in: .whitespacesAndNewlines)
            if field.requiresValue && keyword.isEmpty { return false }
            func equals(_ text: String) -> Bool { text.caseInsensitiveCompare(keyword) == .orderedSame }
            let link = clip.original.flatMap { URL(string: $0) }
            switch field {
            case .link: return link?.web == true
            case .host:
                guard let link, link.web, let host = link.host?.lowercased() else { return false }
                return equals(host) || host.hasSuffix("." + keyword.lowercased())
            case .platform: return equals(clip.platform)
            case .keyword:
                return clip.displayTitle.localizedCaseInsensitiveContains(keyword) ||
                    clip.displayBody.localizedCaseInsensitiveContains(keyword)
            case .author: return clip.displayAuthor.map(equals) ?? false
            case .folder: return equals(clip.personal.collection)
            case .category: return equals(clip.category)
            case .video: return clip.assets.contains { $0.role == .video }
            case .failed: return clip.bodyResult == .failed
            case .untagged: return clip.tagNames.isEmpty
            case .starred: return clip.isStarred
            case .tag: return clip.tagNames.contains(where: equals)
            }
        }
    }

    public var id = UUID()
    public var name: String
    public var enabled = true
    public var matchAny = false
    public var conditions: [Condition]
    public var addTags = ""
    public var folder = ""
    public var star: Bool?
    public var archive: Bool?
    public var linkOnly = false
    public init(_ name: String = "", conditions: [Condition] = [.init(.link)]) {
        self.name = name
        self.conditions = conditions
    }
    public var hints: [String] {
        var list: [String] = []
        if linkOnly { list.append("只收链接") }
        if let value = addTags.blankNil { list.append("添加标签 " + value) }
        if let value = folder.blankNil { list.append("移至 " + value) }
        if let star { list.append(star ? "星标" : "取消星标") }
        if let archive { list.append(archive ? "归档" : "移出归档") }
        return list
    }
    public func validate() throws {
        guard name.blankNil != nil else { throw Problem("请输入规则名称。") }
        guard !conditions.isEmpty, Set(conditions.map(\.id)).count == conditions.count,
              conditions.allSatisfy({ !$0.field.requiresValue || $0.value.blankNil != nil })
        else { throw Problem("请补全每个条件的值。") }
        for condition in conditions where condition.field == .host {
            let value = condition.value.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !value.contains(where: { "/:?#*@ ".contains($0) }),
                  !value.hasPrefix("."), !value.hasSuffix("."), !value.contains("..") else {
                throw Problem("域名只填主机名，例如 example.org。")
            }
        }
        if linkOnly && !conditions.allSatisfy({ $0.field.availableBeforeRequest }) {
            throw Problem("只收链接发生在请求前，条件只能选择链接、原始域名或平台。")
        }
        guard !hints.isEmpty else { throw Problem("至少配置一个动作。") }
        if addTags.blankNil != nil && tagTokens.isEmpty { throw Problem("请填写有效标签。") }
    }

    var tagTokens: [String] {
        addTags.components(separatedBy: CharacterSet(charactersIn: " ,，\n\t")).filter { !$0.isEmpty }
    }

    func matches(_ item: Clip) -> Bool {
        guard !conditions.isEmpty else { return false }
        if linkOnly && item.original == nil { return false }
        return matchAny ? conditions.contains { $0.matches(item) } : conditions.allSatisfy { $0.matches(item) }
    }

    public static var recipes: [CaptureRule] {
        var link = CaptureRule("只收链接")
        link.linkOnly = true
        var video = CaptureRule("视频稍后看", conditions: [.init(.video)])
        video.addTags = "稍后看"
        video.folder = "视频"
        var visit = CaptureRule("探店想去", conditions: [.init(.keyword, "探店")])
        visit.addTags = "想去"
        visit.star = true
        return [link, video, visit]
    }
}

public struct RuleBook: Codable, Equatable {
    public var revision: UUID
    public var rules: [CaptureRule]
    public init(rules: [CaptureRule] = []) {
        self.rules = rules
        revision = UUID()
    }
    public func validate() throws {
        guard Set(rules.map(\.id)).count == rules.count else { throw Problem("规则编号重复，无法保存。") }
        for rule in rules { try rule.validate() }
    }

    /// Propose a draft from deliberate, repeated folder choices. Never enable automatically.
    public func suggestion(in clips: [Clip]) -> CaptureRule? {
        let grouped = Dictionary(grouping: clips.filter { !$0.isTrashed }, by: \.platform)
        for name in grouped.keys.sorted() where !(name.isEmpty || name == "本机") {
            guard let samples = grouped[name], samples.count >= 3 else { continue }
            let folders = Dictionary(grouping: samples, by: \.personal.collection)
            guard let (folder, examples) = folders.max(by: { $0.value.count < $1.value.count }),
                  !folder.isEmpty, folder != "默认收藏", examples.count >= 3,
                  examples.count * 3 >= samples.count * 2 else { continue }
            let condition = CaptureRule.Condition(.platform, name)
            guard !rules.contains(where: { rule in
                rule.folder == folder && rule.conditions.contains { $0.field == .platform && $0.value == name }
            }) else { continue }
            var result = CaptureRule("将\(name)收至\(folder)", conditions: [condition])
            result.folder = folder
            return result
        }
        return nil
    }

    /// All conditions see the same original. Tags accumulate. First matching assignment
    /// wins for folder, star and archive, independently, in the visible list order.
    public func evaluate(_ clip: Clip, historical: Bool = false) -> RuleDecision {
        var result = clip
        var hits: [String] = [], conflicts: [String] = []
        var seen = Set(clip.tagNames.map { $0.lowercased() })
        var folder: String?, star: Bool?, archive: Bool?
        var linkOnly = false
        for rule in rules where rule.enabled && rule.matches(clip) {
            hits.append(rule.name)
            linkOnly = linkOnly || rule.linkOnly
            for value in rule.tagTokens where seen.insert(value.lowercased()).inserted {
                if !result.personal.tags.isEmpty { result.personal.tags += " " }
                result.personal.tags += value
            }
            if let next = rule.folder.blankNil {
                if let folder {
                    if folder != next { conflicts.append(rule.name + " 的文件夹已让位") }
                } else { folder = next }
            }
            if let next = rule.star {
                if let star {
                    if star != next { conflicts.append(rule.name + " 的星标动作已让位") }
                } else { star = next }
            }
            if let next = rule.archive {
                if let archive {
                    if archive != next { conflicts.append(rule.name + " 的归档动作已让位") }
                } else { archive = next }
            }
        }
        if let folder, historical || clip.personal.collection == "默认收藏" || clip.personal.collection.isEmpty {
            result.personal.collection = folder
        }
        if let star, historical ? star != clip.isStarred : clip.personal.starred == nil {
            result.personal.starred = star
        }
        if let archive, historical ? archive != clip.isArchived : clip.personal.archived == nil {
            result.personal.archived = archive
        }
        return RuleDecision(updated: result, matches: hits, conflicts: conflicts, sourceOnly: linkOnly)
    }

    /// Preview in memory. No file I/O, including directory creation or journal writes.
    public func preview(_ clips: [Clip]) throws -> RulePlan {
        try validate()
        var items = Set<UUID>(), effects: [RuleEffect] = []
        var matches = 0, conflicts = 0, links = 0
        for clip in clips where !clip.isTrashed && clip.personal.hidden != true && items.insert(clip.item).inserted {
            let decision = evaluate(clip, historical: true)
            if !decision.matches.isEmpty { matches += 1 }
            if !decision.conflicts.isEmpty { conflicts += 1 }
            if decision.sourceOnly { links += 1 }
            let before = Organization(clip.personal), after = Organization(decision.updated.personal)
            if before != after {
                effects.append(RuleEffect(title: clip.displayTitle, names: decision.matches, conflicts: decision.conflicts,
                    delta: Delta(item: clip.item, snapshot: clip.id, before: before, after: after)))
            }
        }
        return RulePlan(scope: items.count, matched: matches, conflicts: conflicts, linkMatches: links,
                        changes: effects, book: self)
    }
}

public struct RuleDecision {
    public let updated: Clip
    public let matches, conflicts: [String]
    public let sourceOnly: Bool
}

private struct Organization: Equatable, Codable {
    let tags, folder: String
    let star, archive: Bool?
    let edited: Date?
    init(_ p: Personal) {
        tags = p.tags
        folder = p.collection
        star = p.starred
        archive = p.archived
        edited = p.editedAt
    }
    func assign(to p: inout Personal) {
        p.tags = tags
        p.collection = folder
        p.starred = star
        p.archived = archive
        p.editedAt = edited
    }
}

private struct Delta: Codable, Equatable {
    let item, snapshot: UUID
    let before, after: Organization
    var details: [String] {
        var lines: [String] = []
        if before.tags != after.tags { lines.append("标签 → " + after.tags) }
        if before.folder != after.folder { lines.append("文件夹 → " + after.folder) }
        if before.star != after.star { lines.append(after.star == true ? "加入星标" : "取消星标") }
        if before.archive != after.archive { lines.append(after.archive == true ? "归档" : "移出归档") }
        return lines
    }
}

public struct RuleEffect: Identifiable {
    public let title: String
    public let names, conflicts: [String]
    fileprivate let delta: Delta
    public var id: UUID { delta.item }
    public var details: [String] { delta.details }
}

public struct RulePlan {
    public let scope, matched, conflicts, linkMatches: Int
    public let changes: [RuleEffect]
    fileprivate let book: RuleBook
}

/// Journal contains organization fields only. No raw body, notes, credentials or files.
/// A receipt is durable before the first mutation. Interrupted runs can be resumed.
public struct RuleRun: Codable, Identifiable {
    public enum Phase: String, Codable {
        case applying = "应用中断", applied = "已应用", undoing = "恢复中断", undone = "已恢复"
    }
    public let id: UUID
    public let date: Date
    public let scope, matched: Int
    public fileprivate(set) var phase: Phase
    public fileprivate(set) var changed: Int
    public fileprivate(set) var skipped: Int
    fileprivate var steps: [Delta]
}

extension Library {
    private var ruleFile: URL { inbox.root.at("Rules.json") }
    private var runFile: URL { inbox.root.at("RuleRun.json") }

    public func ruleBook() throws -> RuleBook {
        guard fm.fileExists(atPath: ruleFile.path) else { return RuleBook() }
        let book = try ruleFile.read(RuleBook.self)
        try book.validate()
        return book
    }

    @discardableResult public func saveRuleBook(_ draft: RuleBook) throws -> RuleBook {
        try draft.validate()
        try recoverPendingBackup()
        if fm.fileExists(atPath: ruleFile.path), try ruleBook().revision != draft.revision {
            throw Problem("规则已在其他窗口修改，请重新载入再编辑。")
        }
        let next = RuleBook(rules: draft.rules)
        try inbox.root.mkdir()
        try next.persist(to: ruleFile)
        return next
    }

    public func captureAsLinkOnly(_ input: Input) throws -> Bool {
        guard input.repair == nil, input.forceVersion != true, input.files.isEmpty, input.html == nil,
              input.selection?.blankNil == nil,
              let raw = input.link, let url = URL(string: raw), url.web else { return false }
        var clip = Clip()
        clip.original = raw
        clip.platform = PageAdapter.forURL(url).name
        // If rule data exists but cannot be verified, avoid fetching a link the
        // user might have explicitly classified for offline capture.
        do { return try ruleBook().rules.contains { $0.enabled && $0.linkOnly && $0.matches(clip) } }
        catch { return true }
    }

    public func applyCaptureRules(to clip: Clip) throws -> Clip {
        do { return try ruleBook().evaluate(clip).updated }
        catch {
            var safe = clip
            safe.warnings.append("规则文件无法读取，已保留原始内容。请在自动化页面检查配置。")
            return safe
        }
    }

    public func lastRuleRun() throws -> RuleRun? {
        try fm.fileExists(atPath: runFile.path) ? runFile.read(RuleRun.self) : nil
    }

    /// Reject stale scope, settings or affected fields before replacing the last recovery point.
    @discardableResult public func applyRulePlan(_ plan: RulePlan) throws -> RuleRun {
        guard !plan.changes.isEmpty else { throw Problem("没有需要修改的收藏。") }
        let book = try ruleBook()
        guard book == plan.book else { throw Problem("规则已修改，请重新预览。") }
        if let prior = try lastRuleRun(), prior.phase == .applying || prior.phase == .undoing {
            throw Problem("请先继续或恢复中断的批次。")
        }
        let byID = Dictionary(grouping: try entries(), by: \.item)
        let selected = plan.changes.compactMap { byID[$0.id].flatMap(Clip.preferred) }
        guard try book.preview(selected).changes.map(\.delta) == plan.changes.map(\.delta) else {
            throw Problem("预览后部分收藏发生变化，请重新核对范围。")
        }
        let run = RuleRun(id: UUID(), date: Date(), scope: plan.scope, matched: plan.matched,
                          phase: .applying, changed: 0, skipped: 0, steps: plan.changes.map(\.delta))
        try run.persist(to: runFile)
        return try executeRuleRun(run)
    }

    @discardableResult public func resumeRuleRun(_ id: UUID, undo: Bool) throws -> RuleRun {
        guard var run = try lastRuleRun(), run.id == id else { throw Problem("最近的批次已变更，请重新载入。") }
        if undo && run.phase != .undone {
            run.phase = .undoing
            try run.persist(to: runFile)
        }
        guard run.phase == .applying || run.phase == .undoing else { return run }
        return try executeRuleRun(run)
    }

    private func executeRuleRun(_ input: RuleRun) throws -> RuleRun {
        var run = input
        let restoring = run.phase == .undoing
        let byID = Dictionary(grouping: try entries(), by: \.item)
        var written: [Delta] = []
        for step in run.steps {
            try Task.checkCancellation()
            guard let versions = byID[step.item], let clip = Clip.preferred(versions),
                  clip.id == step.snapshot, !clip.isTrashed, clip.personal.hidden != true else { continue }
            var before = step.before
            var next = clip.personal
            step.after.assign(to: &next)
            next.editedAt = run.date
            var after = Organization(next)
            if restoring { swap(&before, &after) }
            let personal = try updatePersonal(step.item) { personal in
                guard Organization(personal) == before && personal.trashedAt == nil else { return }
                after.assign(to: &personal)
            }
            // Replays count an already-committed sidecar but never append another tag,
            // create a new snapshot or overwrite user changes made after the run.
            if Organization(personal) == after { written.append(step) }
        }
        run.phase = restoring ? .undone : .applied
        run.changed = written.count
        run.skipped = run.steps.count - written.count
        run.steps = restoring ? [] : written
        try run.persist(to: runFile)
        return run
    }
}
