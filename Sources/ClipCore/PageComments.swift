import Foundation
import SwiftSoup

extension PageAdapter {
    /// Strip comment blocks before rendering the article even when collection is off.
    /// Visit children first so that the parent's text never absorbs the reply.
    func extractComments(_ scope: Element, source: String?, enabled: Bool) throws -> [Comment] {
        func isReference(_ node:Element) -> Bool {
            node.hasClass("reply-target") || node.hasClass("reply-to-user") ||
                node.hasClass("reply-quote") || node.hasClass("quoted-reply")
        }
        let nodes = try scope.select(comment + ", [data-comment-id]").array().filter { row in
            var current:Element? = row
            while let node = current {
                if isReference(node) { return false }
                if node === scope { break }
                current = node.parent()
            }
            return true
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
            guard supportsCommentPages, let raw = source, let base = URL(string:raw), let post = contentID(base),
                  let anchors = try? node.select("a.reply-time[href], a.reply-link[href], a.comment-time[href], a[rel=bookmark]")
            else { return nil }
            // A child's permalink can already be visible when its unnumbered
            // parent is inspected. Quoted material never identifies that parent.
            var ids = Set<String>()
            for anchor in anchors {
                var owner = anchor.parent()
                while let container = owner, container !== node {
                    if roots.contains(ObjectIdentifier(container)) || isReference(container) { break }
                    owner = container.parent()
                }
                guard owner === node, !isReference(anchor), let link = anchor.field("href") else { continue }
                if name == "酷安" {
                    guard let key = CoolapkPage.replyID(link,on:base) else { return nil }
                    ids.insert(key)
                    continue
                }
                guard let url = URL(string:link,relativeTo:base)?.absoluteURL, url.web,
                      url.scheme == base.scheme, url.port == nil, url.host == base.host, contentID(url) == post,
                      let parts = URLComponents(url:url,resolvingAgainstBaseURL:false) else { return nil }
                let query = (parts.queryItems ?? []).filter { ["comment_id","commentId"].contains($0.name) }
                if let fragment = parts.fragment {
                    guard query.isEmpty, fragment.wholeMatch(of:#/comment-[0-9a-fA-F]{24}/#) != nil,
                          let key = clean(fragment) else { return nil }
                    ids.insert(key)
                } else {
                    guard query.count == 1, let key = query.first?.value,
                          key.wholeMatch(of:#/[a-fA-F0-9]{24}/#) != nil else { return nil }
                    ids.insert(key)
                }
            }
            return ids.count == 1 ? ids.first : nil
        }
        func exactCount(_ input:String?) -> Int? {
            guard let raw = input?.blankNil,
                  let match = raw.wholeMatch(of:#/(?:共\s*)?([0-9]+|[0-9]{1,3}(?:,[0-9]{3})+)(?:\s*条回复)?/#)
            else { return nil }
            return Int(match.1.replacingOccurrences(of:",",with:""))
        }
        for (index,node) in nodes.enumerated().reversed() {
            defer { try? node.remove() }
            guard enabled, index < 1000, let id = identifier(node) else { continue }
            func text(_ css: String) -> String? { try? node.select(css).first()?.text().blankNil }
            let stated = clean(node.field("data-target-comment-id")) ?? clean(node.field("data-reply-to"))
                ?? clean(node.field("data-target-reply-id")) ?? clean(node.field("data-parent-reply-id"))
            let target = try node.select(".reply-to-user, .reply-target, .reply-quote, .quoted-reply").first()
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
            item.likes = exactCount(node.field("data-likes") ?? text(".like .count, .like-number, .reply-like a"))
            item.replies = exactCount(node.field("data-replies") ?? text(".reply-count"))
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
                if rows[i].content.isEmpty { rows[i].content = item.content }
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
