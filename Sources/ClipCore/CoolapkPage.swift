import Foundation
import Intake
import SwiftSoup

/// Normalize attributed, visible HTML before the common child-first extractor
/// detaches comment rows. An invitation to open the native app is never a row.
struct CoolapkPage {
    private(set) var total: Int?
    private(set) var appPrompt = false
    private(set) var hotOnly = false

    init(_ document: Document, scope: Element, id: String?, base: URL?) throws {
        guard let id, let base, PageAdapter.forURL(base).name == "酷安",
              PageAdapter.forURL(base).contentID(base) == id else { return }

        // Exported pages may keep the list beside the article. Only join a sibling
        // which explicitly identifies the same feed. Never scan unrelated siblings.
        if scope !== document, let parent = scope.parent() {
            for element in parent.children().array() where element !== scope &&
                element.field("data-feed-id") == id && Self.listClasses.contains(where: element.hasClass) {
                try scope.appendChild(element)
            }
        }
        for nested in try scope.select("[data-feed-id]").array().reversed() where nested !== scope {
            if let other = nested.field("data-feed-id"), other != id { try nested.remove() }
        }

        let status = try scope.select(".feed-status .feed-reply a").first()?.text()
        let listed = try scope.select(".feed-status[data-comment-count], .feed-hot-reply[data-comment-count], .reply-list[data-comment-count]").first()
        total = Self.count(status) ?? Self.count(scope.field("data-comment-count")) ?? Self.count(listed?.field("data-comment-count"))
        let prompts = try scope.select(".feed-hot-reply .hot-reply-footer .app-open")
        appPrompt = try prompts.contains { try $0.text().contains("评论") }
        hotOnly = try !scope.select(".feed-hot-reply .hot-reply-item, .feed-hot-reply [data-reply-id], .feed-hot-reply [data-comment-id]").isEmpty() &&
            scope.select(".reply-list, .feed-replies, .comment-list").isEmpty()

        for list in try scope.select(".feed-replies") { try list.addClass("reply-list") }
        // Only recognize additional markup within an explicit comment list.
        // Profiles, article permalinks and nearby rows cannot supply a parent ID.
        let boxes = try scope.select(".feed-hot-reply, .reply-list, .comment-list")
        let rows = try boxes.select("""
            .hot-reply-item, .reply-item, .sub-reply-item, [data-reply-id], [data-comment-id], \
            [id^=reply-], [id^=reply_], [id^=feed-reply-], [itemprop=comment]
            """).array()
        var known = Set<ObjectIdentifier>()
        for node in rows.prefix(1000) where known.insert(ObjectIdentifier(node)).inserted {
            guard !node.hasClass("reply-target"), !node.hasClass("reply-to-user"), !node.hasClass("reply-quote") else { continue }
            if node.field("itemprop") == "comment" {
                // Only direct properties of this comment can identify it.
                // A nested author's URL, quote or child is a different entity.
                let links = node.children().array().compactMap { child -> String? in
                    guard child.field("itemprop") == "url" else { return nil }
                    return child.field("href") ?? child.field("content")
                }
                let urls = [node.field("itemid")].compactMap { $0 } + links
                let ids = urls.compactMap { Self.replyID($0,on:base) }
                if !urls.isEmpty {
                    guard let key = ids.first, ids.count == urls.count, Set(ids).count == 1,
                          node.field("data-comment-id").map({ Self.numericID($0) == key }) ?? true,
                          node.field("data-reply-id").map({ Self.numericID($0) == key }) ?? true else {
                        try node.remove()
                        continue
                    }
                    try node.attr("data-comment-id", key)
                } else if let key = node.field("data-reply-id").flatMap(Self.numericID)
                    ?? node.field("id").flatMap(Self.anchorID), node.field("data-comment-id") == nil {
                    try node.attr("data-comment-id",key)
                }
            } else if let key = node.field("data-reply-id").flatMap(Self.numericID) ??
                          node.field("id").flatMap(Self.anchorID), node.field("data-comment-id") == nil {
                try node.attr("data-comment-id",key)
            }
            if let parent = node.field("data-root-reply-id").flatMap(Self.numericID),
               node.field("data-parent-id") == nil {
                try node.attr("data-parent-id",parent)
            }
        }
        let roots = Set(rows.map(ObjectIdentifier.init))
        for target in try boxes.select("a.reply-target[href], .reply-target a[href], a.reply-to-user[href], [itemprop=parentItem][href], meta[itemprop=parentItem][content]") {
            if target.field("itemprop") == "parentItem" { try target.addClass("reply-target") }
            guard let href = target.field("href") ?? target.field("content"), let parent = Self.replyID(href,on:base) else { continue }
            var current = target.parent()
            while let row = current, row !== scope {
                if roots.contains(ObjectIdentifier(row)) {
                    if row.field("data-target-reply-id") == nil && row.field("data-reply-to") == nil {
                        try row.attr("data-target-reply-id",parent)
                    }
                    break
                }
                current = row.parent()
            }
        }
    }

    private static let listClasses = ["feed-hot-reply","reply-list","feed-replies","comment-list","reply-pagination"]

    private static func count(_ raw:String?) -> Int? {
        guard let text = raw?.blankNil,
              let match = text.wholeMatch(of:#/(?:评论\s*|共\s*)?([0-9]+|[0-9]{1,3}(?:,[0-9]{3})+)(?:\s*条评论)?/#)
        else { return nil }
        return Int(match.1.replacingOccurrences(of:",",with:""))
    }

    private static func numericID(_ value:String) -> String? {
        guard let match = value.wholeMatch(of:#/(?:(?:feed-)?reply[-_])?([1-9][0-9]{0,19})/#) else { return nil }
        return String(match.1)
    }

    // Bare numeric element IDs can represent positions in a virtualized list.
    private static func anchorID(_ value:String) -> String? {
        guard value.hasPrefix("reply-") || value.hasPrefix("reply_") || value.hasPrefix("feed-reply-") else { return nil }
        return numericID(value)
    }

    static func replyID(_ raw:String,on base:URL) -> String? {
        guard let link = URL(string:raw,relativeTo:base)?.absoluteURL, link.web, link.port == nil,
              link.scheme == base.scheme, link.host == base.host, link.path == base.path,
              let parts = URLComponents(url:link,resolvingAgainstBaseURL:false) else { return nil }
        let parameters = (parts.queryItems ?? []).filter { $0.name == "replyId" }
        if let fragment = link.fragment {
            return parameters.isEmpty ? anchorID(fragment) : nil
        }
        guard parameters.count == 1, let value = parameters.first?.value else { return nil }
        return numericID(value)
    }

    func annotate(_ clip:inout Clip) {
        guard clip.coverage.mode != .none else { return }
        if appPrompt && clip.comments.isEmpty {
            clip.coverage.stop = "酷安提示在 App 查看评论，当前网页没有可核验的原评论"
        } else if hotOnly && !clip.comments.isEmpty {
            clip.coverage.sort = "热评区页面顺序"
            if clip.coverage.stop == "仅本页，无分页" {
                clip.coverage.stop = appPrompt ? "只取得页面热评，其他评论需在酷安 App 查看" : "仅取得本页热评"
            }
        }
    }
}
