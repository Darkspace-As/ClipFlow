import Foundation
import SwiftSoup

extension PageAdapter {
    /// Strip comment blocks before rendering the article even when collection is off.
    /// Visit children first so that the parent's text never absorbs the reply.
    func extractComments(_ scope: Element, source: String?, enabled: Bool) throws -> [Comment] {
        let nodes = try scope.select(comment + ", [data-comment-id]").array()
        let roots = Set(nodes.map(ObjectIdentifier.init))
        var results: [Comment] = []
        func clean(_ value: String?) -> String? {
            guard let value, value != "0" else { return nil }
            if name == "小红书" || name == "酷安" {
                for prefix in ["comment-", "reply-", "reply_", "feed-reply-"] where value.hasPrefix(prefix) {
                    let id = String(value.dropFirst(prefix.count))
                    return id == "0" ? nil : id.blankNil
                }
            }
            return value
        }
        func identifier(_ node: Element) -> String? {
            let direct = node.field("data-comment-id") ?? node.field("data-reply-id") ?? node.field("data-id")
            if let direct { return clean(direct) }
            if let anchor = node.field("id"), name != "酷安" || anchor.contains("reply") { return clean(anchor) }
            guard name == "酷安", let raw = source, let base = URL(string:raw),
                  let link = try? node.select("a.reply-time[href], a.reply-link[href], a[rel=bookmark]").first()?.attr("href"),
                  let url = URL(string:link,relativeTo:base)?.absoluteURL, url.web,
                  url.host == base.host, contentID(url) == contentID(base), contentID(base) != nil else { return nil }
            if let fragment = url.fragment, fragment.wholeMatch(of:#/reply[-_][0-9]+/#) != nil { return clean(fragment) }
            let reply = URLComponents(url:url,resolvingAgainstBaseURL:false)?.queryItems?.first { $0.name == "replyId" }?.value
            return reply.flatMap { Int($0) == nil ? nil : clean($0) }
        }
        for (index,node) in nodes.enumerated().reversed() {
            defer { try? node.remove() }
            guard enabled, index < 1000, let id = identifier(node) else { continue }
            func text(_ css: String) -> String? { try? node.select(css).first()?.text().blankNil }
            try node.select(".reply-quote, .quoted-reply, .reply-to-user, .reply-target").remove()
            guard let body = text("[data-comment-body], [data-e2e=comment-level-1], [data-e2e=comment-level-2], .comment-text, .reply-content")
                ?? text(".comment-item__content, .children-item__comment-content, .inner-section-2, .content, .comment-content, .reply-message, .reply-text, .hot-reply-message, [itemprop=text]") else { continue }
            var parent = clean(node.field("data-target-comment-id")) ?? clean(node.field("data-reply-to"))
                ?? clean(node.field("data-parent-reply-id")) ?? clean(node.field("data-parent-id"))
            if parent == nil {
                var ancestor = node.parent()
                while let current = ancestor, current !== scope {
                    if roots.contains(ObjectIdentifier(current)) { parent = identifier(current); break }
                    if let thread = clean(current.field("data-root-comment-id") ?? current.field("data-parent-id")) {
                        parent = thread
                        break
                    }
                    // In the desktop note layout a reply group is a sibling of
                    // the top-level comment, not a descendant of that comment.
                    if name == "小红书", current.hasClass("parent-comment") {
                        let mains = current.children().filter { $0.hasClass("comment-item") }
                        if mains.count == 1, let main = mains.first, main !== node { parent = identifier(main) }
                        break
                    }
                    ancestor = current.parent()
                }
            }
            var author = text(".info-box__username, .children-item__comment-creator, .sub-user, .name, .username, .user-name, .reply-author, [itemprop=author], [data-e2e=comment-user-name]") ?? text(".author")
            var clock = try node.select("time[datetime]").first()?.field("datetime") ?? text(".info-box__create-time, .children-item__create-time, .date, .reply-time, .comment-time, .send-time, .line-2 .text-info")
            if name == "酷安" {
                let header = try node.select(".username-item > p").array()
                if let first = header.first { author = try first.text().blankNil ?? author }
                if header.count > 1 { clock = header[1].ownText().blankNil ?? clock }
            }
            var item = Comment(id:id,parent:parent == id ? nil : parent,author:author,content:body,time:clock,source:source)
            item.likes = (node.field("data-likes") ?? text(".like .count, .like-number, .reply-like a")).flatMap(Int.init)
            item.replies = (node.field("data-replies") ?? text(".reply-count")).flatMap(Int.init)
            results.append(item)
        }
        return results.reversed()
    }
}

extension Comments {
    /// Retain the old text and position when a page repeats an ID. Refresh counters
    /// and fill missing parent links without introducing cycles into the archive.
    static func merging(_ old: [Comment], with fresh: [Comment]) -> (items:[Comment],detached:Bool) {
        var rows: [Comment] = [], indices: [String:Int] = [:]
        for item in old + fresh where !item.id.isEmpty {
            if let i = indices[item.id] {
                if rows[i].parent == nil { rows[i].parent = item.parent }
                rows[i].likes = item.likes ?? rows[i].likes
                rows[i].replies = item.replies ?? rows[i].replies
                if rows[i].author == nil { rows[i].author = item.author }
                if rows[i].time == nil { rows[i].time = item.time }
            } else if rows.count < 10000 {
                indices[item.id] = rows.count
                rows.append(item)
            }
        }
        var detached = false
        for i in rows.indices.reversed() {
            var visited: Set<String> = [rows[i].id]
            var next = rows[i].parent
            while let key = next {
                guard visited.count < 128, visited.insert(key).inserted else {
                    rows[i].parent = nil
                    detached = true
                    break
                }
                next = indices[key].flatMap { rows[$0].parent }
            }
        }
        return (rows,detached)
    }
}
