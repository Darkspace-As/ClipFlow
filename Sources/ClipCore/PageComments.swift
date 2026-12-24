import Foundation
import SwiftSoup

extension PageAdapter {
    /// Strip comment blocks before rendering the article even when collection is off.
    /// Visit children first so that the parent's text never absorbs the reply.
    func extractComments(_ scope: Element, source: String?, enabled: Bool) throws -> [Comment] {
        let nodes = try scope.select(comment + ", [data-comment-id]").array().filter {
            !$0.hasClass("reply-target") && !$0.hasClass("reply-to-user") && !$0.hasClass("reply-quote")
        }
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
            if let anchor = node.field("id") {
                if name == "酷安" {
                    if anchor.wholeMatch(of:#/(?:feed-)?reply[-_][0-9]+/#) != nil { return clean(anchor) }
                } else if name != "小红书" || anchor.hasPrefix("comment-") || anchor.wholeMatch(of:#/[a-fA-F0-9]{24}/#) != nil {
                    return clean(anchor)
                }
            }
            guard supportsCommentPages, let raw = source, let base = URL(string:raw),
                  let link = try? node.select("a.reply-time[href], a.reply-link[href], a.comment-time[href], a[rel=bookmark]").first()?.attr("href"),
                  let url = URL(string:link,relativeTo:base)?.absoluteURL, url.web,
                  url.host == base.host, contentID(url) == contentID(base), contentID(base) != nil else { return nil }
            if name == "小红书" {
                if let fragment = url.fragment, fragment.wholeMatch(of:#/comment-[0-9a-fA-F]{24}/#) != nil { return clean(fragment) }
                let query = URLComponents(url:url,resolvingAgainstBaseURL:false)?.queryItems
                let id = query?.first(where:{ ["comment_id","commentId"].contains($0.name) })?.value
                return id.flatMap { $0.wholeMatch(of:#/[a-fA-F0-9]{24}/#) == nil ? nil : $0 }
            }
            if let fragment = url.fragment, fragment.wholeMatch(of:#/reply[-_][0-9]+/#) != nil { return clean(fragment) }
            let reply = URLComponents(url:url,resolvingAgainstBaseURL:false)?.queryItems?.first { $0.name == "replyId" }?.value
            return reply.flatMap { Int($0) == nil ? nil : clean($0) }
        }
        for (index,node) in nodes.enumerated().reversed() {
            defer { try? node.remove() }
            guard enabled, index < 1000, let id = identifier(node) else { continue }
            func text(_ css: String) -> String? { try? node.select(css).first()?.text().blankNil }
            let stated = clean(node.field("data-target-comment-id")) ?? clean(node.field("data-reply-to"))
                ?? clean(node.field("data-target-reply-id")) ?? clean(node.field("data-parent-reply-id"))
            let target = try node.select(".reply-to-user, .reply-target, .reply-quote").first()
            let referenced = target?.field("data-target-comment-id") ?? target?.field("data-target-reply-id")
                ?? target?.field("data-comment-id") ?? target?.field("data-reply-id")
            let explicit = stated ?? clean(referenced)
            try node.select(".reply-quote, .quoted-reply, .reply-to-user, .reply-target").remove()
            var pictures: [String] = []
            if supportsCommentPages || name == "小黑盒" {
                let media = try node.select(".reply-images img, .reply-pics img, .comment-image img, img.comment-image, .comment-item__image-wrapper img, .message-image-item img.message-image")
                let base = source.flatMap { URL(string:$0) }
                pictures = media.compactMap { replyImage($0.pictureSource,base:base) }
            }
            let body = text("[data-comment-body], [data-e2e=comment-level-1], [data-e2e=comment-level-2], .comment-text, .reply-content")
                ?? text(".comment-item__content, .children-item__comment-content, .inner-section-2, .content, .comment-content, .reply-message, .reply-text, .hot-reply-message, [itemprop=text]") ?? ""
            guard !body.isEmpty || !pictures.isEmpty else { continue }
            var parent = (explicit == id ? nil : explicit) ?? clean(node.field("data-parent-id"))
                ?? clean(node.field("data-root-comment-id"))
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
                if clock == nil, let published = try node.select("[itemprop=datePublished]").first() {
                    clock = try published.field("content") ?? published.text().blankNil
                }
                let header = try node.select(".username-item > p").array()
                if let first = header.first { author = try first.text().blankNil ?? author }
                if header.count > 1 { clock = header[1].ownText().blankNil ?? clock }
            }
            var item = Comment(id:id,parent:parent == id ? nil : parent,author:author,content:body,time:clock,source:source)
            if let explicit, explicit != id { item.directTarget = true }
            if !pictures.isEmpty { item.pendingPictures = pictures }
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
                if let parent = item.parent, rows[i].parent == nil || (item.directTarget == true && rows[i].directTarget != true) {
                    rows[i].parent = parent
                    rows[i].directTarget = item.directTarget
                }
                if rows[i].assets.isEmpty, rows[i].pendingPictures == nil {
                    rows[i].pendingPictures = item.pendingPictures
                }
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
                    rows[i].directTarget = nil
                    detached = true
                    break
                }
                next = indices[key].flatMap { rows[$0].parent }
            }
        }
        return (rows,detached)
    }
}
