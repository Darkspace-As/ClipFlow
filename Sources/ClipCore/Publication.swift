import Foundation
import SwiftSoup

/// Editorial formats have their own identity and extraction boundary. A story
/// cannot stand in for a shot, a podcast for a Pen, or a column for an answer.
enum Publication {
    case daily(String), story(String), episode(String), guide(String), update(String)

    init?(_ url:URL) {
        guard url.web, url.port == nil else { return nil }
        switch url.host {
        case "zhidao.baidu.com" where url.path == "/daily/view":
            let items = URLComponents(url:url,resolvingAgainstBaseURL:false)?.queryItems ?? []
            let ids = items.filter { $0.name == "id" }
            guard ids.count == 1, let key = ids.first?.value,
                  key.wholeMatch(of:#/[1-9][0-9]{0,17}/#) != nil,
                  !items.contains(where:{ ["preview","isPreview"].contains($0.name) }) else { return nil }
            self = .daily(key)
        case "dribbble.com":
            guard let match = url.path.wholeMatch(of:#//stories/([0-9]{4}/[0-9]{2}/[0-9]{2}/[a-zA-Z0-9_-]{1,200})/?/#) else { return nil }
            self = .story(String(match.1))
        case "roadmap.trakt.tv":
            guard url.scheme == "https", url.query == nil,
                  let match = url.path.wholeMatch(of:#//changelog/([a-z0-9][a-z0-9-]{0,199})/?/#) else { return nil }
            self = .update(String(match.1))
        case "blog.yelp.com":
            guard let match = url.path.wholeMatch(of:#//(community|news|life-at-yelp)/([a-z0-9-]{1,200})/?/#) else { return nil }
            self = .guide("\(match.1)/\(match.2)")
        case "blog.codepen.io":
            guard let match = url.path.wholeMatch(of:#//([0-9]{4}/[0-9]{2}/[0-9]{2}/[0-9]{1,5}-[a-zA-Z0-9_-]{1,200})/?/#) else { return nil }
            self = .episode(String(match.1))
        default: return nil
        }
    }

    var id:String {
        switch self {
        case .update(let slug): return "changelog/" + slug
        case .daily(let key): return "daily/" + key
        case .story(let path): return "story/" + path
        case .episode(let path): return "episode/" + path
        case .guide(let path): return "blog/" + path
        }
    }

    var kind:String {
        if case .episode = self { return "播客" }
        return "文章"
    }

    // Only parse the public detail initializer as data. An impression log or
    // recommendation elsewhere in the document cannot establish the identity.
    static func dailyIdentity(_ doc:Document) throws -> URL? {
        guard let node = try doc.one("body.daily-view #j-daily-union-dom h1#daily-title"),
              let title = try node.text().blankNil, try doc.one("#j-daily-union-dom #daily-cont") != nil else { return nil }
        let scripts = try doc.select("script:not([src])").array().map { $0.data() }.filter {
            $0.contains("daily:widget/detail/detail")
        }
        guard scripts.count == 1, let source = scripts.first, source.utf8.count <= 512 << 10 else { return nil }
        let rows = source.matches(of:#/obj\.init\(\s*\{\s*id:\s*([1-9][0-9]{0,17}),\s*title:\s*'([^'\r\n]{1,300})',\s*aid:\s*[0-9]+,\s*focusNum:\s*[0-9]+,\s*isPreview:\s*'0'\s*\}\s*\)/#)
        guard rows.count == 1, let match = rows.first, match.2 == title else { return nil }
        return URL(string:"https://zhidao.baidu.com/daily/view?id=" + String(match.1))
    }

    struct Content {
        let blocks:[Element]
        let title:String
        var author:String?
        var stamp:String?
        var cover:String?
        var partial = false
    }

    func read(_ doc:Document) throws -> Content? {
        if case .daily = self {
            guard let address = try Self.dailyIdentity(doc), Self(address)?.id == id else { return nil }
        } else {
            guard let canonical = try doc.one("head link[rel=canonical]")?.field("href"),
                  let address = URL(string:canonical), Self(address)?.id == id else { return nil }
        }
        try doc.select("script,style,noscript,iframe,form,object,embed,audio,video,svg,template,[hidden],[aria-hidden=true],aside,nav,footer").remove()
        switch self {
        case .daily:
            guard let root = try doc.one("body.daily-view #j-daily-union-dom"),
                  let title = try root.one("#daily-title")?.text().blankNil,
                  let content = try root.one("#daily-cont") else { return nil }
            try content.select(".detail_statement,.article-source,.recommendations,.advertisement").remove()
            let author = try root.one(".info a[href^=/daily/author] .name")?.text().blankNil
            let day = try root.one(".info > span:first-child")?.text()
            let date = day.flatMap { PageAdapter.localTime($0 + " 00:00:00") == nil ? nil : $0 }
            return Content(blocks:[content],title:title,author:author,stamp:date,cover:try root.one("#daily-img")?.pictureSource)
        case .update:
            // A listing includes multiple excerpts. Only accept the full detail
            // article, with matching internal identifiers and a public permalink.
            guard let entry = try doc.one("main article.pt-entry-page[data-pt-entry-page]"),
                  let key = entry.field("data-pt-entry-page"), key == entry.field("data-pt-id"),
                  let column = try entry.one(".pt-entry-main"),
                  let title = try column.one("h1.pt-entry-title")?.text().blankNil,
                  try doc.one("head meta[property='og:title']")?.field("content") == title,
                  let content = try column.one(".pt-entry-body"),
                  try !content.select("p").isEmpty() else { return nil }
            let author = try doc.one("head meta[name=author]")?.field("content")
            let date = try column.one(".pt-entry-meta time[datetime]")?.field("datetime")
            try content.select("button,.pt-reactions,.pt-comments,.pt-subscribe").remove()
            return Content(blocks:[content],title:title,author:author,stamp:date)
        case .guide:
            guard let header = try doc.one("main header.c-subheader-post"),
                  let title = try header.one("h1.c-subheader-post__title")?.text().blankNil,
                  let content = try doc.one("main article.item-single .item-single__content"),
                  try !content.select("p").isEmpty() else { return nil }
            let author = try header.one(".c-subheader-post__authors a[href^='https://blog.yelp.com/author/']")?.text().blankNil
            let date = try header.one("time[datetime]")?.field("datetime")
            let image = try doc.one("head meta[property='og:image']")?.field("content")
            try content.select(".social-share,.related-posts,.advertisement,img[src*='Blog-author-block-']").remove()
            return Content(blocks:[content],title:title,author:author,stamp:date,cover:image)
        case .story:
            guard let root = try doc.one(".dd-hero-inner header"),
                  let title = try root.one(".dd-hero-title")?.text().blankNil,
                  let content = try doc.one("#main .post-full .post-content") else { return nil }
            try content.select(".find-more-prompt,.stories-related,.advertisement").remove()
            let writer = try root.select(".byline a").first()
            let author = writer?.field("href")?.wholeMatch(of:#//[a-zA-Z0-9_-]+/#) != nil ? try writer?.text().blankNil : nil
            let stamp = try root.one(".byline .date")?.text().blankNil
            return Content(blocks:[content],title:title,author:author,stamp:stamp,
                           cover:try doc.one(".dd-hero-shot img")?.pictureSource)
        case .episode:
            // Keep introductory show notes and the list of public works. The
            // player, ad reads, transcript and guest profile are separate.
            guard let title = try doc.one(".podcast-header h1")?.text().blankNil,
                  let article = try doc.one("article.podcast-text.status-publish"),
                  let first = article.children().first(), first.tagName() == "p",
                  first.hasClass("wp-block-paragraph") else { return nil }
            var blocks = [first]
            if let list = article.children().array().dropFirst().first, list.tagName() == "ul",
               try !list.select("a[href^=https://codepen.io/]").isEmpty() { blocks.append(list) }
            let date = try doc.one("head meta[property='article:published_time']")?.field("content")
            return Content(blocks:blocks,title:title,stamp:date,partial:true)
        }
    }
}

private extension Element {
    func one(_ selector:String) throws -> Element? {
        let found = try select(selector)
        return found.size() == 1 ? found.first() : nil
    }
}
