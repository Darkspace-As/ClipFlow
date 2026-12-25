import Foundation
import SwiftSoup

/// A public mobile work must match its visible caption and author. Keep
/// only the public photoId from share_info, never transient query parameters,
/// opaque state keys, account metadata, player or soundtrack URLs.
struct KuaishouWork {
    let id: String
    let caption: String
    let author: String
    let date: Date?
    let cover: String?

    static let selector = ".work-info-bar .work-info"

    init?(_ doc: Document, sourceID:String? = nil) throws {
        let cards = try doc.select(Self.selector)
        guard cards.size() == 1, let card = cards.first(),
              try doc.select(".error-content, [hidden] .work-info, [aria-hidden=true] .work-info").isEmpty(),
              !card.hasAttr("hidden"), card.field("aria-hidden") != "true",
              try card.select("[hidden],[aria-hidden=true],script,template").isEmpty(),
              try card.select(".desc").size() == 1, try card.select(".author .txt").size() == 1,
              let label = try card.select(".author .txt").first()?.text().blankNil,
              label.count <= 120 else { return nil }
        let visible = try card.select(".desc").text()
        var states = [JSON]()
        for node in try doc.select("script:not([src])") {
            let raw = node.data().trimmingCharacters(in:.whitespacesAndNewlines)
            guard raw.hasPrefix("window.INIT_STATE") else { continue }
            guard raw.utf8.count <= 2 << 20, states.isEmpty,
                  let assignment = raw.prefixMatch(of:#/window\.INIT_STATE\s*=\s*/#) else { return nil }
            var json = raw[assignment.range.upperBound...]
            if json.last == ";" { json = json.dropLast() }
            guard let state = try? JSONSerialization.jsonObject(with:Data(json.utf8)) as? JSON else { return nil }
            states.append(state)
        }
        // Safari drops scripts. A cross-checked visible card still requires
        // the actual URL. It cannot create a standalone file identity.
        guard let root = states.first else {
            guard let sourceID, card.field("data-clipflow-work") == sourceID,
                  sourceID.wholeMatch(of:#/[a-zA-Z0-9_-]{8,48}/#) != nil,
                  let text = visible.blankNil, text.count <= 16_000 else { return nil }
            id = sourceID
            caption = text
            author = label
            date = nil
            cover = nil
            return
        }
        let records = root.values.compactMap { $0 as? JSON }.filter { $0["photo"] != nil }
        guard records.count == 1, let record = records.first, record.int("result") == 1,
              let photo = record["photo"] as? JSON,
              photo.str("photoType") == "VIDEO", photo.int("photoStatus") == 0,
              let text = photo.str("caption").blankNil, text.count <= 16_000,
              visible.filter({ !$0.isWhitespace }) == text.filter({ !$0.isWhitespace }),
              photo.str("userName").blankNil == label,
              let query = photo["share_info"] as? String, query.utf8.count <= 4096,
              let items = URLComponents(string:"?" + query)?.queryItems else { return nil }
        let keys = items.filter { $0.name == "photoId" }
        guard keys.count == 1, let key = keys.first?.value,
              key.wholeMatch(of:#/[a-zA-Z0-9_-]{8,48}/#) != nil else { return nil }
        id = key
        caption = text
        author = label
        if let ms = photo.int("timestamp"), (1_000_000_000_000...4_102_444_800_000).contains(ms) {
            date = Date(timeIntervalSince1970:Double(ms) / 1000)
        } else { date = nil }
        cover = (photo["coverUrls"] as? [JSON] ?? []).compactMap { item -> String? in
            guard let raw = item["url"] as? String, let url = URL(string:raw),
                  PublicWeb.allowed(url), url.port == nil, url.fragment == nil,
                  url.host?.hasSuffix(".yximgs.com") == true, url.pathExtension == "jpg",
                  let params = URLComponents(url:url,resolvingAgainstBaseURL:false)?.queryItems,
                  params.allSatisfy({ ["clientCacheKey","di","bp"].contains($0.name) }),
                  params.filter({ $0.name == "clientCacheKey" }).count == 1,
                  params.first(where:{ $0.name == "clientCacheKey" })?.value?.hasPrefix(key + ".") == true
            else { return nil }
            return raw
        }.first
    }
}

// Decode only the public route card embedded in the HTML. The surrounding
// widget also contains account, map and service data that must not be archived.
struct PublicTrailWidget: Decodable {
    struct Label: Decodable { let name: String }
    struct Link: Decodable { let path: String }
    struct RouteMap: Decodable {
        let trailId: Int
        let contentPrivacy: String
        let hidden: Bool?
        let `private`: Bool?
    }
    struct Trail: Decodable {
        struct Metadata: Decodable { let status: String; let updated: String? }
        let id: Int
        let name, slug, overview: String
        let routeType, area: Label?
        let metadata: Metadata
    }
    let links: [Link]
    let atMap: RouteMap
    let trail: Trail

    static func apply(_ doc:Document, to clip:inout Clip, mode:CommentMode, limit:Int) throws -> Bool {
        let cards = try doc.select("div[data-react-class=MapWidget]")
        guard cards.size() == 1, let raw = cards.first()?.field("data-react-props"),
              raw.utf8.count <= 2 << 20, let key = clip.sourceID,
              let card = try? JSONDecoder().decode(Self.self,from:Data(raw.utf8)),
              card.atMap.contentPrivacy == "urn:alltrails:visibility:public",
              card.atMap.hidden != true, card.atMap.private != true,
              card.trail.id > 0, card.trail.id == card.atMap.trailId,
              card.trail.metadata.status == "A", card.trail.slug == key,
              card.links.count == 1,
              ["/trail/" + key, "/trail/" + key + "?"].contains(card.links[0].path),
              let title = card.trail.name.blankNil, title.count <= 240,
              let overview = card.trail.overview.blankNil, overview.utf8.count <= 100_000 else { return false }

        func plain(_ value:String) -> String {
            value.replacingOccurrences(of:#"\s+"#,with:" ",options:.regularExpression)
                .replacingOccurrences(of:"&",with:"&amp;")
                .replacingOccurrences(of:"<",with:"&lt;")
                .replacingOccurrences(of:"[",with:"&#91;")
        }
        var paragraphs = [plain(overview)]
        if let area = card.trail.area?.name.blankNil { paragraphs.append("区域 · " + plain(area)) }
        if let kind = card.trail.routeType?.name.blankNil { paragraphs.append("路线类型 · " + plain(kind)) }
        clip.title = title
        clip.markdown = paragraphs.joined(separator:"\n\n")
        clip.bodyResult = .partial
        if let stamp = card.trail.metadata.updated, let date = ISO8601DateFormatter().date(from:stamp) {
            clip.modifiedText = stamp
            clip.modified = date
        }
        clip.coverage.mode = mode
        clip.coverage.limit = limit
        if mode != .none { clip.coverage.stop = "嵌入页没有提供路线评论" }
        clip.warnings.append("仅取得公开路线简介和地点资料，未保存轨迹、照片或评论。")
        return true
    }
}

extension PageAdapter {
    static func redditCommunity(_ link:URL) -> String? {
        link.path.wholeMatch(of:#//r/([A-Za-z0-9_]+)/comments/[a-z0-9]+(?:/[a-zA-Z0-9_-]+)?/?/#)
            .map { $0.1.lowercased() }
    }

    /// Older Reddit permalinks render a relative time. Confirm the timestamp
    /// against the visible post, title and permalink. Do not recover hidden authors.
    func redditPostTime(_ doc:Document, id:String?) throws -> Date? {
        guard let id, id.wholeMatch(of:#/[A-Za-z0-9]+/#) != nil else { return nil }
        let key = "t3_" + id
        let entries = try doc.select(".Post#\(key)")
        guard entries.size() == 1, let entry = entries.first(),
              let anchor = try entry.select("a[data-click-id=timestamp]").first(),
              let href = anchor.field("href"), let link = URL(string:href),
              link.host == "www.reddit.com", contentID(link) == id,
              let heading = try entry.select("h1").first()?.text().blankNil else { return nil }
        let scripts = try doc.select("script#data")
        let prefix = "window.___r = "
        guard scripts.size() == 1, let raw = scripts.first()?.data(),
              raw.utf8.count < 2_000_000, raw.hasPrefix(prefix), raw.hasSuffix(";"),
              let root = try? JSONSerialization.jsonObject(with:Data(raw.dropFirst(prefix.count).dropLast().utf8)) as? JSON,
              let posts = root["posts"] as? JSON, let models = posts["models"] as? JSON,
              let post = models[key] as? JSON, post["id"] as? String == key,
              post["permalink"] as? String == href, post["title"] as? String == heading,
              post["isSponsored"] as? Bool == false,
              let ms = post["created"] as? Int64, (1_100_000_000_000...4_102_444_800_000).contains(ms) else { return nil }
        return Date(timeIntervalSince1970:Double(ms)/1000)
    }

    static func penOwner(_ url:URL) -> String? {
        guard PublicWeb.allowed(url), url.host == "codepen.io", url.port == nil,
              let path = url.path.wholeMatch(of:#//(?:editor/)?([A-Za-z0-9_-]{1,64})/(?:pen|full|details)/[A-Za-z0-9-]{1,64}/?/#),
              forURL(url).contentID(url) != nil else { return nil }
        return String(path.1)
    }

    // CodePen detail and full-screen URLs can designate the same work. The
    // advertised JSON alternate is evidence of the permalink only. Never
    // request the alternate, execute the demo, or forward editor parameters.
    static func penPermalink(_ doc:Document, owner:String, id:String) throws -> String? {
        let declarations = try doc.select("head link[rel=alternate][type='application/json+oembed']")
        guard declarations.size() == 1, let raw = declarations.first()?.field("href"),
              let link = URL(string:raw), PublicWeb.allowed(link), link.host == "codepen.io",
              link.port == nil, link.path == "/api/oembed", link.fragment == nil,
              let items = URLComponents(url:link,resolvingAgainstBaseURL:false)?.queryItems,
              items.count == 2, items.contains(URLQueryItem(name:"format",value:"json")),
              let target = items.first(where:{ $0.name == "url" })?.value,
              target == "https://codepen.io/" + owner + "/pen/" + id else { return nil }
        return target
    }

    /// Single-post pages can contain many other articles. A series of equally
    /// plausible candidates falls back to the page's own card instead of the first.
    func platformRoot(_ doc:Document, url:URL?, matched:inout String?) throws -> Element? {
        try doc.select(".related-posts,.recommended-posts,.recommend-list,.recommendations,.recommend-container,.post-recommend,.related-articles,.advertisement,.ad-container,.sidebar,.comment-list,.comments,#comments,[role=banner],[role=navigation],ins.adsbygoogle").remove()
        if definition?.id == "zhidao", let link = url, let id = contentID(link)?.components(separatedBy:"/answer/").last,
           id.wholeMatch(of:#/[0-9]+/#) != nil {
            let answers = try doc.select("#target-content-\(id)")
            guard answers.size() == 1, let answer = answers.first() else { return nil }
            // The expand toggle precedes the actual answer on the public
            // detail page. Never promote its label or choose a nearby reply.
            try answer.select(".wgt-target-mask,.wgt-target-showbtn").remove()
            let text = try answer.select(".rich-content-container")
            if text.isEmpty() { return answer }
            return text.size() == 1 ? text.first() : nil
        }
        if definition?.id == "zhidao", let url, contentID(url)?.hasSuffix(".html") == true {
            // The question permalink may include a best answer and a list of
            // unrelated replies. Never choose the first generic .line.content.
            let accepted = try doc.select(".best-text")
            if !accepted.isEmpty() { return accepted.size() == 1 ? accepted.first() : nil }
            let cards = try doc.select(".best-answer, .wgt-best [id^=best-answer-]")
            if cards.size() == 1, let card = cards.first() {
                let body = try card.select(".answer-text, .target-text, .line.content")
                if body.size() == 1 { return body.first() }
            }
            return nil
        }
        if definition?.id == "zhihu", let url, let id = contentID(url), id.contains("answer/") {
            // An English answer permalink exposes one visible rich text block.
            // Do not promote suggested answers or parse the page's account state.
            let answers = try doc.select(".RichText.ztext")
            if url.path.hasPrefix("/en/answer/"), answers.size() == 1, let answer = answers.first(),
               try !answer.select("p[data-pid]").isEmpty() {
                matched = "site:.RichText.ztext"
                return answer
            }
        }
        if definition?.id == "telegram", let url, let id = contentID(url), url.path.hasPrefix("/s/") {
            // Channel pages contain several adjacent posts. Never take the
            // nearest post if the permalink was deleted or hidden.
            let posts = try doc.select(".tgme_widget_message[data-post]").array().filter {
                $0.field("data-post")?.lowercased() == id.lowercased()
            }
            guard posts.count == 1, let post = posts.first else { return nil }
            let texts = try post.select(".tgme_widget_message_text")
            guard texts.size() == 1 else { return nil }
            matched = "site:telegram-post"
            return texts.first()
        }
        if definition?.id == "hupu", try !doc.select(".post-reply-list-content").isEmpty() {
            try doc.select(".post-reply-list-content").remove()
        }
        if definition?.id == "sohu-video", let url, contentID(url)?.hasPrefix("legacy/") == true {
            let intros = try doc.select(".cont668A h2 + .txt")
            guard intros.size() == 1, let intro = intros.first(),
                  try intro.previousElementSibling()?.text().hasPrefix("内容简介") == true,
                  try doc.select(".cont668A h1").size() == 1 else { return nil }
            matched = "site:sohu-program"
            return intro
        }
        if definition?.id == "steam", let url, contentID(url) != nil {
            let guide = try doc.select("#profileBlock .guide.subSections")
            if guide.size() == 1, let article = guide.first(), try !article.select(".subSectionDesc").isEmpty() {
                for title in try article.select(".subSectionTitle") { _ = try title.tagName("h2") }
                matched = "site:steam-guide"
                return article
            }
        }
        if definition?.id == "mafengwo", let url, let identity = contentID(url), identity.hasPrefix("guide/") {
            let parts = identity.split(separator:"/")
            let wrappers = try doc.select("div.wrapper")
            guard parts.count == 3, wrappers.size() == 1,
                  try doc.select("input#book_id").first()?.field("value") == String(parts[1]),
                  try doc.select("input#catalog_id").first()?.field("value") == String(parts[2]),
                  let chapter = wrappers.first(), try chapter.select("h3").size() > 1 else { return nil }
            matched = "site:travel-chapter"
            return chapter
        }
        if definition?.id == "caixin", let url, url.host?.hasSuffix(".blog.caixin.com") == true {
            let articles = try doc.select(".blog-content .textbox #the_content")
            guard contentID(url) != nil, articles.size() == 1 else { return nil }
            matched = "site:caixin-blog"
            return articles.first()
        }
        let firstPost = ["tieba","nga","52pojie","chiphell"].contains(definition?.id ?? "")
        if firstPost, let url, let page = URLComponents(url:url,resolvingAgainstBaseURL:false)?.queryItems?.first(where:{ ["pn","page"].contains($0.name) })?.value, page != "1" { return nil }
        if definition?.id == "tieba", let post = try doc.select(".l_post").first() {
            // A missing/deleted first floor must not promote the next reply to the post.
            guard try firstTiebaFloor(post) else { return nil }
            return try post.select(".d_post_content").first()
        }
        if definition?.id == "nga" {
            let numbered = try doc.select("[id^=postcontent]").array().filter {
                $0.id().wholeMatch(of:#/postcontent[0-9]+/#) != nil
            }
            if !numbered.isEmpty { return numbered.first(where:{ $0.id() == "postcontent0" }) }
        }
        if definition?.id == "kuaishou", let url, let key = contentID(url),
           !key.contains("/"), let card = try Self.shortVideoCard(doc) {
            let captions = try card.select(Self.shortCaption)
            return captions.size() == 1 ? captions.first() : nil
        }
        if definition?.id == "kuaishou", url?.host == "ir.kuaishou.com" {
            guard let url, contentID(url) != nil else { return nil }
            let contents = try doc.select("article.node--type-nir-news .node__content")
            guard contents.size() == 1, let article = contents.first() else { return nil }
            try article.select("p#PURL").remove()
            return article
        }
        if definition?.id == "alltrails", let url, url.path.hasPrefix("/blog/") {
            guard contentID(url) != nil else { return nil }
            let articles = try doc.select("article")
            guard articles.size() == 1, let article = articles.first() else { return nil }
            return try article.select("[itemprop=articleBody]").first() ?? article
        }
        if definition?.id == "chiphell", let url {
            guard let key = contentID(url) else { return nil }
            if key.hasPrefix("review/") {
                let contents = try doc.select("#article_content")
                return contents.size() == 1 ? contents.first() : nil
            }
            if let first = try doc.select("#postlist > [id^=post_]").first() {
                return try first.select(".t_f").first()
            }
        }
        if definition?.id == "lofter", url?.path == "/selection" {
            guard let url, contentID(url) != nil else { return nil }
            let layouts = try doc.select(".g-mn > .g-boxv2")
                .filter { try $0.select(".m-hd > .intro").size() == 1 && !$0.select(".m-bd > .m-item").isEmpty() }
            guard layouts.count == 1, let root = layouts.first else { return nil }
            try root.select(".m-ft, .m-share, .m-like, .author img, #expandall, .m-selitem2").remove()
            // Empty overlay links on editorial cards represent the included works.
            for link in try root.select(".blog a.linkto[href]") {
                guard let raw = link.field("href"), let target = URL(string:raw), target.web,
                      target.path.hasPrefix("/post/"), contentID(target) != nil else {
                    try link.remove()
                    continue
                }
                if try link.text().isEmpty { try link.text("查看原作") }
            }
            return root
        }
        if definition?.id == "netease-news", let article = try doc.select("article.js-article").first() {
            let sections = try article.select("article.js-article > section.js-article-body")
            guard sections.size() == 1, let text = sections.first() else { return nil }
            try text.select(".js-open-app,.js-article-photoBottom,.js-recommend,.unfold-wrap,.m-ad").remove()
            for image in try text.select("img") where image.pictureSource?.hasSuffix("/images/2022/empty.png") == true {
                try image.remove()
            }
            return text
        }
        if definition?.id == "fandom" {
            try doc.select(".page-footer,.wikia-gallery-item .gallerybox-footer,.navbox,table.toccolours,.global-navigation,.fandom-community-header,.page-side-tools,.article-comments,.wds-global-footer").remove()
        }
        if definition?.id == "codepen" {
            // A saved editor page may contain rendered demos with their own
            // <article> or <main>. Read only the pen's explanatory metadata.
            try doc.select("pre,code,.editor,.preview,.pen-details-form,.pen-details label,.pen-details button").remove()
            for selector in [".pen-description",".pen-details"] {
                let descriptions = try doc.select(selector)
                if !descriptions.isEmpty() { return descriptions.size() == 1 ? descriptions.first() : nil }
            }
            return nil
        }
        if definition?.id == "qqmusic" {
            try doc.select(".lyric,.lyric__cont,#lrc_content,.songlist,.mod_songlist").remove()
            if let url, contentID(url)?.hasPrefix("albumDetail/") == true {
                let about = try doc.select(".mod_about")
                if about.size() == 1, let box = about.first(), try box.select(".about__tit").first()?.text() == "简介",
                   try box.select(".about__cont").size() == 1 {
                    return try box.select(".about__cont").first()
                }
            }
            let descriptions = try doc.select(body)
            return descriptions.size() == 1 ? descriptions.first() : nil
        }
        if definition?.id == "reddit", let url, let id = contentID(url),
           let entry = try doc.select(".Post[id^=t3_]").first(where:{ $0.id() == "t3_" + id }) {
            let body = try entry.select("[data-click-id=text] .RichTextJSON-root")
            // An empty or removed self post must not fall back to the votes
            // bar and nested recommendations of the entire post container.
            return body.size() == 1 ? body.first() : nil
        }
        if definition?.id == "dribbble" {
            try doc.select(".more-by-shot-thumbnail,.shot-actions,.user-details-section").remove()
        }
        if definition?.id == "xiachufang" {
            let steps = try doc.select(".recipe-show .steps")
            guard steps.size() == 1, let directions = steps.first() else { return nil }
            let ingredients = try doc.select(".recipe-show .ings")
            guard ingredients.size() == 1, let list = ingredients.first() else { return nil }
            let recipe = try SwiftSoup.parseBodyFragment(try list.outerHtml() + directions.outerHtml())
            matched = "site:.recipe-show .ings + .steps"
            return recipe.body()
        }
        if definition?.id == "bandcamp" {
            try doc.select(".lyricsText, .tralbum-lyrics, .inline_player").remove()
        }
        if ["gamersky","ali213"].contains(definition?.id ?? "") {
            try doc.select(".gs_bot_author, .gs_bot_recommend, .newstag_r, .related, .game_list").remove()
        }
        var selectors = body.components(separatedBy:", ")
        selectors.append("[itemprop=articleBody]")
        if definition?.id != "linkedin", ["文章","新闻","图文","百科","问答","帖子","讨论","代码"].contains(definition?.category(url)) {
            selectors.append("article")
        }
        for selector in selectors {
            let candidates = try doc.select(selector)
            guard let first = candidates.first() else { continue }
            if candidates.size() > 1 && !firstPost { continue }
            if try first.hasText() || !first.select("img").isEmpty() {
                matched = ["article","main","[itemprop=articleBody]"].contains(selector) ? "article" : "site:" + selector
                return first
            }
        }
        return nil
    }

    /// Read the public album identity only. The page may include other
    /// releases, player state and a track list, none of which supply prose.
    static func qqAlbumIdentity(_ doc:Document) throws -> String? {
        let headings = try doc.select(".mod_data h1.data__name_txt")
        guard headings.size() == 1, let title = try headings.first()?.text().blankNil,
              try doc.select(".mod_about .about__cont").size() == 1 else { return nil }
        let marker = "window.__INITIAL_DATA__"
        let blocks = try doc.select("script:not([src])").array().map { try $0.html() }.filter { $0.contains(marker) }
        guard blocks.count == 1 else { return nil }
        let parts = blocks[0].components(separatedBy:marker)
        guard parts.count == 2,
              let hit = parts[1].prefix(2048).firstMatch(of:#/^\s*=\s*\{"detail":\{"title":"([^"\\]{1,240})","picurl":"[^"]{1,1024}","id":[0-9]+,"albumMid":"([A-Za-z0-9]{14})",/#),
              String(hit.1) == title else { return nil }
        return String(hit.2)
    }

    /// Desktop captures can repeat the same owner above and below the canvas.
    /// Neither the platform publisher nor a suggested designer owns the work.
    func behanceCredits(_ doc:Document, clip:inout Clip) throws {
        if clip.author?.lowercased() == "behance" { clip.author = nil }
        let links = try doc.select(".project-owner-info.single-owner-info .profile-list-name > a[href]")
        var credits = [URL:String]()
        for link in links {
            guard let raw = link.field("href"), let url = URL(string:raw), PublicWeb.allowed(url),
                  ["www.behance.net","behance.net"].contains(url.host),
                  url.path.wholeMatch(of:#//[a-zA-Z0-9_.-]{1,80}/?/#) != nil,
                  url.query == nil, url.fragment == nil, let owner = try link.text().blankNil,
                  owner.count <= 120, credits[url] == nil || credits[url] == owner else { return }
            credits[url] = owner
        }
        if credits.count == 1, let owner = credits.first {
            clip.author = owner.value
            clip.profile = owner.key.absoluteString
            clip.handle = owner.key.lastPathComponent
        }
        let dates = try doc.select(".project-published .js-format-timestamp").array()
        let labels = try Set(dates.compactMap { try $0.text().blankNil })
        let seconds = Set(dates.compactMap { $0.field("data-timestamp") })
        if labels.count == 1, let label = labels.first, label.count <= 64 {
            clip.publishedText = label
            if seconds.count == 1, let raw = seconds.first, raw.wholeMatch(of:#/[0-9]{10}/#) != nil,
               let time = Double(raw) { clip.published = Date(timeIntervalSince1970:time) }
        }
    }

    struct WeiboArticle {
        var title:String
        var body:Element
        var author, profile, date, cover:String?
        var published:Date?
    }

    /// On the desktop page the editor starts hidden while the page initializes.
    /// Accept this template only with explicit public, unmasked, unpaid flags and
    /// the same article ID. Safari snapshots already omit non-visible nodes.
    func weiboArticle(_ doc:Document,id:String) throws -> WeiboArticle? {
        let editors = try doc.select(".WB_artical > .main_editor")
        guard editors.size() == 1, let editor = editors.first(),
              try editor.select(".title[node-type=articleTitle]").size() == 1,
              let title = try editor.select(".title[node-type=articleTitle]").first()?.text().blankNil,
              try editor.select("[node-type=contentBody]").size() == 1,
              let body = try editor.select("[node-type=contentBody]").first(),
              try editor.select("[hidden][node-type=contentBody], [aria-hidden=true][node-type=contentBody]").isEmpty()
        else { return nil }
        let refs = try doc.select("a[action-type=maskFollow][action-data]")
        if !refs.isEmpty() {
            guard refs.size() == 1, let raw = refs.first()?.field("action-data"),
                  let items = URLComponents(string:"?" + raw)?.queryItems,
                  items.filter({ $0.name == "refer_flag" }).map(\.value) == ["2309400003_" + id] else { return nil }
        }
        let style = (body.field("style") ?? "").lowercased().filter { !$0.isWhitespace }
        let configs = try doc.select("script:not([src])").array().map { try $0.html() }
            .filter { $0.contains("$CONFIG['isMask']") || $0.contains("$CONFIG['isPay']") }
        if !configs.isEmpty || !style.isEmpty || !refs.isEmpty() {
            guard configs.count == 1, refs.size() == 1,
                  ["","visibility:hidden","visibility:hidden;"].contains(style) else { return nil }
            let lines = configs[0].split(separator:"\n").map { $0.trimmingCharacters(in:.whitespacesAndNewlines) }
            for key in ["isPay","isSinglePayNew","isMask","isVClub","isLogin"] {
                let flag = "$CONFIG['\(key)']"
                guard lines.filter({ $0.hasPrefix(flag) }) == ["\(flag) = '0';"] else { return nil }
            }
        } else if try !editor.select("[node-type=maskContent]").isEmpty() { return nil }
        try body.select("script,style,iframe,object,embed,form,noscript,template,[hidden],[aria-hidden=true],.recommendations,.advertisement").remove()
        for child in try body.select("[style]") {
            let css = (child.field("style") ?? "").lowercased().filter { !$0.isWhitespace }
            if css.contains("display:none") || css.contains("visibility:hidden") { try child.remove() }
        }
        var article = WeiboArticle(title:title,body:body)
        let names = try editor.select(".authorinfo .author1 a[href]")
        if names.size() == 1, let name = names.first(), let path = name.field("href"),
           path.wholeMatch(of:#//u/[0-9]+/#) != nil {
            article.author = try name.text().blankNil
            article.profile = path
        }
        if let time = try editor.select(".authorinfo .time").first() {
            article.date = try time.text().blankNil
            if let raw = time.field("bjtimestamp"), raw.wholeMatch(of:#/[0-9]{10}/#) != nil,
               let seconds = Double(raw) { article.published = Date(timeIntervalSince1970:seconds) }
        }
        article.cover = try doc.select(".WB_artical > .main_toppic img").first()?.pictureSource
        return article
    }

    static let shortCaption = ".photo-desc,.caption,.video-desc,.video-info-title"

    private static func videoCards(_ doc:Document) throws -> [Element] {
        try doc.select(".video-detail,.photo-detail").array().filter {
            try !$0.select(shortCaption).isEmpty()
        }
    }

    static func shortVideoCard(_ doc:Document) throws -> Element? {
        let cards = try videoCards(doc)
        return cards.count == 1 ? cards.first : nil
    }

    func firstTiebaFloor(_ post:Element) throws -> Bool {
        let labels = try post.select("span.tail-info").array().map { try $0.text() }
        if let floor = labels.first(where:{ $0.wholeMatch(of:#/[0-9]+楼/#) != nil }) { return floor == "1楼" }
        return try !post.select(".d_post_content_firstfloor").isEmpty()
    }

    func blockedPage(_ doc:Document, title:String, url:URL?) throws -> Bool {
        let heading = title.lowercased().trimmingCharacters(in:.whitespacesAndNewlines)
        let path = url?.path.lowercased() ?? ""
        switch definition?.id {
        case "tencent-video" where heading == "页面错误": return true
        case "wikipedia" where try !doc.select("#noarticletext,.noarticletext,.mw-noarticletext,#mw-permissionerror,.mw-permissionerror").isEmpty(): return true
        case "fandom" where try !doc.select("#noarticletext,.noarticletext,.mw-noarticletext").isEmpty(): return true
        case "etsy" where try !doc.select("[data-buy-box-listing-unavailable],.listing-page-unavailable").isEmpty(): return true
        case "lofter" where heading.hasPrefix("lofter（乐乎）") || heading.hasPrefix("登录lofter"): return true
        case "nga" where heading.hasPrefix("访客") || heading.hasPrefix("访问受限"): return true
        case "netease-news":
            // Empty placeholders are normal. An active pay prompt or a
            // different article ID must not fall through to quoted metadata.
            if let pay = try doc.select("article.js-article .js-pay-wrap").first(),
               pay.hasText() || !pay.children().isEmpty() { return true }
            if try doc.select("article.js-article").size() > 1 { return true }
            if let declared = try doc.select("html[data-id]").first()?.field("data-id"),
               let url, let key = contentID(url), key != declared { return true }
        case "alltrails":
            // A trail URL can return the discovery page without a canonical URL.
            if let url, let key = contentID(url), !key.hasPrefix("blog/") {
                if heading.hasPrefix("alltrails: trail guides") { return true }
                if try !doc.select(".trail-list").isEmpty(),
                   try doc.select("[data-testid=trail-description], .trail-description").isEmpty(),
                   heading == "alltrails" || heading.hasPrefix("alltrails:") { return true }
            }
        case "zhidao" where heading == "百度知道 - 信息提示": return true
        case "imdb","dribbble":
            if try !doc.select("#challenge-container, #aws-waf-captcha-container").isEmpty() { return true }
        default: break
        }
        if ["/mp/wappoc_appmsgcaptcha","/mp/verifycode"].contains(path) { return true }
        if ["login","signin","sign-in","accounts/login","account/login","passport/login","checkpoint","captcha","404","auth/login","challenge","sorry","wappass"].contains(where:{ path == "/" + $0 || path.hasPrefix("/" + $0 + "/") }) { return true }
        if ["验证码_","sina visitor system","微博访客系统","环境异常","请登录","用户登录","访问验证","访问异常","访问过于频繁","安全验证","安全中心 - 验证","百度安全验证","系统繁忙","出错啦","页面不存在","内容已删除","风险提示","security check","robot check","attention required","just a moment","access denied","log in to","sign in to","login •","sign up or log in","you've been blocked","page not found","verify you are human","403 forbidden","404 not found","something went wrong"].contains(where:heading.hasPrefix) { return true }
        if ["登录","login","sign in","log in","验证码","captcha","403","404","error","robot or human?"].contains(heading) { return true }
        return try !doc.select("#challenge-running, #challenge-stage, #captcha-container, #biliMainCaptcha, .geetest_panel, .access-denied, .paywall-overlay, [data-testid=paywall]").isEmpty()
    }

    /// Safari can include suggested posts in the same snapshot. Bind before
    /// reading either the first byline or body, even when only one post is present.
    func scopeSharedPost(_ doc:Document,id:String?) throws -> Bool {
        guard let id else { return true }
        switch definition?.id {
        case "chiphell" where id.wholeMatch(of:#/[0-9]+/#) != nil:
            // A saved first page can begin with a reply when the first floor
            // has been filtered out. A reply's owner must not become the OP.
            let posts = try doc.select("#postlist > [id^=post_]").array()
            if let first = posts.first {
                let marker = try first.select("[id^=postnum]").first()?.text().blankNil
                if let marker,
                    !["楼主","樓主","1","1楼","#1","1#"].contains(marker.filter { !$0.isWhitespace }) { return false }
                guard let pid = first.id().wholeMatch(of:#/post_([0-9]+)/#),
                      try first.select(".t_f").size() == 1,
                      let body = try first.select(".t_f").first(),
                      body.id().isEmpty || body.id() == "postmessage_" + pid.1 else { return false }
                let text = try body.text()
                if ["提示: 作者被禁止","提示: 该帖被管理员","您无权","本帖被隐藏","本帖已被删除"].contains(where:text.hasPrefix) {
                    return false
                }
                // Discuz uses a placeholder GIF and a tooltip containing a
                // second copy of each attachment. Keep the in-post file only.
                try body.select(".aimg_tip, .pstatus, .attach_nopermission .tip").remove()
                for image in try body.select("img[id^=aimg_][inpost=1]") {
                    if let raw = image.field("file"), let url = URL(string:raw),
                       PublicWeb.allowed(url), url.host == "static.chiphell.com",
                       url.path.hasPrefix("/forum/"), url.query == nil, url.fragment == nil {
                        try image.attr("data-original",raw)
                    } else if image.field("src")?.hasSuffix("/common/none.gif") == true {
                        try image.remove()
                    }
                }
                for other in posts.dropFirst() { try other.remove() }
            } else if try doc.select(".t_f").size() > 1 { return false }
        case "kuaishou" where id.wholeMatch(of:#/[A-Za-z0-9_-]+/#) != nil:
            let cards = try Self.videoCards(doc)
            guard !cards.isEmpty else { return true }
            let candidates = try cards.filter { card in
                var ids = Set<String>()
                if let key = card.field("data-photo-id") { ids.insert(key) }
                for node in try card.select("a[rel=bookmark][href]") {
                    guard let raw = node.field("href"),
                          let link = URL(string:raw,relativeTo:URL(string:"https://www.kuaishou.com"))?.absoluteURL,
                          PublicWeb.allowed(link), let key = contentID(link) else { return false }
                    ids.insert(key)
                }
                return ids.isEmpty ? cards.count == 1 : ids == [id]
            }
            guard candidates.count == 1, try candidates[0].select(Self.shortCaption).size() == 1 else { return false }
            for card in cards where card !== candidates[0] { try card.remove() }
        case "xueqiu":
            // A timeline and the shared status may be in the same snapshot.
            // A link inside the prose can be a citation, never a permalink.
            let sections = ".article__bd__detail, .status-content"
            let cards = try doc.select("article").array().filter { try !$0.select(sections).isEmpty() }
            var marked = false
            var matches = [Element]()
            for card in cards {
                let links = try card.select("header a[rel=bookmark][href], header a[href]:has(time)")
                if links.isEmpty() { continue }
                marked = true
                let ids = Set(links.compactMap { link -> String? in
                    guard let raw = link.field("href"),
                          let url = URL(string:raw,relativeTo:URL(string:"https://xueqiu.com"))?.absoluteURL,
                          PublicWeb.allowed(url) else { return nil }
                    return contentID(url)
                })
                if ids == [id] { matches.append(card) }
            }
            if marked {
                guard matches.count == 1 else { return false }
                for card in cards where card !== matches[0] { try card.remove() }
            }
            if try doc.select(".article__bd__detail").size() > 1 { return false }
            if try doc.select(".article__bd__detail").isEmpty(), try doc.select(".status-content").size() > 1 { return false }
        case "dribbble":
            let media = try doc.select(".shot-media-container[data-shot-id]").array()
            if !media.isEmpty && (media.count != 1 || media[0].field("data-shot-id") != id) { return false }
        case "reddit":
            let containers = try doc.select(".Post[id^=t3_]").array()
            if !containers.isEmpty {
                let matching = containers.filter { $0.id() == "t3_" + id }
                guard matching.count == 1 else { return false }
                for node in containers where node !== matching[0] { try node.remove() }
            }
            let posts = try doc.select("shreddit-post").array()
            guard !posts.isEmpty else { return true }
            let matches = posts.filter { $0.field("id")?.lowercased() == "t3_" + id.lowercased() }
            if matches.isEmpty { return posts.count == 1 && posts[0].field("id") == nil }
            guard matches.count == 1 else { return false }
            for node in posts where node !== matches[0] { try node.remove() }
        case "weibo" where try !doc.select(".wbpro-feed-ogText").isEmpty():
            let cards = try doc.select("article").array().filter { try !$0.select(".wbpro-feed-ogText").isEmpty() }
            let matches = try cards.filter { card in
                let timestamps = try card.select("header a[class*=head-info_time][href]")
                guard timestamps.size() == 1,
                      let raw = timestamps.first()?.field("href"),
                      let link = URL(string:raw,relativeTo:URL(string:"https://weibo.com"))?.absoluteURL else { return false }
                return contentID(link) == id
            }
            guard matches.count == 1 else { return false }
            for node in cards where node !== matches[0] { try node.remove() }
        case "weibo" where id.wholeMatch(of:#/[0-9]+/#) != nil:
            let cards = try doc.select(".card-wrap").array().filter { (try? !$0.select(".weibo-text,.WB_text,.detail_wbtext").isEmpty()) == true }
            guard cards.contains(where:{ $0.hasAttr("mid") || $0.hasAttr("data-mid") }) else { return true }
            let matches = cards.filter { ($0.field("mid") ?? $0.field("data-mid")) == id }
            guard matches.count == 1 else { return false }
            for node in cards where node !== matches[0] { try node.remove() }
        default: break
        }
        return true
    }

    /// Keep one visible, attributed answer separate from the question title.
    /// Related questions and the people who voted are not the answer author.
    func questionPreview(_ doc:Document,url:URL,clip:inout Clip) throws {
        guard url.pathComponents.count == 2, let host = url.host,
              let answer = try doc.select(".AnswerPagedList .Answer").first(),
              let header = try answer.select(".AnswerHeader").first(),
              let profile = try header.select("a.user[href^='/profile/']").first(),
              let name = try profile.text().blankNil, let path = profile.field("href"),
              let link = try header.select("a.answer_permalink").first()?.field("href"),
              let reply = URL(string:link,relativeTo:url)?.absoluteURL,
              reply.host == host, reply.path == url.path + "/answer/" + String(path.dropFirst(9)),
              let text = try answer.select(".ExpandedAnswer > .rendered_qtext").first()?.text().blankNil,
              text.count <= 12000 else { return }
        clip.author = name
        clip.profile = URL(string:path,relativeTo:url)?.absoluteURL.absoluteString
        clip.markdown = ("回答节选 · " + name + "\n\n" + text)
            .replacingOccurrences(of:"<",with:"&lt;").replacingOccurrences(of:"![",with:"!&#91;")
        clip.bodyResult = .partial
        clip.warnings.append("作者为首个可见回答的署名，仅保存该回答的可见内容。")
    }

    func byline(_ doc:Document) throws -> String? {
        let selector:String
        switch definition?.id {
        case "miyoushe":
            guard try doc.select(".mhy-user-card__link").size() == 1 else { return nil }
            selector = ".mhy-user-card__link .mhy-account-title__name"
        case "kuaishou": selector = ".video-detail .user-name, .photo-detail .author-name"
        case "wechat": selector = "#js_name"
        case "caixin": selector = "#author_baidu, .blog-content .author_detail p.name"
        case "ithome": selector = "#author_baidu strong, #author_baidu"
        case "xiachufang": selector = ".recipe-show .author .name"
        case "bandcamp": selector = "#name-section [itemprop=byArtist] a"
        case "nga": selector = "#postauthor0"
        case "lofter": selector = ".post-ctc .post-author, .post-header .author"
        case "qqmusic": selector = ".data__singer a, a.data__singer"
        case "3839": selector = ".artInfo .sp3"
        case "bilibili": selector = ".up-name, .username"
        case "weibo": selector = "article header a[class*=head_name], .card-wrap .name, .weibo-top .m-text-cut"
        case "zhihu": selector = ".AuthorInfo-name"
        case "v2ex": selector = "#Main .header small a[href^='/member/']"
        case "jike": selector = ".info .title"
        case "cnblogs": selector = "#Header1_HeaderTitle, #author_profile_info a"
        case "csdn": selector = "#uid, .follow-nickName"
        case "github": selector = "[rel=author]"
        case "telegram": selector = ".tgme_widget_message_owner_name, .tgme_page_title"
        case "reddit": return try doc.select("shreddit-post").first()?.field("author")
        case "xiaoyuzhou": selector = ".podcast-title, .podcast-name"
        case "tieba": selector = ".p_author_name"
        case "52pojie","chiphell": selector = ".authi .xw1"
        case "hackernews": selector = ".fatitem .hnuser"
        default: return nil
        }
        return try doc.select(selector).first()?.text().blankNil
    }
}

extension PageAdapter {
    static func tripListing(_ doc:Document) throws -> URL? {
        let links = try doc.select("head link[rel=alternate][hreflang=en]")
        guard links.size() == 1, let raw = links.first()?.field("href"),
              let link = URL(string:raw), link.web, link.host == "www.tripadvisor.com",
              link.query == nil, link.fragment == nil, link.port == nil,
              let key = forURL(link).contentID(link),
              try doc.select("h1#HEADING[property=name]").size() == 1 else { return nil }
        let markers = try doc.select(".savesHover[data-locationid]")
        guard markers.size() == 1, let location = markers.first()?.field("data-locationid"),
              location.wholeMatch(of:#/[0-9]+/#) != nil, key.hasSuffix("-d" + location) else { return nil }
        return link
    }

    // A Shot can contain multiple media objects. Only a unique video with
    // the same title and creator can supply a media upload timestamp.
    static func shotUpload(_ doc:Document, clip:Clip) throws -> String? {
        guard let name = clip.author, let id = clip.sourceID, clip.handle != nil,
              let key = try doc.select(".shot-media-container[data-shot-id]").first()?.field("data-shot-id"),
              key == id else { return nil }
        var stamps = Set<String>()
        for node in try doc.select("body > script[type='application/ld+json'], head script[type='application/ld+json']") {
            let data = Data(node.data().utf8)
            guard data.count <= 512 << 10, let objects = try? JSONSerialization.jsonObject(with:data) as? [JSON] else { continue }
            for row in objects where row.str("@type") == "VideoObject" {
                guard row.str("name") == clip.title, (row["creator"] as? JSON)?.str("name") == name,
                      let media = URL(string:row.str("contentUrl")), PublicWeb.allowed(media),
                      media.host == "cdn.dribbble.com", media.path.hasPrefix("/userupload/"),
                      let stamp = row.str("uploadDate").wholeMatch(of:#/[0-9]{4}-[0-9]{2}-[0-9]{2} [0-9]{2}:[0-9]{2}:[0-9]{2} [+-][0-9]{4}/#)
                else { continue }
                stamps.insert(String(stamp.0))
            }
        }
        return stamps.count == 1 ? stamps.first : nil
    }

    /// Keep only facts from one identified work. Ignore prices in related
    /// products, unscoped reviews and secondary shop addresses.
    func pageFacts(_ doc:Document, url:URL, id:String, site:String) throws -> String? {
        guard let declared = try doc.select("head meta[property='og:url'], head link[rel=canonical]").first(),
              let raw = declared.field("content") ?? declared.field("href"),
              let address = URL(string:raw), address.host == url.host, contentID(address) == id else { return nil }
        func one(_ css:String, _ attribute:String? = nil) throws -> String? {
            let nodes = try doc.select(css)
            guard nodes.size() == 1, let node = nodes.first() else { return nil }
            return try visible(node,attribute)
        }
        func visible(_ node:Element,_ attribute:String? = nil) throws -> String? {
            var cursor:Element? = node
            while let current = cursor {
                if current.hasAttr("hidden") || current.field("aria-hidden") == "true" ||
                   current.hasClass("hidden") || current.hasClass("recommendations") { return nil }
                cursor = current.parent()
            }
            let text = try attribute.map { try node.attr($0) } ?? node.text()
            guard text.count <= 120, !text.contains("://"), !text.contains("<"),
                  text.rangeOfCharacter(from:.controlCharacters) == nil else { return nil }
            return text.blankNil
        }
        var facts:[String] = []
        switch site {
        case "trakt" where id.hasPrefix("movies/") || id.hasPrefix("shows/"):
            // Film credits belong to this overview, never to the cast carousel,
            // a related film or the person who posted a review.
            let list = "#overview.info ul.additional-stats"
            guard try doc.select(list).size() == 1,
                  try doc.select("#overview[itemprop=description]").size() == 1 else { return nil }
            var fields = [String:String]()
            var seen = Set<String>()
            for row in try doc.select(list + " > li") {
                guard let label = try row.select("label").first()?.text(),
                      ["Director","Released","Runtime","Genres"].contains(label) else { continue }
                guard seen.insert(label).inserted else { fields.removeValue(forKey:label); continue }
                guard try visible(row) != nil else { continue }
                switch label {
                case "Director":
                    let people = try row.select("a[href^=/people/]")
                    if people.size() == 1, let link = people.first(), let person = try visible(link) {
                        fields[label] = "导演 " + person
                    }
                case "Released":
                    let date = row.ownText()
                    if date.wholeMatch(of:#/[A-Za-z]{3,9} [0-9]{1,2}, [0-9]{4}/#) != nil {
                        fields[label] = "上映 " + date
                    }
                case "Runtime":
                    let length = row.ownText()
                    if length.wholeMatch(of:#/[1-9][0-9]{0,3} mins?/#) != nil { fields[label] = "片长 " + length }
                default:
                    let tags = try row.select("span[itemprop=genre]").compactMap { try visible($0) }
                    if !tags.isEmpty { fields[label] = "类型 " + tags.joined(separator:"、") }
                }
            }
            facts = ["Director","Released","Runtime","Genres"].compactMap { fields[$0] }
            let cast = "#overview.info #actors .posters"
            if try doc.select(cast).size() == 1 {
                var credits:[String] = []
                for actor in try doc.select(cast + " li > a[href^=/people/] > .titles").prefix(5) {
                    guard let person = try actor.one("h4.name[itemprop=name]"),
                          let role = try actor.one("h4.character"),
                          let who = try visible(person), let character = try visible(role),
                          who.count <= 50, character.count <= 50 else { continue }
                    let entry = who + "（" + character + "）"
                    if !credits.contains(entry) { credits.append(entry) }
                }
                if !credits.isEmpty { facts.append("演员节选 " + credits.joined(separator:"、")) }
            }
        case "ebay" where url.path.hasPrefix("/itm/"):
            guard try one("#descItemNumber") == id else { return nil }
            if let condition = try one("#mainContent #vi-itm-cond[itemprop=itemCondition]") {
                facts.append("成色 " + condition)
            }
            if let price = try one("#mainContent #vi-mskumap-none #prcIsum[itemprop=price]","content"),
               price.wholeMatch(of:#/[0-9]{1,14}(?:\.[0-9]{1,6})?/#) != nil,
               let currency = try one("#mainContent #vi-mskumap-none [itemprop=priceCurrency]","content"),
               currency.wholeMatch(of:#/[A-Z]{3}/#) != nil {
                facts.append("页面标价 " + price + " " + currency)
            }
            let specs = "#vi-desc-maincntr .itemAttr"
            if try doc.select(specs).size() == 1 {
                if let brand = try one(specs + " [itemprop=brand] [itemprop=name]") {
                    facts.append("品牌 " + brand)
                }
                if let part = try one(specs + " [itemprop=mpn]"),
                   part.wholeMatch(of:#/[A-Za-z0-9][A-Za-z0-9._ -]{0,59}/#) != nil {
                    facts.append("制造商零件号 " + part)
                }
            }
        case "yelp" where url.path.hasPrefix("/biz/"):
            guard try one(".biz-page-header h1.biz-page-title") != nil,
                  try one(".mapbox-container .map-box-address address") != nil else { return nil }
            if let categories = try one(".biz-page-header .category-str-list") {
                facts.append("类别 " + categories)
            }
            if let phone = try one(".mapbox-container .biz-phone"),
               phone.wholeMatch(of:#/[+()0-9 .-]{6,30}/#) != nil {
                facts.append("商户电话 " + phone)
            }
            if let range = try one(".biz-page-header [itemprop=priceRange]"),
               range.wholeMatch(of:#/[$]{1,4}/#) != nil { facts.append("价位 " + range) }
            // Include a full, unambiguous weekly schedule only. A clock-relative
            // status such as "Open now" would be misleading in an offline copy.
            if let schedule = try doc.one(".biz-hours .hours-table") {
                var week:[String:String] = [:]
                let days = ["Mon","Tue","Wed","Thu","Fri","Sat","Sun"]
                let rows = try schedule.select("tr")
                if rows.size() == days.count {
                    for row in rows {
                        guard let day = try row.one("th"), let key = try visible(day), days.contains(key),
                              let cell = try row.one("td:not(.extra)"), let hours = try visible(cell),
                              hours == "Closed" || hours.wholeMatch(of:#/[0-9]{1,2}:[0-5][0-9] [ap]m - [0-9]{1,2}:[0-5][0-9] [ap]m/#) != nil
                        else { break }
                        week[key] = hours
                    }
                    if week.count == days.count {
                        facts.append("页面营业时间 " + days.compactMap { day in week[day].map { day + " " + $0 } }.joined(separator:"、"))
                    }
                }
            }
            let score = ".biz-page-header [itemprop=aggregateRating] "
            if let stars = try one(score + "[itemprop=ratingValue]","content"),
               let value = Double(stars), (0...5).contains(value),
               stars.wholeMatch(of:#/[0-5](?:\.[0-9]{1,2})?/#) != nil,
               let count = try one(score + "[itemprop=reviewCount]"),
               count.wholeMatch(of:#/[1-9][0-9]{0,8}/#) != nil {
                facts.append("页面评分 " + stars + "（" + count + " 条评价）")
            }
        case "dribbble" where url.path.hasPrefix("/shots/"):
            guard try doc.select(".shot-page-container").size() == 1,
                  let width = try one("head meta[property='og:image:width']","content"),
                  let height = try one("head meta[property='og:image:height']","content"),
                  width.wholeMatch(of:#/[1-9][0-9]{0,4}/#) != nil,
                  height.wholeMatch(of:#/[1-9][0-9]{0,4}/#) != nil else { return nil }
            facts.append("分享预览图 " + width + " × " + height)
        default: return nil
        }
        return facts.joined(separator:" · ").blankNil
    }

    /// Only visible place details, not the viewport, suggestions or nearby businesses.
    func placeDetails(_ doc: Document, url: URL?, clip: inout Clip) throws {
        if definition?.id == "tripadvisor", let url,
           let page = try Self.tripListing(doc), contentID(page) == contentID(url) {
            let addresses = try doc.select(".above_fold_listing_details .detail_section.info address [property=address]")
            guard addresses.size() == 1, let address = addresses.first(),
                  let title = try doc.select("#HEADING").first()?.text().blankNil,
                  try address.select("[property=streetAddress]").size() == 1,
                  try address.select("[property=addressLocality]").size() == 1,
                  let line = try address.text().blankNil, line.count <= 400 else { return }
            clip.title = title
            clip.markdown = line.replacingOccurrences(of:"<",with:"&lt;").replacingOccurrences(of:"![",with:"!&#91;")
            clip.bodyResult = .partial
            clip.warnings.append("仅取得景点页面提供的地址，未核对当前营业情况或用户评价。")
            return
        }
        guard definition?.id == "google-maps", let url,
              Self.mapLabel(url) != nil else { return }
        let panels = try doc.select("[role=main][aria-label]")
        guard panels.size() == 1, let panel = panels.first(),
              let name = panel.field("aria-label"), name.count <= 160,
              try panel.select("h1").size() == 1, try panel.select("h1").text() == name else { return }
        let addresses = try panel.select("button[aria-label]").array().compactMap { button -> String? in
            guard let label = button.field("aria-label"),
                  let match = label.wholeMatch(of:#/(?i:address|地址)[:：]\s*(.+)/#),
                  let address = String(match.1).blankNil, address.count <= 350,
                  try button.text().contains(address) else { return nil }
            return address
        }
        guard addresses.count == 1 else { return }
        var lines = ["地址 · " + addresses[0]]
        let summaries = try panel.select("[role=region][aria-label]").array().filter {
            let label = $0.field("aria-label") ?? ""
            return [name + "简介",name + "簡介","About " + name].contains(label)
        }
        if summaries.count == 1, let text = try summaries[0].text().blankNil, text.count < 700 {
            lines.insert(text,at:0)
        }
        if let pin = Self.sharedPin(url) { lines.append(pin.body) }
        clip.title = name
        clip.markdown = lines.joined(separator:"\n\n").replacingOccurrences(of:"<",with:"&lt;")
            .replacingOccurrences(of:"![",with:"!&#91;")
        clip.bodyResult = .partial
        clip.warnings.append("保存页面可见的地点资料，未采集商家列表和评价。")
    }

    /// Mobile shares have no playlist. Bind the visible byline to both
    /// the selected video and its declared title before trusting the card.
    func mobileTencent(_ doc:Document, url:URL, clip:inout Clip) throws -> Bool {
        let canonicals = try doc.select("head link[rel=canonical]")
        guard let id = contentID(url), canonicals.size() == 1,
              let raw = canonicals.first()?.field("href"), let canonical = URL(string:raw),
              canonical.web, canonical.host == url.host, canonical.path == url.path,
              contentID(canonical) == id else { return false }
        try doc.select("script,style,template,[hidden],[aria-hidden=true],.recommendations").remove()
        let panels = try doc.select("#universal_video_desc")
        guard panels.size() == 1, let panel = panels.first() else { return false }
        let titles = try panel.select(".video-desc-title")
        guard titles.size() == 1, let title = try titles.first()?.text().blankNil,
              [title,"【腾讯视频】 " + title].contains(clip.title), title.count <= 300 else { return false }
        let fields = try panel.select(".sub-title .desc").array().map { try $0.text() }
        guard fields.count == 2, let uploader = fields[0].blankNil, uploader.count <= 100,
              uploader != "undefined", uploader != "Tencent VFE Team",
              let day = fields[1].firstMatch(of:#/([0-9]{4}年[0-9]{1,2}月[0-9]{1,2}日)上传$/#) else { return false }
        clip.title = title
        clip.author = uploader
        clip.uploadedText = String(day.1)
        let label = uploader.replacingOccurrences(of:"<",with:"&lt;").replacingOccurrences(of:"[",with:"&#91;")
        var details = ["上传者 · " + label, "上传日期 · " + String(day.1)]
        if let raw = try doc.select("head meta[property=og:description]").first()?.field("content"),
           let intro = cleanSummary(raw,title:title).blankNil {
            details.append(intro.replacingOccurrences(of:"<",with:"&lt;").replacingOccurrences(of:"[",with:"&#91;"))
        }
        clip.markdown = details.joined(separator:"\n\n")
        clip.bodyResult = .partial
        clip.warnings.append("已保存作品页资料和原链接，未下载视频。")
        return true
    }

    /// Bind the highlighted playlist row to the work heading. Player error
    /// messages and recommendations are not a description of the work.
    func tencentDetails(_ doc: Document, url: URL?, clip: inout Clip) throws {
        guard definition?.id == "tencent-video", let url, let id = contentID(url),
              let canonical = try doc.select("link[rel=canonical]").first()?.field("href"),
              let declared = URL(string:canonical), declared.host == url.host,
              declared.path == url.path, contentID(declared) == id else { return }
        let headings = try doc.select("#mvp_pc_introduction .title")
        guard headings.size() == 1, let title = try headings.first()?.text().blankNil,
              let intro = headings.first()?.parent()?.parent(),
              intro.hasClass("video-detail-intro-old") else { return }
        clip.title = title
        var fields = [String]()
        if let stats = try intro.select(".detail-info-txt").first()?.text(),
           let date = stats.firstMatch(of:#/([0-9]{4}年[0-9]{1,2}月[0-9]{1,2}日)上传$/#) {
            clip.uploadedText = String(date.1)
            fields.append("上传日期 · " + date.1)
        }
        let items = try doc.select("#mvp_pc_sv_mixed_feeds_sv_detail_play_list .video-item")
        let matches = try items.array().filter { try $0.select(".video-item-right-main.selected").text() == title }
        if matches.count == 1, let value = try matches[0].select(".corner-wrap .text").first()?.text(),
           value.wholeMatch(of:#/(?:[0-9]{1,3}:)?[0-9]{1,2}:[0-5][0-9]/#) != nil {
            fields.append("时长 · " + value)
        }
        guard !fields.isEmpty, try doc.select(".video_desc, .video_summary").isEmpty() else { return }
        clip.markdown = fields.joined(separator:"\n\n")
        clip.bodyResult = .partial
        clip.warnings.append("仅取得作品资料，未取得视频简介或媒体文件。")
    }

    /// A Maps URL can name a place even when the web response is only a JS shell.
    /// A search term or viewport centre is not a verified address or location.
    static func mapLabel(_ url:URL) -> String? {
        guard PlatformRegistry.match(url)?.id == "google-maps",
              ["google.com","www.google.com","maps.google.com"].contains(url.host),
              let parts = URLComponents(url:url,resolvingAgainstBaseURL:false) else { return nil }
        let segments = parts.percentEncodedPath.split(separator:"/")
        var value:String?
        if segments.count >= 3 && segments[0] == "maps" && segments[1] == "place" {
            value = segments[2].replacingOccurrences(of:"+",with:" ").removingPercentEncoding
        } else if url.path == "/maps/search" {
            var query = parts
            query.percentEncodedQuery = parts.percentEncodedQuery?.replacingOccurrences(of:"+",with:"%20")
            let items = query.queryItems ?? []
            let terms = items.filter { $0.name == "query" }
            guard items.filter({ $0.name == "api" }).map(\.value) == ["1"], terms.count == 1 else { return nil }
            value = terms[0].value
        }
        guard let label = value?.blankNil, label.count <= 200, !label.hasPrefix("@"),
              label.rangeOfCharacter(from:.controlCharacters) == nil, !label.contains("://"),
              !label.contains("/"), !label.contains("<"), !label.contains(">") else { return nil }
        return label
    }

    /// Only the explicit Maps search query can represent the pin. Never take
    /// coordinates from the viewport, transit route or undocumented data blob.
    static func sharedPin(_ url:URL) -> (label:String, body:String)? {
        guard url.path == "/maps/search", let value = mapLabel(url),
              let match = value.wholeMatch(of:#/(-?[0-9]{1,2}(?:\.[0-9]{1,15})?),\s*(-?[0-9]{1,3}(?:\.[0-9]{1,15})?)/#),
              let latitude = Double(match.1), let longitude = Double(match.2),
              abs(latitude) <= 90, abs(longitude) <= 180,
              let identity = forURL(url).contentID(url), identity.hasPrefix("place/") else { return nil }
        let body = "纬度 · \(match.1)\n\n经度 · \(match.2)\n\nGoogle 地点 ID · \(identity.dropFirst(6))"
        return ("地图位置 · " + value, body)
    }

    func looksLikeHome(_ title:String) -> Bool {
        let value = title.lowercased()
        if definition?.id == "kuaishou", ["短视频-快手","快手短视频"].contains(value) { return true }
        return value == name.lowercased() || ["google maps","喜马拉雅-国内专业","oschina - 开源","lofter（乐乎）","tiktok - make your day","腾讯视频 - 首页"].contains(where:value.hasPrefix)
    }

    func cleanSummary(_ text:String?,title:String) -> String {
        guard let summary = text?.blankNil, !looksLikeHome(title) else { return "" }
        if definition?.id == "alltrails", summary.range(of:#"(?i)^search over [0-9,.]+ trails\b"#,options:.regularExpression) != nil { return "" }
        if definition?.id == "tencent-video", ["undefined","null"].contains(summary.lowercased()) { return "" }
        if definition?.id == "trakt", summary.lowercased() == "trakt web: track your shows & movies" { return "" }
        if definition?.id == "qqmusic", summary.hasPrefix("QQ音乐是腾讯公司") { return "" }
        if definition?.id == "tripadvisor", summary.contains("See reviews, articles, and photos of") ||
            summary.contains("猫途鹰为你提供") || summary.contains("猫途鹰Tripadvisor有旅游客人分享") { return "" }
        if definition?.id == "codepen", ["...", "…", "Untitled"].contains(summary) { return "" }
        if definition?.id == "lofter", ["LOFTER品质生活内容专题","LOFTER专题"].contains(summary) { return "" }
        let boilerplate = ["快手是一款国民级短视频","AcFun是国内首家","芒果TV-大家都在看","即刻App，享受探索","米游社是米哈游",
                           "国内专业音频分享平台","Discover the magic of the internet at Imgur",
                           "Find local businesses, view maps","View Ride segment | Strava","Insights from Googlers into"]
        if boilerplate.contains(where:summary.hasPrefix) || summary.lowercased() == name.lowercased() { return "" }
        if definition?.id == "bilibili", let stats = summary.range(of:", 视频播放量") {
            return String(summary[..<stats.lowerBound]).blankNil ?? ""
        }
        return summary
    }

    /// Narrowly scoped, inert fragments from public pages. Never run JavaScript or load a player.
    func supplement(_ doc:Document, schema:StructuredPost, clip:inout Clip) throws -> (body:Element, cover:String?)? {
        guard broad else { return nil }
        var raw:String?, cover:String?
        switch definition?.id {
        case "imgur":
            if let album = try publicAlbum(doc,clip:&clip) { return (album,nil) }
        case "blogger":
            let nodes = try doc.select(".post-body [itemprop=articleBody] script[type='text/template']")
            if nodes.size() == 1 { raw = try nodes.first()?.html() }
        case "mastodon":
            if let body = schema.text, body.hasPrefix("<p") { raw = body }
        case "acfun":
            guard let source = clip.sourceID else { return nil }
            for node in try doc.select("#main script") {
                let script = try node.html().trimmingCharacters(in:.whitespacesAndNewlines)
                let prefix = "window.articleInfo = "
                guard script.hasPrefix(prefix), let end = script.range(of:"};"),
                      let data = String(script[..<end.upperBound].dropFirst(prefix.count).dropLast()).data(using:.utf8),
                      data.count < 2 << 20,
                      let row = try? JSONSerialization.jsonObject(with:data) as? JSON,
                      "ac" + row.str("articleId") == source,
                      let parts = row["parts"] as? [JSON], !parts.isEmpty else { continue }
                raw = parts.compactMap { $0.str("content").blankNil }.joined(separator:"\n")
                clip.sourceKind = "文章"
                clip.title = row.str("title").blankNil ?? clip.title
                clip.author = (row["user"] as? JSON)?.str("name").blankNil ?? clip.author
                clip.publishedText = row.str("createTime").blankNil ?? clip.publishedText
                cover = row.str("coverUrl").blankNil
                break
            }
        default: break
        }
        guard let raw = raw?.blankNil, raw.utf8.count < 2 << 20,
              let body = try SwiftSoup.parseBodyFragment(raw).body() else { return nil }
        try body.select("script,style,noscript,nav,aside,footer,form,iframe,object,embed,svg,template,[hidden],[aria-hidden=true],.advertisement,.related-posts").remove()
        return (body,cover)
    }
}

extension PageAdapter {
    /// Only read JSON published for the exact item. No executable assignments,
    /// media stream addresses, app state, cookies or accounts are copied.
    func publicDetails(_ doc:Document,clip:inout Clip) throws -> (text:String,cover:String?,result:Outcome)? {
        guard let id = clip.sourceID else { return nil }
        func state(_ key:String) throws -> JSON? {
            let candidates = try doc.select("script#"+key+"[type='application/json']")
            guard candidates.size() == 1, let text = try candidates.first()?.html(), text.utf8.count <= 2 << 20 else { return nil }
            return try? JSONSerialization.jsonObject(with:Data(text.utf8)) as? JSON
        }
        switch definition?.id {
        case "bilibili":
            guard id.hasPrefix("video/"), !id.contains("?"),
                  let data = try assignment(doc,prefix:"window.__INITIAL_STATE__="),
                  let item = data["videoData"] as? JSON, item.int("state") == 0,
                  ["video/" + item.str("bvid"),"video/av" + item.str("aid")].contains(id),
                  let title = item.str("title").blankNil else { return nil }
            clip.title = title
            if let user = item["owner"] as? JSON {
                clip.author = user.str("name").blankNil ?? clip.author
                if let mid = user.int("mid"), mid > 0 {
                    clip.handle = String(mid)
                    clip.profile = "https://space.bilibili.com/\(mid)"
                }
            }
            if let seconds = item.int("pubdate"), seconds > 0 {
                clip.publishedText = ISO8601DateFormatter().string(from:Date(timeIntervalSince1970:Double(seconds)))
            }
            guard let text = item.str("desc").blankNil else { return nil }
            let image = item.str("pic")
            return (text,image.hasPrefix("https://") ? image : nil,.saved)
        case "tiktok":
            guard let json = try state("__UNIVERSAL_DATA_FOR_REHYDRATION__"),
                  let scope = json["__DEFAULT_SCOPE__"] as? JSON,
                  let video = scope["webapp.video-detail"] as? JSON, video.int("statusCode") == 0,
                  let info = video["itemInfo"] as? JSON, let item = info["itemStruct"] as? JSON,
                  item.str("id") == id, let text = item.str("desc").blankNil,
                  ["secret","privateItem","forFriend","isProhibited","takeDown"].allSatisfy({ item.int($0) == 0 })
            else { return nil }
            let user = item["author"] as? JSON
            clip.title = String(text.prefix(120))
            clip.author = user?.str("nickname").blankNil
            clip.handle = user?.str("uniqueId").blankNil
            if let handle = clip.handle, handle.wholeMatch(of:#/[A-Za-z0-9_.]{1,32}/#) != nil {
                clip.profile = "https://www.tiktok.com/@" + handle
            }
            if let seconds = item.int("createTime"), seconds > 0 {
                clip.publishedText = ISO8601DateFormatter().string(from:Date(timeIntervalSince1970:Double(seconds)))
            }
            return (text, (item["video"] as? JSON)?.str("cover").blankNil,.saved)
        case "strava":
            guard id.hasPrefix("segments/"), let json = try state("__NEXT_DATA__"),
                  let props = json["props"] as? JSON, let page = props["pageProps"] as? JSON,
                  let segment = page["segment"] as? JSON, "segments/" + segment.str("id") == id,
                  let metadata = segment["metadata"] as? JSON, let title = metadata.str("name").blankNil,
                  let location = segment["startLocation"] as? JSON, let place = location.str("displayLocation").blankNil,
                  let activity = metadata.str("activityType").blankNil else { return nil }
            clip.title = title
            return ("路段类型 · " + activity + "\n\n起点 · " + place,nil,.partial)
        default: return nil
        }
    }
}

private extension PageAdapter {
    // Parse only the data literal of a known assignment. Do not evaluate the script.
    func assignment(_ doc:Document,prefix:String) throws -> JSON? {
        for node in try doc.select("script:not([src])") {
            let script = try node.html().trimmingCharacters(in:.whitespacesAndNewlines)
            guard script.hasPrefix(prefix), script.utf8.count <= 2 << 20 else { continue }
            var payload = script.dropFirst(prefix.count)
            if payload.first == "\"" {
                if payload.last == ";" { payload = payload.dropLast() }
                guard let text = try? JSONDecoder().decode(String.self,from:Data(payload.utf8)) else { continue }
                payload = text[...]
            } else if let end = payload.range(of:"};") {
                payload = payload[..<end.upperBound].dropLast()
            }
            if let row = try? JSONSerialization.jsonObject(with:Data(payload.utf8)) as? JSON { return row }
        }
        return nil
    }

    func publicAlbum(_ doc:Document,clip:inout Clip) throws -> Element? {
        guard let id = clip.sourceID, id.hasPrefix("gallery/"),
              let row = try assignment(doc,prefix:"window.postDataJSON="),
              let key = row.str("id").blankNil, id == "gallery/" + key || id.hasSuffix("-" + key),
              row.str("privacy") == "public", row["shared_with_community"] as? Bool == true,
              row["is_ad"] as? Bool == false, row["is_mature"] as? Bool == false,
              let media = row["media"] as? [JSON], media.count <= 100,
              let body = try SwiftSoup.parseBodyFragment("").body() else { return nil }
        var kept = 0
        for item in media {
            guard item.str("type") == "image", ["image/jpeg","image/png","image/webp"].contains(item.str("mime_type")),
                  let meta = item["metadata"] as? JSON, meta["is_animated"] as? Bool == false,
                  meta["has_sound"] as? Bool == false,
                  let match = item.str("url").wholeMatch(of:#/https://i\.imgur\.com/([a-zA-Z0-9]+)\.(?:jpe?g|png|webp)/#),
                  String(match.1) == item.str("id") else { continue }
            let figure = try body.appendElement("figure")
            try figure.appendElement("img").attr("src",item.str("url"))
            for field in ["title","description"] {
                if let caption = meta.str(field).blankNil { try figure.appendElement("figcaption").text(caption) }
            }
            kept += 1
        }
        guard kept > 0 else { return nil }
        clip.title = row.str("title").blankNil ?? clip.title
        clip.author = (row["account"] as? JSON)?.str("username").blankNil ?? clip.author
        clip.publishedText = row.str("created_at").blankNil ?? clip.publishedText
        if kept < media.count { clip.warnings.append("图集仅提取可识别的静态图片与图注。") }
        return body
    }
}
