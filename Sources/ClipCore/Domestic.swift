import Foundation
import SwiftSoup
import Intake

extension PageAdapter {
    var domestic: Bool { ["小红书","酷安","小黑盒","抖音"].contains(name) }

    // The streamed community page puts both declarations directly in body.
    // Require a single pair, never use a canonical nested inside a post.
    static func ebayTopic(_ doc:Document) throws -> URL? {
        let links = try doc.select("link[rel=canonical]")
        let social = try doc.select("meta[property='og:url']")
        guard links.size() == 1, social.size() == 1,
              let link = links.first(), let meta = social.first(),
              ["head","body"].contains(link.parent()?.tagName() ?? ""),
              ["head","body"].contains(meta.parent()?.tagName() ?? ""),
              let value = link.field("href"), value == meta.field("content"),
              let url = URL(string:value), url.host == "community.ebay.com", PublicWeb.allowed(url),
              url.query == nil, url.fragment == nil, forURL(url).contentID(url)?.hasPrefix("topic/") == true else { return nil }
        return url
    }

    // Read the public game card's declared app number as data. Never open
    // the deep link or reuse the numeric game key as a forum post ID.
    static func gameShareAddress(_ doc:Document) throws -> URL? {
        guard try doc.select("link[href^='/static/game/game_detail_share/css/game-detail.css']").size() == 1,
              try doc.select("body > .game-infomation > .cn-name").size() == 1,
              try doc.select("body > .game-intro > .game-intro-content").size() == 1 else { return nil }
        var ids = Set<String>()
        for script in try doc.select("script:not([src])") {
            let data = script.data()
            guard data.utf8.count < 128 << 10 else { continue }
            for hit in data.matches(of:##/\/open_inapp\/#heybox:\/\/opengame\?appid=([1-9][0-9]{0,9})&game_type=pc['"]/##) {
                ids.insert(String(hit.1))
            }
        }
        guard ids.count == 1, let id = ids.first else { return nil }
        return URL(string:"https://api.xiaoheihe.cn/game/get_game_detail_share/?steam_appid=" + id)
    }

