import Foundation
import Intake

public enum Outcome: String, Codable {
    case saved = "已保存", remote = "仅链接", failed = "失败", skipped = "已跳过", partial = "部分取得", unknown = "未取得"
}
public enum Role: String, Codable {
    case image, screenshot, avatar, icon, cover, thumbnail, video, subtitle, document, comment
    public var picture: Bool { [.image,.screenshot,.avatar,.icon,.cover,.thumbnail,.comment].contains(self) }
}
public struct Asset: Codable, Identifiable {
    public var id = UUID()
    public var role: Role
    public var order: Int
    public var source: String?
    public var caption: String?
    public var path: String?
    public var size: Int?
    public var type: String?
    public var result = Outcome.remote
    public var failure: String?
}
public enum CommentMode: String, Codable, CaseIterable {
    case none = "不取评论", visible = "当前可见", first = "前 N 条", authorized = "授权内继续"
}
public struct Comment: Codable, Identifiable {
    public enum Kind: String, Codable { case original, thread, quote }
    public var id: String
    public var parent: String?
    public var author: String?
    public var content: String
    public var time: String?
    public var source: String?
    public var kind = Kind.original
    public var likes: Int?
    public var replies: Int?
    public var assets: [UUID] = []
    public var directTarget: Bool?
    // Temporary while selecting comment pages. Converted to attachment IDs
    // after de-duplication and limiting, before a preview can be published.
    var pendingPictures: [String]?
    enum CodingKeys: String, CodingKey {
        case directTarget, pendingPictures
        case id = "comment_id", parent = "parent_id", author, content, time, source, kind, likes, replies, assets
    }
}

public struct Coverage: Codable {
    public var mode = CommentMode.none
    public var limit = 50
    public var requests = 0
    public var fetched = 0
    public var total: Int?
    public var sort = "页面顺序"
    public var cursor: String?
    public var scope = "本次输入"
    public var stop = "未请求"
    public var date = Date()
}
public struct CommentPage {
    public var items: [Comment]
    public var next: String?
    public var total: Int?
}
public enum Comments {
    public static func collect(mode: CommentMode, limit: Int, budget: Int, seconds: TimeInterval = 20,
        page: (String?) async throws -> CommentPage) async -> ([Comment], Coverage) {
        var log = Coverage(mode: mode, limit: limit)
        var seen = Set<String>(), cursors = Set<String>(), result: [Comment] = []
        guard mode != .none else { return (result,log) }
        log.stop = "请求预算已用完"
        while log.requests < budget {
            guard Date().timeIntervalSince(log.date) < seconds else { log.stop = "时间预算已用完"; break }
            do {
                try Task.checkCancellation()
                log.requests += 1
                let next = try await page(log.cursor)
                log.total = next.total ?? log.total
                log.cursor = next.next
                for item in next.items where !item.id.isEmpty && seen.insert(item.id).inserted {
                    if result.count < limit { result.append(item) }
                }
                if result.count >= limit { log.stop = "达到条数上限"; log.cursor = nil; break }
                guard let cursor = next.next, !cursor.isEmpty else { log.stop = "无后续可靠游标"; break }
                guard mode != .visible else { log.stop = "仅当前页面"; break }
                guard cursors.insert(cursor).inserted else { log.stop = "游标重复"; log.cursor = nil; break }
            } catch { log.stop = "请求中断，请重试"; break }
        }
        log.fetched = result.count
        return (result, log)
    }
}

public enum DuplicatePolicy: String, Codable, CaseIterable {
    case touch = "仅更新最近收藏时间"
    case ignore = "保持原样"
    case version = "保存新版本"
}

public struct Personal: Codable, Equatable {
    // New properties are optional so v1 sidecars and archived snapshots decode without a destructive migration.
    public var starred: Bool?
    public var archived: Bool?
    public var trashedAt: Date?
    public var readAt: Date?
    public var editedAt: Date?
    public var firstCollectedAt: Date?
    public var lastCollectedAt: Date?
    public var titleOverride: String?
    public var authorOverride: String?
    public var cardDescription: String?
    public var coverAssetID: UUID?
    public var bodyOverride: String?
    public var bodySnapshot: UUID?
    public var space: String?
    public var albums: [String]?
    public var hidden: Bool?

