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
            if name == "小红书", value.hasPrefix("comment-") { return String(value.dropFirst(8)).blankNil }
            return value
        }
        func identifier(_ node: Element) -> String? {
            clean(node.field("data-comment-id") ?? node.field("data-id") ?? node.field("id"))
        }
        for (index,node) in nodes.enumerated().reversed() {
            defer { try? node.remove() }
            guard enabled, index < 1000, let id = identifier(node) else { continue }
            func text(_ css: String) -> String? { try? node.select(css).first()?.text().blankNil }
            guard let body = text("[data-comment-body], [data-e2e=comment-level-1], [data-e2e=comment-level-2], .comment-text, .reply-content")
                ?? text(".content, .comment-content, .reply-message, [itemprop=text]") else { continue }
            var parent = clean(node.field("data-parent-id"))
            if parent == nil {
                var ancestor = node.parent()
                while let current = ancestor, current !== scope {
                    if roots.contains(ObjectIdentifier(current)) { parent = identifier(current); break }
                    ancestor = current.parent()
                }
            }
            let author = text(".name, .username, .user-name, .reply-author, [itemprop=author], [data-e2e=comment-user-name]") ?? text(".author")
            let clock = try node.select("time[datetime]").first()?.field("datetime") ?? text(".date, .reply-time, .comment-time")
            var item = Comment(id:id,parent:parent == id ? nil : parent,author:author,content:body,time:clock,source:source)
            item.likes = (node.field("data-likes") ?? text(".like .count")).flatMap(Int.init)
            item.replies = node.field("data-replies").flatMap(Int.init)
            results.append(item)
        }
        return results.reversed()
    }
}