    static func gameShare(_ doc:Document, target:URL, clip:Clip) throws -> Clip? {
        guard let key = clip.sourceID, key.hasPrefix("game/"),
              let page = try gameShareAddress(doc), forURL(page).contentID(page) == key,
              try doc.select(".tcaptcha-transform,.login-required,.post-unavailable,[data-testid=paywall]").isEmpty(),
              try !forURL(target).blockedPage(doc,title:doc.title(),url:target) else { return nil }
        try doc.select("script,style,noscript,iframe,video,audio,object,form,template,svg,[hidden],[aria-hidden=true],.hide,.hidden").remove()
        guard let name = try doc.select("body > .game-infomation > .cn-name").first()?.text().blankNil,
              name == (try doc.title()), try doc.select(".game-intro > .game-intro-title").text() == "游戏简介",
              let body = try doc.select("body > .game-intro > .game-intro-content").first() else { return nil }
        try body.select(".pub,.advertisement,.related-games").remove()
        guard let intro = try body.text().blankNil else { return nil }
        let number = key.dropFirst("game/".count)
        var shots:[String] = []
        for image in try doc.select("body > .video-list-wrapper .video-list .video-item-wrapper img[src]") {
            guard let raw = image.field("src"), let link = URL(string:raw), PublicWeb.allowed(link),
                  ["media.st.dl.eccdnx.com","shared.akamai.steamstatic.com","shared.fastly.steamstatic.com"].contains(link.host),
                  let path = link.path.wholeMatch(of:#//(?:store_item_assets/)?steam/apps/([0-9]+)/ss_[a-zA-Z0-9._-]+\.jpg/#)
            else { continue }
            guard path.1 == number else { return nil }
            shots.append(raw)
        }
        // Require independent evidence for the app number on an imported page.
        guard !shots.isEmpty else { return nil }
        var c = clip
        c.title = name
        c.adapter = "小黑盒/game/1"
        c.canonical = page.absoluteString
        let english = try doc.select("body > .game-infomation > .en-name").first()?.text().blankNil
        c.markdown = [english == name ? nil : english, intro].compactMap { $0 }.map(Clip.sharedLiteral).joined(separator:"\n\n")
        c.bodyResult = .partial
        c.warnings = ["仅取得分享页显示的游戏简介和配图，未获取预告片、价格或评论。"]
        if let raw = try doc.select("body > .main-video-wrapper .main-video img[src]").first()?.field("src"),
           let cover = URL(string:raw), PublicWeb.allowed(cover), cover.host == "heyboxbj.max-c.com",
           cover.path.hasPrefix("/gameimg/"), ["jpg","png","webp"].contains(cover.pathExtension) {
            c.assets.append(Asset(role:.cover,order:0,source:raw))
        }
        var seen = Set<String>()
        for shot in shots where c.assets.count < 150 && seen.insert(shot).inserted {
            c.assets.append(Asset(role:.image,order:c.assets.count,source:shot))
        }
        c.coverage.stop = "游戏分享页未采集评论"
        return c
    }

    static func importedPostURL(_ html: String) throws -> URL? {
        let doc = try SwiftSoup.parse(html)
        var declared: URL?
        let declarations = try doc.select("head link[rel=canonical], head meta[property='og:url']")
        for node in declarations {
            guard let raw = node.field("href") ?? node.field("content"),
                  let url = URL(string:raw.hasPrefix("//") ? "https:" + raw : raw), url.web else { continue }
            let site = forURL(url)
            let id = site.contentID(url)
            // Quora's canonical slug names the question, not a particular answer.
            // Keep it as a URL, never as a fabricated numeric identifier.
            let question = url.host == "www.quora.com" && url.scheme == "https" &&
                url.port == nil && url.query == nil && url.fragment == nil &&
                url.path.wholeMatch(of:#//[A-Za-z0-9]+(?:-[A-Za-z0-9]+)+/#) != nil
            guard id != nil || question else { continue }
            if let first = declared {
                guard site.name == forURL(first).name, id == nil ? first == url : site.contentID(first) == id else {
                    throw Problem("文件声明了多个不同的来源，无法确定原帖。请分享目标页面或选中文字。")
                }
            } else { declared = url }
        }
        // A saved conversation without a trustworthy permalink must never
        // fall through to a generic article with remote image fetching.
        if declared == nil, try !doc.select("[id^=message-content-]").isEmpty(),
           try !doc.select("link[rel=canonical],meta[property='og:url']").isEmpty() {
            for node in try doc.select("link[rel=canonical],meta[property='og:url']") {
                if let value = node.field("href") ?? node.field("content"),
                   let target = URL(string:value), PlatformRegistry.match(target)?.id == "discord" {
                    throw Problem("无法确定这份会话中的目标消息，请分享单条消息或提供选文。")
                }
            }
        }
        if declarations.isEmpty(), let game = try gameShareAddress(doc) { return game }
        if declarations.isEmpty(), let topic = try ebayTopic(doc) { return topic }
        if declarations.isEmpty(), doc.body()?.hasClass("daily-view") == true {
            guard let url = try Publication.dailyIdentity(doc) else {
                throw Problem("无法核对知道日报的文章编号，请分享原址或选中文字。")
            }
            return url
        }
        if declarations.isEmpty(), try !doc.select(".content.all-txt").isEmpty(),
           let article = try guanchaArticle(doc) { return article.url }
        if declarations.isEmpty(), try doc.title() == "快手", try !doc.select(KuaishouWork.selector).isEmpty() {
            guard let work = try KuaishouWork(doc) else {
                throw Problem("快手分享页缺少匹配的作品编号或可见说明，请核对文件。")
            }
            return URL(string:"https://www.kuaishou.com/short-video/" + work.id)
        }
        // Older attraction pages list regional alternates instead of a canonical URL.
        // Accept one explicit English permalink corroborated by the listing ID.
        if declarations.isEmpty(), let page = try tripListing(doc) { return page }
        if declarations.isEmpty(), try doc.title().hasSuffix(" - 雪球"),
           try doc.select("head link[href]").array().contains(where: {
               guard let raw = $0.field("href"), let icon = URL(string:raw), icon.web else { return false }
               return (icon.host == "xueqiu.com" && icon.path == "/favicon.ico") ||
                   (icon.host == "assets.xueqiu.com" && icon.path == "/images/favicon.png")
           }), try !doc.select(".single-status").isEmpty() {
            guard let post = try SnowballPost(doc) else {
                throw Problem("无法核对文件中的雪球单帖，请分享目标帖子或选文。")
            }
            return URL(string:"https://xueqiu.com/" + post.key)
        }
        // Some saved album pages declare the generic site index. Use only
        // the album identifier corroborated by the visible header.
        if declared == nil, declarations.size() == 1,
           declarations.first()?.field("href") == "https://y.qq.com/n/ryqq/index.html",
           let mid = try qqAlbumIdentity(doc) {
            return URL(string:"https://y.qq.com/n/ryqq/albumDetail/" + mid)
        }
        // A saved desktop post can omit both canonical and Open Graph URLs.
        // Only accept the absolute timestamp permalink of a single Weibo post.
        if declarations.isEmpty(), try doc.title().hasSuffix("的微博 - 微博"),
           try doc.select("article").size() == 1, try doc.select("article .wbpro-feed-ogText").size() == 1 {
            let links = try doc.select("article header a[class*=head-info_time][href]")
            if links.size() == 1, let raw = links.first()?.field("href"), let post = URL(string:raw),
               PublicWeb.allowed(post), post.host == "weibo.com", post.port == nil,
               post.query == nil, post.fragment == nil,
               post.path.wholeMatch(of:#//[0-9]+/[A-Za-z0-9]+/#) != nil { return post }
        }
        return declared
    }

    /// The publisher's article declaration is not present on user columns.
    /// Use only a single dated permalink, never a related story or a tracking URL.
    static func guanchaArticle(_ doc:Document) throws -> (url:URL, stamp:String?)? {
        let scripts = try doc.select("script[type='application/ld+json']")
        guard scripts.size() == 1, let raw = scripts.first()?.data(), raw.utf8.count < 131072,
              let row = try? JSONSerialization.jsonObject(with:Data(raw.utf8)) as? JSON,
              row["@context"] as? String == "https://ziyuan.baidu.com/contexts/cambrian.jsonld",
              let address = row["@id"] as? String, let source = URL(string:address),
              source.scheme == "https", source.host == "www.guancha.cn", source.port == nil,
              source.query == nil, source.fragment == nil, PublicWeb.allowed(source),
              let parts = source.path.wholeMatch(of:#//[A-Za-z0-9_-]+/([0-9]{4}_[0-9]{2}_[0-9]{2})_[0-9]+\.shtml/#),
              try doc.select(".content.all-txt").size() == 1 else { return nil }
        let clocks = try doc.select(".time.fix > span:first-child")
        guard clocks.size() == 1, let rawDate = row["pubDate"] as? String,
              try clocks.first()?.text() == rawDate, localTime(rawDate) != nil,
              rawDate.hasPrefix(String(parts.1).replacingOccurrences(of:"_",with:"-") + " ") else {
            return (source,nil)
        }
        return (source,rawDate)
    }

    /// Fragments never reach an HTTP server. For a known public mobile post,
    /// request its equivalent article path. The original link remains the
    /// archive source and is still used for interactive WebKit capture.
    static func publicArticle(_ link:URL) -> URL? {
        guard link.scheme == "https", link.host == "m.miyoushe.com", link.web,
              link.port == nil, link.query == nil,
              let route = link.path.wholeMatch(of:#//(ys|sr)/?/#),
              let article = link.fragment?.wholeMatch(of:#//article/([1-9][0-9]{0,23})/#),
              let endpoint = URL(string:"https://www.miyoushe.com/\(route.1)/article/\(article.1)"),
              let id = forURL(link).contentID(link), forURL(endpoint).contentID(endpoint) == id else { return nil }
        return endpoint
    }

    static func pageRequest(_ link: URL) -> URL {
        let site = forURL(link)
        var parts = URLComponents(url:link,resolvingAgainstBaseURL:false)
        if link.scheme == "http", site.name != "网页" { parts?.scheme = "https" }
        // Use only the public work path for display and storage. Never
        // persist transient identifiers from a short link's Location.
        if site.definition?.id == "kuaishou", PlatformRegistry.isKuaishouShare(link),
           site.contentID(link) != nil {
            parts?.query = nil
            parts?.fragment = nil
        }
        // Public, query-free desktop permalinks also have an iOS share representation.
        if site.name == "抖音", ["www.douyin.com","douyin.com"].contains(link.host),
           link.port == nil, link.query == nil, link.path.wholeMatch(of:#//(video|note)/[0-9]+/?/#) != nil {
            parts?.host = "www.iesdouyin.com"
            parts?.path = "/share/" + link.pathComponents.dropFirst().joined(separator:"/") + "/"
        }
        return parts?.url ?? link
    }

    // Do not use an author, ads or the first item in an unrelated feed as the article.
    func postScope(_ doc: Document, id: String?) throws -> Element? {
        let selector: String
        switch name {
        case "小红书": selector = "#noteContainer, .note-view-container, .note-container, [data-note-id]"
        case "酷安": selector = "#feed-detail, .feed-detail, [data-feed-id]"
        case "小黑盒":
            let links = try doc.select(".hb-bbs-link__content")
            // Some copies place the ID on the outer post, not the content block.
            func owner(_ node: Element) -> String? {
                var cursor: Element? = node
                while let part = cursor {
                    if let value = part.field("data-link-id") { return value }
                    cursor = part.parent()
                }
                return nil
            }
            if links.size() > 1 {
                guard let id else { return nil }
                let matches = links.array().filter { owner($0) == id }
                guard matches.count == 1 else { return nil }
                return matches[0]
            }
            if let link = links.first() {
                if let id, let declared = owner(link), id != declared { return nil }
                return link
            }
            selector = "#post-static, .post-detail, [data-link-id]"
        case "抖音": selector = "[data-e2e=feed-active-video], [data-aweme-id]"
        default: return doc
        }
        let nodes = try doc.select(selector).array()
        func identifier(_ node: Element) -> String? {
            node.field("data-note-id") ?? node.field("data-feed-id") ?? node.field("data-link-id") ?? node.field("data-aweme-id")
        }
        if let id, let found = nodes.first(where:{ identifier($0) == id }) { return found }
        guard nodes.count < 2, let node = nodes.first else { return nodes.isEmpty ? doc : nil }
        if let id, let found = identifier(node), id != found { return nil }
        return node
    }

    func postBody(_ scope: Element) throws -> Element? {
        if name == "小黑盒" {
            let selector = ".post__container .post__content, .bbs-link-article-content, .hb-article, .image-text__content, .post__content"
            let candidates = try scope.select(selector).array()
            let ids = Set(candidates.map(ObjectIdentifier.init))
            // Select outer sections in document order. A single .hb-article
            // does not own adjacent introductions, figures and end paragraphs.
            let sections = candidates.filter { block in
                var parent = block.parent()
                while let node = parent, node !== scope {
                    if ids.contains(ObjectIdentifier(node)) { return false }
                    parent = node.parent()
                }
                return true
            }
            if sections.count == 1 { return sections.first }
            if sections.count > 1 {
                let owners = try scope.select(".hb-bbs-post, .hb-bbs-image-text, .post-detail").array()
                let explicit = scope.hasClass("hb-bbs-link__content") || scope.hasClass("post-detail") ||
                    scope.id() == "post-static" || scope.field("data-link-id") != nil
                guard explicit || owners.count == 1 else { return nil }
                if !owners.isEmpty {
                    // Nested recommendations / other independently rendered posts
                    // cannot be joined, even when the link wrapper is shared.
                    guard owners.count == 1, let only = owners.first, sections.allSatisfy({ part in
                        var p:Element? = part
                        while let node = p { if node === only { return true }; p = node.parent() }
                        return false
                    }) else { return nil }
                }
                let doc = try SwiftSoup.parseBodyFragment("")
                guard let root = doc.body() else { return nil }
                // Keep the source tree intact for the loading/collapse guards and gallery.
                for section in sections { try root.appendChild(section.copy(parent:nil)) }
                return root
            }
        }
        // A specific descendant takes priority over its surrounding title, controls and comments.
        for selector in body.components(separatedBy:", ") {
            let candidates = try scope.select(selector)
            if candidates.size() > 1 { return nil }
            if let root = candidates.first() { return root }
        }
        let articles = try scope.select("article")
        return articles.size() == 1 && name != "抖音" ? articles.first() : nil
    }

    func readHeader(_ scope: Element, into c: inout Clip, base: URL?) throws {
        func get(_ selector: String, _ attr: String? = nil) -> String? {
            guard let node = try? scope.select(selector).first() else { return nil }
            if let attr { return node.field(attr) }
            return try? node.text().blankNil
        }
        var author: String?, profile: String?, stamp: String?, title: String?
        switch name {
        case "小红书":
            title = get("#detail-title, .content-container .title, .note-content .title, .note-title")
            author = get(".author-container .author-username, .author-wrapper .username, .author-container .username, .author .username, .note-author .name")
            profile = get(".author-wrapper a[href*='/user/profile/'], .author-container a[href*='/user/profile/'], .note-author a","href")
            stamp = get(".publish-time-text, .bottom-container .date, .note-content .date, .note-time")
        case "酷安":
            title = get(".message-title, .feed-title, .feed-article-title")
            author = get(".feed-user-name, .feed-user .name, .feed-head .username, .feed-author")
            profile = get("a.feed-user-name, .feed-user a[href*='/u/'], a.feed-author","href")
            stamp = get(".feed-time, .feed-dateline, .feed-head time")
            // The mobile share header puts the device model in a nested span.
            // Keep only the author's own timestamp, including relative wording.
            let lines = try scope.select(".common-userinfo-group .username-item > p").array()
            if let first = lines.first { author = try first.text().blankNil ?? author }
            if lines.count > 1 { stamp = lines[1].ownText().blankNil ?? stamp }
            if title == nil, let author, let raw = get(".feed-message p"),
               c.title.hasSuffix("来自 " + author + " - 酷安") {
                if let headline = raw.firstMatch(of:#/^【([^】]{1,180})】/#) {
                    title = String(headline.1)
                } else {
                    title = String(raw.prefix(80))
                }
            }
        case "小黑盒":
            title = get(".link-section-title .section-title__content, .bbs-link-section-title-text, .post-title, .article-title, #post-static h1, article h1")
            author = get(".link-section-user .link-user__username, .bbs-link-section-author-name, .post-author .name, .article-author .name, .user-info .username, .author-name")
            profile = get(".link-section-user a.link-user__user-wrapper[href*='/user/'], .bbs-link-section-author a, .post-author a, .article-author a, .user-info a[href*='/user/']","href")
            let clock = ".link-section-user .link-data__time"
            stamp = get(clock + "[datetime]","datetime") ?? get(clock)
                ?? get(".link-section-link-data .link-data__time, .bbs-link-section-author-row2, .post-time, .article-time, .post-info time")
            if let value = get(clock,"data-published-at") ?? get(clock,"title"), let exact = Self.localTime(value) {
                if stamp?.hasPrefix("编辑于") == true || stamp?.hasPrefix("修改于") == true {
                    c.modified = c.modified ?? exact
                } else {
                    c.published = exact
                }
            }
        case "抖音":
            title = get(".message-con__content__title")
            author = get("[data-e2e=video-author-name], [data-e2e=video-author], .message-con .author__name")
            profile = get("a[data-e2e=video-author-name], [data-e2e=video-author] a, .message-con .author a","href")
            stamp = get("[data-e2e=video-publish-time], .message-time")
        default: return
        }
        c.title = title ?? c.title
        c.author = author ?? c.author
        if let raw = profile ?? c.profile, let url = URL(string:raw,relativeTo:base)?.absoluteURL,
           url.web, Self.forURL(url).name == name {
            c.profile = url.absoluteString
            if let pair = url.path.firstMatch(of:#//(?:user/profile|user|u)/([a-zA-Z0-9_-]+)(?:/|$)/#) {
                c.handle = c.handle ?? String(pair.1)
            }
        }
        c.handle = get("[data-author-id]","data-author-id") ?? c.handle
        let raw = name == "小黑盒" ? stamp : get("time[datetime]","datetime") ?? stamp ?? get(".publish-time")
        if let raw, raw.hasPrefix("编辑于") || raw.hasPrefix("修改于") {
            c.modifiedText = raw
            c.modified = c.modified ?? Self.localTime(raw)
        } else {
            c.publishedText = c.publishedText ?? raw
        }
    }

    // Keep relative times as displayed. Never supply an absent year or clock time.
    static func localTime(_ text: String?) -> Date? {
        guard let match = text?.firstMatch(of:#/^(?:发布于|发布时间[：:]?|编辑于|修改于)?\s*(\d{4})[-年/.](\d{1,2})[-月/.](\d{1,2})日?\s+(\d{1,2}):(\d{2})(?::(\d{2}))?(?:\s+[\p{Han}]+)?$/#),
              let y = Int(match.1), let m = Int(match.2), let d = Int(match.3),
              let h = Int(match.4), let min = Int(match.5) else { return nil }
        var cal = Calendar(identifier:.gregorian)
        cal.timeZone = TimeZone(secondsFromGMT:8 * 3600)!
        let parts = DateComponents(year:y,month:m,day:d,hour:h,minute:min,second:match.6.flatMap { Int($0) } ?? 0)
        return parts.isValidDate(in:cal) ? cal.date(from:parts) : nil
    }

    var gallery: String {
        switch name {
        case "小红书": return ".image-gallery-container .note-image-container img, .image-gallery-container img.live-img, .note-slider .swiper-slide img, .media-container .swiper-slide img, #noteContainer .swiper-slide img, .note-container .swiper-slide img, .note-image-list img"
        case "酷安": return ".message-image-group img.message-image, .feed-pics img, .feed-images img, .feed-detail .image-list img, .feed-image-list img"
        case "小黑盒": return ".header-image__item-image img, .bbs-link-img-slider-slide img, .post-images img, .post-detail .image-list img, .article-images img, #post-static figure img"
        default: return ".gallery-container .aweme-share-swiper-item img, [data-e2e=video-image] img, [data-e2e=feed-active-video] .swiper-slide img"
        }
    }

    /// A share caption may supply an editable title. It is never a retrieved body.
    func applyShareText(_ text: String, to c: inout Clip) {
        guard definition != nil, c.markdown.isEmpty, let original = c.original, Inbox.links(text) == [original],
              let prefix = text.components(separatedBy:original).first?.blankNil, prefix.count <= 1500 else { return }
        guard prefix.unicodeScalars.contains(where:CharacterSet.alphanumerics.contains) else { return }
        let shortVideo = definition?.id == "kuaishou" && URL(string:original)?.host == "v.kuaishou.com"
        if !domestic, let url = URL(string:original), c.title != url.host && c.title != name {
            // The failed response can be labelled with the confirmed redirect
            // host. Never overwrite a real title or describe a link as a video file.
            guard shortVideo, c.bodyResult == .failed,
                  let raw = c.canonical, let target = URL(string:raw), target.host == c.title,
                  PlatformRegistry.isKuaishouShare(target),
                  let id = c.sourceID, contentID(target) == id else { return }
        }
        var title: String? = prefix, byline: String?
        if shortVideo {
            let stripped = prefix.trimmingCharacters(in:CharacterSet(charactersIn:"\"“” ").union(.whitespacesAndNewlines))
            guard !["复制此消息","打开快手","打开【快手】","点击链接"].contains(where:stripped.hasPrefix) else { return }
            title = stripped.blankNil
        }
        if name == "小红书", let match = prefix.firstMatch(of:#/【(.+?) - ([^|】]+) \| 小红书[^】]*】/#) {
            title = String(match.1).blankNil
            byline = String(match.2).blankNil
        } else if name == "抖音", let match = prefix.firstMatch(of:#/【([^】]+)的作品】\s*(.*)/#) {
            title = String(match.2).blankNil
            byline = String(match.1).blankNil
        }
        guard let label = title?.split(whereSeparator:\.isNewline).first else { return }
        c.title = String(label.prefix(100))
        c.author = c.author ?? byline
        c.provenance = "分享附文"
        c.warnings.append("标题或作者来自分享附文，原文仍未取得。")
    }
}

extension Element {
    /// A "Save Page As" companion folder is not a relative path on the
    /// original site. A published display candidate can still survive in srcset.
    func archivedPictureSource(page:URL?) -> String? {
        guard let raw = pictureSource else { return nil }
        let path = (raw.removingPercentEncoding ?? raw).replacingOccurrences(of:"\\",with:"/")
        guard !path.hasPrefix("/"), URL(string:raw)?.scheme == nil,
              path.split(separator:"/").dropLast().contains(where:{ $0.hasSuffix("_files") }) else { return raw }
        guard PlatformRegistry.match(page)?.id == "behance",
              let set = field("srcset"), set.utf8.count <= 16384 else { return nil }
        for entry in set.split(separator:",") {
            let parts = entry.split(whereSeparator:\.isWhitespace)
            guard parts.count == 2, parts[1].wholeMatch(of:#/[1-9][0-9]{0,4}w/#) != nil,
                  let url = URL(string:String(parts[0])), PublicWeb.allowed(url), url.port == nil,
                  url.host == "mir-s3-cdn-cf.behance.net", url.path.hasPrefix("/project_modules/") else { continue }
            return url.absoluteString
        }
        return nil
    }

    var pictureSource: String? {
        field("data-original") ?? field("data-src") ?? field("data-lazy-src") ?? field("lz_src") ?? field("src")
    }
}