    public var notes = ""
    public var highlights = ""
    public var tags = ""
    public var collection = "默认收藏"
    public init() {}
}

public struct Clip: Codable, Identifiable {
    // These sources provide plain text, not active Markdown. Escaping both
    // brackets also prevents ](assets/...) from claiming a local attachment.
    static func sharedLiteral(_ text:String) -> String {
        text.replacingOccurrences(of:"&",with:"&amp;").replacingOccurrences(of:"<",with:"&lt;")
            .replacingOccurrences(of:"[",with:"&#91;").replacingOccurrences(of:"]",with:"&#93;")
    }

    public var id = UUID()
    public var item = UUID()
    public var original: String?
    public var canonical: String?
    public var platform = "本机"
    public var platformID: String?
    public var sourceKind: String?
    public var sourceID: String?
    public var title = ""
    public var author: String?
    public var handle: String?
    public var profile: String?
    public var publishedText: String?
    public var uploadedText: String?
    /// Public page facts at capture time. Kept apart from edited prose and notes.
    public var sourceDetails: String?
    /// Visible slots with no usable URL yet, distinct from failed downloads.
    public var unloadedImages: Int?
    public var published: Date?
    public var modified: Date?
    public var modifiedText: String?
    public var captured = Date()
    public var receivedAt: Date?
    public var parsedAt: Date?
    public var createdAt: Date?
    public var provenance = "用户输入"
    /// Optional on older archives. Only constant rule names or app-defined selectors.
    public var contentRule:String?
    public var contentSourceLabel:String? {
        guard let rule = contentRule else { return nil }
        if rule.hasPrefix("site:") { return "来源页面正文区" }
        if rule.hasPrefix("work:") { return "作品公开字段" }
        if rule == "displayPhoto" { return "作品展示图与页面说明" }
        if rule == "summary" { return "页面摘要" }
        if rule == "schema" { return "网页结构化数据" }
        if rule == "article" { return "网页通用正文区" }
        return nil
    }
    public var adapter = "local/1"
    public var markdown = ""
    public var selection: String?
    public var excerptOnly: Bool?
    public var excerptSource: String?
    public var separateSelection:String? { excerptOnly == true ? nil : selection }
    public var sharedText: String?
    public var ocr = ""
    public var assets: [Asset] = []
    public var comments: [Comment] = []
    public var coverage = Coverage()
    public var personal = Personal()
    public var warnings: [String] = []
    public var bodyResult = Outcome.unknown
    public var correction: String?
    public init() {}
    public var identity: String {
        if let sourceID, !sourceID.isEmpty { return platform + ":id:" + sourceID }
        if let url = canonical ?? original { return platform + ":url:" + url }
        return item.uuidString
    }
    public var displayTitle:String { personal.titleOverride ?? title }
    public var displayAuthor:String? { personal.authorOverride ?? author }
    public var displayBody:String {
        if let source = personal.bodySnapshot, source != id { return markdown }
        return personal.bodyOverride ?? markdown
    }
    public var isStarred:Bool { personal.starred == true }
    public var isArchived:Bool { personal.archived == true }
    public var isTrashed:Bool { personal.trashedAt != nil }
    public var firstSaved:Date { personal.firstCollectedAt ?? createdAt ?? captured }
    public var lastSaved:Date { personal.lastCollectedAt ?? createdAt ?? captured }
    public var tagNames:[String] {
        var known = Set<String>()
        return personal.tags.components(separatedBy:CharacterSet(charactersIn:" ,，\n\t"))
            .filter { !$0.isEmpty && known.insert($0).inserted }
    }
    public var pictures: [Asset] { assets.filter { $0.role.picture } }
    public var failedPictures: [Asset] { pictures.filter { $0.result == .failed && $0.source != nil } }

