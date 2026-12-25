import Foundation
import SwiftSoup

/// Conservative fallback for visible sections after element-specific parsing.
/// Only labeled fields or bounded portions of the original work are usable.
/// No requests, form fields, scripts, links, code evaluation or inferred totals.
extension PageAdapter {
    func visibleSection(_ doc: Document, url: URL?, clip: inout Clip) throws {
        guard let site = definition?.id,
              ["etsy","ebay","medium","reddit","behance","dribbble","producthunt","trakt","xueqiu"].contains(site),
              let url, let id = contentID(url), let body = doc.body(), clip.markdown.isEmpty else { return }
        for link in try doc.select("link[rel=canonical], meta[property='og:url']") {
            guard let raw = link.field("href") ?? link.field("content"),
                  let page = URL(string:raw,relativeTo:url)?.absoluteURL,
                  contentID(page) == id else { return }
        }
        guard let lines = Self.visibleLines(body), lines.count >= 4 else { return }
        let blocked = ["sign in to continue","verify you are human","member-only story","this item is unavailable",
                       "this listing is no longer available","sorry, this item is unavailable",
                       "this post has been removed","this post was deleted","this listing has ended"]
        if lines.contains(where:{ line in blocked.contains(where:line.lowercased().hasPrefix) }) { return }
        func index(_ value: String) -> Int? {
            guard let start = lines.firstIndex(of:value), start == lines.lastIndex(of:value) else { return nil }
            return start
        }
        var title: String?, author: String?, date: String?, parts = [String]()
        switch site {
        case "xueqiu":
            // The column print view has a byline and engagement strip, then
            // article text and discussions. Never consume replies or totals.
            guard id.wholeMatch(of:#/[0-9]+\/[0-9]+/#) != nil, url.path == "/" + id,
                  let byline = lines.prefix(6).firstIndex(where:{ $0.hasPrefix("作者：") }),
                  byline > 0, lines.filter({ $0.hasPrefix("作者：") }).count == 1,
                  let writer = String(lines[byline].dropFirst(3)).blankNil, writer.count <= 80,
                  !writer.contains("://"), let end = index("全部讨论"), end > byline + 2,
                  let stamp = lines[byline+1].wholeMatch(of:#/发布于[:：]\s*([0-9]{4}-[0-9]{2}-[0-9]{2} [0-9]{2}:[0-9]{2})\s+雪球\s+转发[:：][0-9]+\s+回复[:：][0-9]+\s+喜欢[:：][0-9]+/#) else { return }
            let content = lines[(byline+2)..<end]
            let gates = ["登录后查看","登录后阅读","付费阅读","打开App查看","全文仅","展开全文","订阅后"]
            guard !content.contains(where:{ line in gates.contains(where:line.contains) || line.hasPrefix("发布于") }),
                  !lines[byline-1].contains("://") else { return }
            title = lines[byline-1]
            author = writer
            date = String(stamp.1)
            parts = content.filter { $0 != "Image" && !$0.hasPrefix("Image:") }
        case "etsy":
            guard let i = index("Item details"), let end = index("Shipping and return policies"),
                  end > i + 3, end - i <= 40, lines[i+1] == "Highlights" else { return }
            let fields = lines[(i+2)..<end].prefix { $0 != "Learn more about this item" }
            guard let maker = fields.first, maker.hasPrefix("Made by "),
                  let seller = String(maker.dropFirst(8)).blankNil, seller.count <= 80 else { return }
            author = seller
            parts = fields.dropFirst().prefix(12).filter {
                !$0.lowercased().hasPrefix("follow ") && !$0.contains("[Input")
            }
        case "ebay":
            guard let i = index("Item specifics"), let end = index("Item description from the seller"),
                  end > i + 2, end - i < 100, lines[..<i].contains(where:{
                      $0.replacingOccurrences(of:" ",with:"") == "eBayitemnumber:" + id
                  }) else { return }
            let names: Set<String> = ["Brand","Model","Type","MPN","Material","Color","Compatible Brand","Vintage"]
            for j in (i+1)..<(end-1) where names.contains(lines[j]) {
                let value = lines[j+1]
                if !names.contains(value), value.count <= 150 { parts.append(lines[j] + " · " + value) }
            }
            guard parts.count >= 2 else { return }
        case "reddit":
            guard url.pathComponents.count <= 6, url.pathComponents.dropFirst().first == "r",
                  let i = lines.firstIndex(of:"r/" + url.pathComponents[2]),
                  let end = index("Share"), end > i + 4, end - i <= 150,
                  lines[i+2].wholeMatch(of:#/u\/[a-zA-Z0-9_-]{1,30}/#) != nil,
                  lines[(i+3)..<end].allSatisfy({ !$0.hasPrefix("u/") && $0 != "Promoted" }),
                  lines.dropFirst(end+1).first?.hasPrefix("Sort by") == true else { return }
            author = lines[i+2]
            title = lines[i+3]
            parts = Array(lines[(i+4)..<end])
            guard parts.contains(where:{ $0.count >= 40 }) else { return }
        case "medium":
            guard let i = lines.firstIndex(where:{ $0.wholeMatch(of:#/[0-9]{1,3} min read/#) != nil }),
                  i >= 2, i + 6 < lines.count, lines[i+1] == "·",
                  lines[i+2].wholeMatch(of:#/[A-Z][a-z]{2} [0-9]{1,2}, [0-9]{4}/#) != nil,
                  lines[i+4] == "Listen", lines[i+5] == "Share",
                  lines.dropFirst(i+6).contains("Written by " + lines[i-1]) else { return }
            title = lines[i-2]
            author = lines[i-1]
            date = lines[i+2]
            parts = Array(lines.dropFirst(i+6).prefix(3).prefix {
                $0.count >= 45 && !$0.hasPrefix("Press enter") && !$0.hasPrefix("Image:")
            })
        case "behance":
            // A published project may present the title, author and follow
            // control twice. Require a matching title after the signup panel.
            if let panel = lines.firstIndex(of:"Join Behance"), panel > 3,
               let follow = lines[..<panel].lastIndex(of:"Follow Following Unfollow"),
               follow >= 2, follow + 1 < panel, panel - follow <= 15,
               lines[follow-1].hasSuffix("•"), lines[follow+1].count >= 70,
               lines.dropFirst(panel+1).prefix(16).contains(lines[follow-2]),
               !lines[follow+1].contains("://"), !lines[follow+1].contains("@") {
                title = lines[follow-2]
                author = String(lines[follow-1].dropLast()).blankNil
                if let owner = index("Owner"), owner > panel, owner+1 < lines.count,
                   lines[owner+1] == author, lines[owner-1].hasPrefix("Published: ") {
                    let published = String(lines[owner-1].dropFirst(11))
                    if published.wholeMatch(of:#/[A-Za-z]+ [0-9]{1,2}(?:st|nd|rd|th)? [0-9]{4}/#) != nil {
                        date = published
                    }
                }
                parts = [lines[follow+1]]
                break
            }
            guard let i = lines.firstIndex(where:{ $0.hasPrefix("Project:") }),
                  i+2 < lines.count, lines[i+1].hasPrefix("Client:"), lines[i+2].hasPrefix("Role:"),
                  lines.filter({ $0.hasPrefix("Project:") }).count == 1 else { return }
            title = String(lines[i].dropFirst(8)).blankNil
            parts = [lines[i+1],lines[i+2]]
        case "dribbble":
            guard let i = index("Download color palette"), i > 0, i+2 < lines.count,
                  lines[i-1].wholeMatch(of:#/#[A-Fa-f0-9]{6}/#) != nil,
                  lines.dropFirst(i+3).prefix(40).contains(where:{ $0.hasPrefix("More by ") }) else { return }
            parts = [lines[i+1],lines[i+2]]
        case "producthunt":
            guard let i = index("Visit website"), let end = index("Overview"),
                  end > i+1, end-i <= 20, lines[end-1].count >= 60,
                  lines.dropFirst(end+1).first?.hasPrefix("Reviews") == true else { return }
            parts = [lines[end-1]]
        case "trakt":
            guard id.hasPrefix("forum/"), lines.first == "Trakt Forums",
                  let i = lines.prefix(10).firstIndex(where:{
                      $0.firstMatch(of:#/ [0-9]{1,2}:[0-9]{2}[ap]m 1$/#) != nil
                  }), i > 1, i+1 < lines.count,
                  lines.dropFirst(i+2).contains(where:{ $0.firstMatch(of:#/ [0-9]{1,2}:[0-9]{2}[ap]m 2$/#) != nil })
                  else { return }
            title = lines[1]
            parts = [lines[i+1]]
        default: return
        }
        let summary = parts.joined(separator:"\n\n")
        guard (20...12000).contains(summary.count), (title?.count ?? 0) <= 300,
              (author?.count ?? 0) <= 100, !summary.contains("[Input") else { return }
        if let title { clip.title = title }
        clip.author = clip.author ?? author
        clip.publishedText = clip.publishedText ?? date
        if site == "xueqiu", clip.published == nil { clip.published = Self.localTime(clip.publishedText) }
        clip.markdown = summary.replacingOccurrences(of:"&",with:"&amp;")
            .replacingOccurrences(of:"<",with:"&lt;").replacingOccurrences(of:"![",with:"!&#91;")
        clip.bodyResult = .partial
        clip.warnings.append("按可见分区取得部分资料，请对照原页确认。")
    }

    private static func visibleLines(_ body: Element) -> [String]? {
        let blocks: Set<String> = ["p","br","div","h1","h2","h3","h4","section","article","li","button","dt","dd","tr","td"]
        let skip: Set<String> = ["script","style","input","textarea","select","form","template","nav","aside","footer","iframe"]
        var buffer = "", remaining = 300_000
        func visit(_ node: Node, depth: Int) {
            guard remaining > 0, depth < 96 else { remaining = 0; return }
            remaining -= 1
            if let value = (node as? TextNode)?.getWholeText() {
                remaining -= value.utf8.count
                if remaining > 0 { buffer += value }
                return
            }
            guard let element = node as? Element, !skip.contains(element.tagName()),
                  !element.hasAttr("contenteditable") else { return }
            let boundary = blocks.contains(element.tagName())
            if boundary { buffer += "\n" }
            for child in element.getChildNodes() where remaining > 0 { visit(child,depth:depth+1) }
            if boundary { buffer += "\n" }
        }
        visit(body,depth:0)
        guard remaining > 0 else { return nil }
        return buffer.split(whereSeparator:\.isNewline).compactMap { String($0).blankNil }
    }
}