    /// A failed recapture remains accessible without displacing a readable snapshot.
    public static func preferred(_ versions:[Clip]) -> Clip? {
        if let edited = versions.first(where:{ $0.personal.bodyOverride != nil && $0.personal.bodySnapshot == $0.id }) {
            return edited
        }
        func rank(_ c:Clip) -> Int {
            if c.bodyResult == .saved {
                return (c.unloadedImages ?? 0) > 0 || c.assets.contains(where:{ $0.result == .failed || $0.result == .skipped }) ? 3 : 4
            }
            if !c.markdown.isEmpty || c.assets.contains(where:{ $0.result == .saved }) { return 2 }
            return c.bodyResult == .failed ? 0 : 1
        }
        return versions.max {
            let a = rank($0), b = rank($1)
            if a != b { return a < b }
            if a == 3, $0.platformID == $1.platformID,
               ($0.unloadedImages ?? 0) != ($1.unloadedImages ?? 0) {
                return ($0.unloadedImages ?? 0) > ($1.unloadedImages ?? 0)
            }
            if $0.captured != $1.captured { return $0.captured < $1.captured }
            // A compact iCloud projection and its full snapshot share a capture
            // time. A missing favicon can give both the same partial rank.
            let left = $0.assets.filter { $0.result == .saved && $0.path != nil }.count
            let right = $1.assets.filter { $0.result == .saved && $0.path != nil }.count
            return left == right ? $0.id.uuidString < $1.id.uuidString : left < right
        }
    }
    public var category: String {
        if let kind = sourceKind { return kind }
        if assets.contains(where: { $0.role == .video }) { return "视频" }
        if !pictures.isEmpty && markdown.isEmpty { return "图集" }
        return original == nil ? "资料" : "网页"
    }
    public var summary: String {
        let pending = unloadedImages.flatMap { $0 > 0 ? "，另有 \($0) 处未加载" : nil } ?? ""
        return "图片 \(pictures.filter { $0.result == .saved }.count)/\(pictures.count)\(pending) · 评论 \(comments.count) 条（\(coverage.stop)）"
    }
    public var results: [String: Outcome] {
        func group(_ list: [Asset]) -> Outcome {
            guard let first = list.first else { return .unknown }
            return list.allSatisfy { $0.result == first.result } ? first.result : .partial
        }
        return ["body":bodyResult,"images":(unloadedImages ?? 0) > 0 ? .partial : group(pictures),"video":group(assets.filter { $0.role == .video }),
                "comments":coverage.mode == .none ? .skipped : (comments.isEmpty ? .unknown : .partial),
                "capture": (unloadedImages ?? 0) <= 0 && warnings.isEmpty && !assets.contains(where: { $0.result == .failed || $0.result == .remote })
                    && coverage.mode == .none && (original == nil || bodyResult == .saved) ? .saved : .partial]
    }
    public func matches(_ search: String) -> Bool {
        guard !search.isEmpty else { return true }
        if personal.cardDescription?.localizedCaseInsensitiveContains(search) == true { return true }
        if [sourceDetails,handle,sourceID].contains(where:{ $0?.localizedCaseInsensitiveContains(search) == true }) { return true }
        let fields = [title, displayTitle, displayBody, markdown, correction ?? "", author ?? "", displayAuthor ?? "",
                      original ?? "", excerptSource ?? "", ocr, selection ?? "", sharedText ?? "", platform, personal.space ?? "",
                      personal.notes, personal.tags, personal.highlights, personal.collection]
        if fields.contains(where:{ $0.localizedCaseInsensitiveContains(search) }) { return true }
        return comments.contains { $0.content.localizedCaseInsensitiveContains(search) }
    }
}

public struct CommentRow: Identifiable {
    public let comment: Comment
    public let parentAuthor: String?
    public let depth: Int
    public fileprivate(set) var capturedReplies = 0
    public var id: String { comment.id }
}

public extension Clip {
    /// Keep the archive in acquisition order. Group only the reading view.
    var commentRows: [CommentRow] {
        var authors: [String:String] = [:], children: [String:[Comment]] = [:]
        let ids = Set(comments.map(\.id))
        for item in comments {
            authors[item.id] = item.author
            if let parent = item.parent { children[parent,default:[]].append(item) }
        }
        var seen = Set<String>(), rows: [CommentRow] = []
        func visit(_ item: Comment, depth: Int) {
            guard depth <= 128, seen.insert(item.id).inserted else { return }
            let start = rows.count
            rows.append(CommentRow(comment:item,parentAuthor:item.parent.flatMap { authors[$0] },depth:depth))
            for child in children[item.id] ?? [] { visit(child,depth:depth+1) }
            rows[start].capturedReplies = rows.count - start - 1
        }
        for item in comments where item.parent.map({ ids.contains($0) }) != true { visit(item,depth:0) }
        for item in comments where !seen.contains(item.id) { visit(item,depth:0) }
        return rows
    }
}
