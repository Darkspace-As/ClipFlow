import Foundation
import SwiftSoup
import Intake

public enum Support: String, Codable {
    case verified = "已验证", partial = "部分支持", permission = "需授权", unavailable = "未支持", broken = "暂时失效"
}
public protocol SourceAdapter {
    var name: String { get }
    var version: String { get }
    var abilities: [String:Support] { get }
    func parse(html: String, url: URL?, original: String?, mode: CommentMode, limit: Int) async throws -> Clip
}

struct PageAdapter: SourceAdapter {
    let definition: PlatformDefinition?
    var largeRedImages = false
    var name: String { definition?.name ?? "网页" }
    var idPattern: String { definition?.pathPattern ?? "" }
    var body: String { definition?.selectors.blankNil ?? "article, main, [role=main]" }
    var comment: String {
        switch name {
        case "小红书": return ".comment-item, .reply-container [data-reply-id], .sub-comment-item"
        case "酷安": return ".reply-item, .feed-reply, .hot-reply-item, .feed-hot-reply [data-reply-id], .reply-list [data-reply-id], .sub-reply-item"
        case "小黑盒": return ".link-comment__comment-item, .comment-children-item, .comment-item, .sub-comment-item, .reply-item"
        case "抖音": return "[data-e2e=comment-item]"
        case "YouTube": return "ytd-comment-view-model[data-id]"
        case "X": return "article[data-comment-id]"
        case "Instagram": return "li[data-comment-id]"
        case "Facebook": return "[role=article][data-comment-id]"
        default: return "[itemprop=comment][id]"
        }
    }
    var broad: Bool { definition != nil && !domestic && !["X","Instagram","YouTube","Facebook"].contains(name) }
    var version: String {
        switch name {
        case "小黑盒": return "dom/2.9"
        case "小红书", "酷安": return "dom/2.7"
        case "喜马拉雅": return "rss/1"
        case "网易新闻", "腾讯视频", "QQ音乐", "Vimeo", "Wikipedia": return "breadth/1.1"
        case "腾讯新闻", "Reddit": return "breadth/1.2"
        case "Chiphell", "雪球", "Trakt": return "breadth/1.3"
        case "Yelp", "eBay", "观察者网": return "breadth/1.4"
        case "Dribbble", "CodePen": return "breadth/1.5"
        case "百度知道": return "breadth/1.6"
        case "米游社": return "breadth/1.6"
        case "快手": return "breadth/1.6"
        case "Steam Community","GitLab","大众点评","美团","马蜂窝","芒果TV","DeviantArt","Pinterest": return "product/2"
        case "AllTrails": return "breadth/1.5"
        case "TikTok", "Behance", "Discord": return "breadth/1.1"
        default: return broad ? "breadth/1" : domestic ? "dom/2.3" : "dom/1.2"
        }
    }
    var abilities: [String:Support] {
        ["正文":.partial, "元数据":.partial, "图片":.partial, "视频文件":.unavailable,
         "评论":.partial, "回复":.partial, "分页":supportsCommentPages ? .partial : .unavailable, "授权":.permission,
         "导出":.partial, "保留":.partial]
    }
    static let web = Self(definition:nil)
    static func forURL(_ url: URL?) -> Self { Self(definition:PlatformRegistry.match(url)) }

    func contentID(_ url: URL) -> String? {
        guard let definition, PlatformRegistry.match(url)?.id == definition.id else { return nil }
        if let publication = Publication(url) { return publication.id }
        let host = url.host?.lowercased() ?? ""
        let items = URLComponents(url:url,resolvingAgainstBaseURL:false)?.queryItems ?? []
        func digits(_ key:String) -> String? {
            let matches = items.filter { $0.name == key }
            guard matches.count == 1, let value = matches.first?.value,
                  value.wholeMatch(of:#/[0-9]{1,30}/#) != nil else { return nil }
            return value
        }
        switch definition.id {
        case "heybox" where host == "api.xiaoheihe.cn" && url.path == "/game/get_game_detail_share":
            guard let id = digits("steam_appid"), id.first != "0", id.count <= 10,
                  !items.contains(where:{ $0.name == "link_id" }) else { return nil }
            return "game/" + id
        case "kuaishou" where PlatformRegistry.isKuaishouShare(url):
            return definition.acceptsNetwork(url) ? url.lastPathComponent : nil
        case "miyoushe" where host == "m.miyoushe.com":
            if let app = url.path.wholeMatch(of:#//([a-z]{1,12})/?/#),
               let post = url.fragment?.wholeMatch(of:#//article/([0-9]{1,24})(?:\?[^#]*)?/#) {
                return "\(app.1)/article/\(post.1)"
            }
        case "kuaishou" where host == "ir.kuaishou.com":
            guard let path = url.path.wholeMatch(of:#//(?:(?:zh-hans|zh-hant)/)?news-releases/news-release-details(?:-[0-9]+|/[a-zA-Z0-9-]{1,220})/?/#) else { return nil }
            return "news/" + path.0.trimmingCharacters(in:CharacterSet(charactersIn:"/"))
        case "chiphell" where url.path.hasPrefix("/article-"):
            // A review can span multiple pages. Never merge page two into page one.
            return url.path.wholeMatch(of:#//article-([0-9]+)-([1-9][0-9]*)\.html/#).map { "review/" + $0.1 + "/" + $0.2 }
        case "alltrails" where url.path.hasPrefix("/blog/"):
            return url.path.wholeMatch(of:#//blog/([a-zA-Z0-9-]{1,200})/?/#).map { "blog/" + $0.1 }
        case "kuaishou" where host == "www.kuaishou.com" && url.path.hasPrefix("/help/feedback/"):
            return url.path.wholeMatch(of:#//help/feedback/([0-9]+)/#).map { "guide/" + $0.1 }
        case "xueqiu" where host == "stockn.xueqiu.com":
            return url.path.wholeMatch(of:#//[A-Z0-9]+/[0-9]+\.pdf/#).map { "document" + $0.0 }
        case "ebay" where host == "community.ebay.com":
            // Topics use a different namespace from listings. A slug may change.
            return url.path.wholeMatch(of:#//forum/[a-zA-Z0-9-]+-[0-9]+/topic/[a-zA-Z0-9-]+-([1-9][0-9]{0,17})/?/#).map { "topic/" + $0.1 }
        case "trakt" where host == "forums.trakt.tv":
            return url.path.wholeMatch(of:#//t/[^/]+/([0-9]+)/#).map { "forum/" + $0.1 }
        case "trakt" where !["trakt.tv","www.trakt.tv","app.trakt.tv","og.trakt.tv"].contains(host): return nil
        case "wechat" where url.path == "/s":
            let account = items.filter { $0.name == "__biz" }
            guard account.count == 1, let key = account[0].value,
                  key.wholeMatch(of:#/[A-Za-z0-9_+-]{4,100}={0,2}/#) != nil,
                  let mid = digits("mid"), let index = digits("idx") else { return nil }
            return "article/\(key)/\(mid)/\(index)"
        case "toutiao" where host == "baike.toutiao.com":
            return url.path.wholeMatch(of:#//detail/[0-9]+/[0-9]+/[0-9]+/#).map { String($0.output.dropFirst()) }
        case "lofter" where host == "www.lofter.com" && url.path == "/selection":
            return digits("id").map { "selection/" + $0 }
        case "qqmusic" where (host == "i.y.qq.com" && url.path == "/n2/m/share/details/album.html") ||
                             (host == "i2.y.qq.com" && url.path == "/n3/other/pages/details/album.html"):
            let albums = items.filter { $0.name == "albummid" }
            guard albums.count == 1, let album = albums.first?.value,
                  album.wholeMatch(of:#/[a-zA-Z0-9]{14}/#) != nil else { return nil }
            return "albumDetail/" + album
        case "qqmusic" where host == "y.qq.com" && url.path.hasPrefix("/n/yqq/album/"):
            return url.path.wholeMatch(of:#//n/yqq/album/([a-zA-Z0-9]{14})\.html/#).map { "albumDetail/" + $0.1 }
        case "tencent-news" where host == "news.qq.com" && url.path.hasPrefix("/a/"):
            // A date is not a content ID. Legacy URLs use /a/YYYYMMDD/NNNNNN.htm.
            if let m = url.path.wholeMatch(of:#//a/([0-9]{8})/([0-9]{1,16})\.html?/#) {
                return "legacy/\(m.1)/\(m.2)"
            }
            if url.pathComponents.count > 3 { return nil }
            return url.path.wholeMatch(of:#//a/([A-Za-z0-9]{9,40})/?/#).map { String($0.1) }
        case "tencent-news" where url.path.hasPrefix("/omn/"):
            // The first component of a legacy /omn/YYYYMMDD/article.html
            // permalink is shared by every article that day.
            if let legacy = url.path.wholeMatch(of:#//omn/([0-9]{8})/([A-Za-z0-9]{9,40})\.html/#) {
                guard legacy.2.hasPrefix(legacy.1) else { return nil }
                return String(legacy.2)
            }
            return url.path.wholeMatch(of:#//omn/([A-Za-z0-9]{9,40})/?/#).map { String($0.1) }
        case "tencent-video" where host == "m.v.qq.com" && url.path == "/x/m/play":
            let videos = items.filter { $0.name == "vid" }
            guard videos.count == 1, let vid = videos.first?.value,
                  vid.wholeMatch(of:#/[a-zA-Z0-9]{11}/#) != nil else { return nil }
            return vid
        case "guancha" where host == "trade.guancha.cn":
            return url.path.wholeMatch(of:#//content/([1-9][0-9]{0,17})\.html/#).map { "trade/" + $0.1 }
        case "guancha" where host == "user.guancha.cn":
            if url.path == "/main/content" { return digits("id").map { "column/" + $0 } }
            guard !items.contains(where:{ $0.name == "id" }) else { return nil }
            return url.path.wholeMatch(of:#//main/content/id/([1-9][0-9]{0,17})/?/#).map { "column/" + $0.1 }
        case "guancha" where host == "www.guancha.cn" && url.path.contains(".shtml"):
            if let page = url.path.wholeMatch(of:#//[a-zA-Z0-9_-]+/[0-9]{4}_[0-9]{2}_[0-9]{2}_([0-9]+)_(?:s|[0-9]+)\.shtml/#) {
                return String(page.1)
            }
            return url.path.firstMatch(of:#/_([0-9]+)\.shtml$/#).map { String($0.1) }
        case "nga" where host == "nga.178.com" && url.path.hasPrefix("/misc/event/"):
            return url.path.wholeMatch(of:#//misc/event/([0-9]{6,8}[A-Za-z][a-zA-Z0-9_-]{0,48})/(?:index\.html)?/#)
                .map { "event/" + $0.1 }
        case "nga" where url.path == "/read.php": return digits("tid")
        case "chiphell" where url.path == "/forum.php":
            guard items.filter({ $0.name == "mod" }).map(\.value) == ["viewthread"],
                  items.filter({ $0.name == "page" }).allSatisfy({ $0.value == "1" }),
                  !items.contains(where:{ ["pid","authorid"].contains($0.name) }) else { return nil }
            return digits("tid")
        case "twitch" where host == "clips.twitch.tv" && url.pathComponents.count == 2 && url.path != "/embed":
            return "clip/" + url.lastPathComponent
        case "google-maps":
            let places = items.filter { $0.name == "query_place_id" }
            guard places.count == 1, let place = places.first?.value,
                  place.wholeMatch(of:#/[A-Za-z0-9_-]{5,256}/#) != nil,
                  url.path == "/maps/search" else { return nil }
            return "place/" + place
        case "weibo" where ["weibo.com","www.weibo.com"].contains(host) && url.path == "/ttarticle/p/show":
            return digits("id").map { "article/" + $0 }
        case "weibo" where host == "m.weibo.cn" && url.path == "/status": return digits("id")
        case "sohu-video" where host == "tv.sohu.com" && url.path.hasSuffix(".shtml"):
            return url.path.wholeMatch(of:#//[0-9]{8}/n([1-9][0-9]{5,14})\.shtml/#).map { "legacy/" + $0.1 }
        case "hackernews" where url.path == "/item": return digits("id")
        case "gitlab" where host == "gitlab.com" && url.path.contains("/-/work_items/"):
            guard let item = url.path.wholeMatch(of:#//([a-zA-Z0-9_.-]+/[a-zA-Z0-9_.-]+)/-/work_items/([1-9][0-9]{0,12})/?/#) else { return nil }
            return "\(item.1)/-/issues/\(item.2)"
        case "steam" where url.path.hasPrefix("/sharedfiles/filedetails"): return digits("id")
        case "mafengwo" where host == "m.mafengwo.cn" && url.path == "/gl/catalog/index":
            guard let book = digits("id"), let chapter = digits("catalog_id") else { return nil }
            return "guide/" + book + "/" + chapter
        case "fliggy" where host == "wiki.fliggy.com" && url.path == "/detail": return digits("id").map { "wiki/" + $0 }
        case "netease-music" where ["/song","/album","/playlist","/program"].contains(url.path):
            return digits("id").map { url.path + "/" + $0 }
        case "apple-podcasts" where items.contains(where:{ $0.name == "i" }): return digits("i").map { "episode/" + $0 }
        case "reddit" where host == "redd.it": return url.path.wholeMatch(of:#//[a-zA-Z0-9]+/#).map { String($0.output.dropFirst()) }
        case "caixin" where host.hasSuffix(".blog.caixin.com"):
            guard let article = url.path.wholeMatch(of:#//archives/([0-9]{1,16})/?/#) else { return nil }
            return host + "/archives/" + article.1
        case "telegram" where !definition.acceptsNetwork(url): return nil
        case "youtube" where !host.hasSuffix("youtu.be") && url.pathComponents.count == 2 && url.path != "/watch": return nil
        case "bilibili" where url.path.hasPrefix("/video/") && items.contains(where:{ $0.name == "p" }):
            return digits("p").map { url.path + "?p=" + $0 }
        default: break
        }
        if name == "小黑盒", items.contains(where:{ $0.name == "link_id" }) {
            let ids = items.filter { $0.name == "link_id" }
            guard ids.count == 1, let id = ids.first?.value,
                  id.wholeMatch(of:#/(?:[0-9]+|[a-fA-F0-9]{12})/#) != nil else { return nil }
            return id
        }
        if name == "YouTube", url.path == "/watch", items.filter({ $0.name == "v" }).count == 1,
           let id = URLComponents(url:url,resolvingAgainstBaseURL:false)?.queryItems?.first(where:{$0.name == "v"})?.value,
           id.wholeMatch(of: #/[\w-]{11}/#) != nil { return id }
        guard !idPattern.isEmpty, let regex = try? NSRegularExpression(pattern:idPattern),
              let match = regex.firstMatch(in:url.path,range:NSRange(url.path.startIndex...,in:url.path)),
              let range = Range(match.range(at:1),in:url.path) else { return nil }
        let id = String(url.path[range])
        guard id.utf8.count <= 512, !id.isEmpty else { return nil }
        // Paths repeat across independently hosted communities and language editions.
        if ["bandcamp","mastodon","wordpress","blogger","substack","itch","wikipedia","fandom","douban","amazon","smzdm","lofter"].contains(definition.id) {
            return host + "/" + id
        }
        return id
    }

    func parse(html: String, url: URL?, original: String?, mode: CommentMode, limit: Int) async throws -> Clip {
        let doc = try SwiftSoup.parse(html,url?.absoluteString ?? "")
        let md = MarkdownDOM(base:url)
        func get(_ css:String, _ attr:String? = nil, _ root:Element? = nil) -> String? {
            guard let node = try? (root ?? doc).select(css).first() else { return nil }
            let value = try? attr.map { try node.attr($0) } ?? node.text()
            return value?.blankNil
        }
        func meta(_ key:String) -> String? { get("meta[property='\(key)'],meta[name='\(key)']","content") }
        var c = Clip()
        c.platform = name
        c.platformID = definition?.id
        c.sourceKind = definition?.category(url)
        c.adapter = name + "/" + version
        c.original = original
        c.canonical = url?.absoluteString
        if let canonical = md.resolve(get("link[rel=canonical]","href")), let parsed = URL(string:canonical),
           parsed.host == url?.host, parsed.path != "/" || url?.path == "/",
           definition == nil || (url.flatMap(contentID) == contentID(parsed) && (contentID(parsed) != nil || url?.path == parsed.path)),
           url?.query == nil || url?.query == parsed.query { c.canonical = canonical }
        c.sourceID = url.flatMap(contentID) ?? original.flatMap { URL(string:$0) }.flatMap(contentID)
        if definition?.id == "kuaishou", let url, PlatformRegistry.isKuaishouShare(url), c.sourceID != nil {
            c.canonical = Self.pageRequest(url).absoluteString
        }
        if name == "抖音", let url, original != url.absoluteString, url.host == "www.iesdouyin.com",
           url.path.hasPrefix("/share/"), c.sourceID != nil {
            // The redirect adds per-request tracking. The public share path works by itself.
            c.canonical = "https://www.iesdouyin.com" + url.path + (url.path.hasSuffix("/") ? "" : "/")
        }
        if name == "小黑盒", c.sourceKind != "游戏", let url, let id = c.sourceID {
            for node in try doc.select("head meta[property='og:url'],head link[rel=canonical]") {
                guard let raw = node.field("content") ?? node.field("href"),
                      let target = URL(string:raw,relativeTo:url)?.absoluteURL, target.web,
                      let declared = contentID(target) else { continue }
                if declared != id {
                    c.title = name
                    c.bodyResult = .failed
                    c.warnings = ["页面与分享的帖子编号不一致，请打开原帖重新分享。"]
                    return c
                }
            }
        }
        if name == "小黑盒", c.sourceKind == "游戏", let url {
            if let card = try Self.gameShare(doc,target:url,clip:c) { return card }
            c.bodyResult = .failed
            c.warnings = ["未能核对游戏编号或简介，请打开游戏分享原页。"]
            return c
        }
        let structured = mode == .authorized || mode == .first
        var red: RedNote?
        if name == "小红书", let id = c.sourceID, let url, contentID(url) == id {
            if original != url.absoluteString, let host = url.host?.lowercased(),
               host == "www.xiaohongshu.com" || host == "xiaohongshu.com" {
                // Do not persist per-redirect identity and access parameters.
                c.canonical = "https://" + host + url.path
            }
            red = RedNote(doc,id:id,source:c.canonical,includeComments:structured,preferLarge:largeRedImages)
        }
        var douyin: DouyinShare?
        if name == "抖音", let id = c.sourceID, let source = c.canonical.flatMap({ URL(string:$0) }) {
            douyin = DouyinShare(doc,url:source,id:id,includeComments:structured)
        }
        let schema = try StructuredPost(doc,source:url)
        if name == "小黑盒", ["0","false"].contains(schema.data.str("isAccessibleForFree").lowercased()) {
            c.title = name
            c.bodyResult = .failed
            c.warnings = ["此帖标注访问限制，请分享有权保存的可见内容。"]
            return c
        }
        var fragment:Element?
        var artwork:String?
        c.title = meta("og:title") ?? meta("twitter:title") ?? get("h1") ?? get("title") ?? url?.host ?? "网页摘存"
        if broad {
            let restricted = ["false","0"].contains(schema.data.str("isAccessibleForFree").lowercased())
            if definition?.id == "kuaishou", let issue = get(".error-content"),
               ["作品未找到","作品已删除","作品不可见"].contains(issue) {
                c.title = url?.host ?? name
                c.bodyResult = .failed
                c.warnings = ["快手提示“" + issue + "”。已保留来源，可从可访问的原页分享文字或截图。"]
                return c
            }
            if definition?.id == "tencent-news", url?.host == "view.inews.qq.com",
               get("div[class*=not-found_notFoundText]") == "页面不存在" {
                c.title = url?.host ?? name
                c.bodyResult = .failed
                c.warnings = ["腾讯新闻提示页面不存在，已保留链接。请核对原文地址或补充已保存的网页。"]
                return c
            }
            if try blockedPage(doc,title:get("title") ?? c.title,url:url) {
                var failure = c
                failure.title = url?.host ?? name
                failure.bodyResult = .failed
                failure.warnings = ["页面需要登录、验证或已不可用。可分享可见文字或截图。"]
                return failure
            }
            if definition?.id == "reddit", let url, let community = Self.redditCommunity(url) {
                for node in try doc.select("head link[rel=canonical], head meta[property='og:url']") {
                    if let raw = node.field("content") ?? node.field("href"),
                       let declared = URL(string:raw,relativeTo:url)?.absoluteURL,
                       let declaredCommunity = Self.redditCommunity(declared), declaredCommunity != community {
                        c.title = name
                        c.bodyResult = .failed
                        c.warnings = ["页面声明了另一社区，请确认原帖。"]
                        return c
                    }
                }
            }
            if let site = definition?.id, (definition?.number ?? 0) > 120 || ["xueqiu","chiphell","kuaishou","alltrails","behance","codepen","discord","netease-news","guancha","tencent-news","zhidao","dribbble","miyoushe","wikipedia","reddit","yelp","ebay","trakt","mafengwo","mgtv","gitlab","meituan","dianping","pinterest","deviantart","flickr"].contains(site),
               let url, let key = contentID(url) {
                // Do not attribute a landing page or another work's metadata to
                // the original URL when a user supplies a saved HTML file.
                // Pinterest sometimes streams the canonical metadata after the head.
                let declarations = site == "pinterest" ? "meta[property='og:url'], link[rel=canonical]" :
                    "head meta[property='og:url'], head link[rel=canonical]"
                for node in try doc.select(declarations) {
                    guard let raw = node.field("content") ?? node.field("href"),
                          let declared = URL(string:raw,relativeTo:url)?.absoluteURL, declared.web,
                          contentID(declared) == key else {
                        c.title = url.host ?? name
                        c.bodyResult = .failed
                        c.canonical = url.absoluteString
                        c.warnings = ["页面声明的作品与原址不一致，请核对链接或重新分享目标页。"]
                        return c
                    }
                }
            }
            if let url, url.host == "community.ebay.com", url.path.contains("/topic/") {
                // A thread also contains answer cards and a marketplace header.
                // Use the public, URL-bound DiscussionForumPosting, never hidden
                // fragments from the streamed UI or a reply's article element.
                guard !restricted, let id = c.sourceID, id.hasPrefix("topic/"),
                      let canonical = try Self.ebayTopic(doc), contentID(canonical) == id,
                      schema.data.str("@type") == "DiscussionForumPosting",
                      schema.data.str("url") == canonical.absoluteString,
                      schema.data.str("headline").blankNil != nil,
                      let post = schema.data.str("text").blankNil else {
                    c.title = name
                    c.bodyResult = .failed
                    c.warnings = ["未能核实社区话题和首帖，请分享已打开的讨论。"]
                    return c
                }
                c.markdown = post.replacingOccurrences(of:"<",with:"&lt;")
                c.bodyResult = .saved
            }
            if let url, let article = Publication(url) {
                guard !restricted, article.id == c.sourceID, let content = try article.read(doc) else {
                    c.title = name
                    c.bodyResult = .failed
                    c.warnings = ["未能确认作品身份或可见正文，请分享原页或选中文字。"]
                    return c
                }
                if let cover = content.cover { _ = md.add(cover,.cover,nil) }
                c.markdown = try content.blocks.map { try md.render($0) }
                    .joined(separator:"\n\n").trimmingCharacters(in:.whitespacesAndNewlines)
                guard !c.markdown.isEmpty else {
                    c.bodyResult = .failed
                    c.warnings = ["正文尚未加载，请打开原文后再试。"]
                    return c
                }
                c.title = content.title
                c.author = content.author
                c.publishedText = content.stamp
                c.published = date(content.stamp)
                c.bodyResult = content.partial ? .partial : .saved
                c.assets = md.assets
                c.coverage.mode = mode
                c.coverage.limit = limit
                if mode != .none { c.coverage.stop = "未采集文章或节目评论" }
                if content.partial { c.warnings = ["仅收录节目简介和附带的作品链接，未获取音频、转录或代码。"] }
                return c
            }
            if url?.host == "roadmap.trakt.tv", url?.path.hasPrefix("/changelog") == true {
                c.bodyResult = .failed
                c.warnings = ["请分享单篇 Trakt 更新文章的公开链接。"]
                return c
            }
            if definition?.id == "zhidao", url?.path == "/daily/view" || doc.body()?.hasClass("daily-view") == true {
                c.bodyResult = .failed
                c.warnings = ["知道日报缺少唯一的公开文章编号，请核对原址。"]
                return c
            }
            if definition?.id == "zhidao", let key = c.sourceID, key.contains("/answer/"),
               let answer = key.split(separator:"/").last, try doc.select("#target-content-\(answer)").size() != 1 {
                c.title = name
                c.bodyResult = .failed
                c.warnings = ["未找到唯一的指定回答，请打开该回答后分享可见文字。"]
                return c
            }
            if definition?.id == "kuaishou", try !doc.select(KuaishouWork.selector).isEmpty() {
                guard !restricted, let work = try KuaishouWork(doc,sourceID:c.sourceID), work.id == c.sourceID else {
                    c.title = url?.host ?? name
                    c.bodyResult = .failed
                    c.warnings = ["作品编号与可见说明无法核对，请重新分享单条作品。"]
                    return c
                }
                c.title = String(work.caption.prefix(100))
                c.author = work.author
                c.published = work.date
                c.publishedText = work.date.map { ISO8601DateFormatter().string(from:$0) }
                c.markdown = Clip.sharedLiteral(work.caption)
                c.bodyResult = .partial
                _ = md.add(work.cover,.cover,nil)
                _ = md.add(c.canonical,.video,nil)
                c.assets = md.assets
                c.coverage.mode = mode
                c.coverage.limit = limit
                if mode != .none { c.coverage.stop = "分享页未提供可核实的评论" }
                c.warnings = ["仅保存作品说明与来源，未下载视频。标题取自说明。" + (work.date == nil ? "" : "时间取自作品时间戳。")]
                return c
            }
            if definition?.id == "tencent-video", let url, url.host == "m.v.qq.com", url.path == "/x/m/play" {
                guard !restricted, try mobileTencent(doc,url:url,clip:&c), let id = c.sourceID else {
                    c.title = url.host ?? name
                    c.bodyResult = .failed
                    c.warnings = ["无法确认分享中的视频，请从已打开的作品页分享。"]
                    return c
                }
                if let raw = get("head meta[itemprop=image]","content"), let resolved = md.resolve(raw),
                   let cover = URL(string:resolved), cover.scheme == "https", cover.host == "puui.qpic.cn",
                   cover.port == nil, cover.path.hasPrefix("/vpic_cover/" + id + "/") {
                    _ = md.add(resolved,.cover,nil)
                }
                _ = md.add(c.canonical,.video,nil)
                c.assets = md.assets
                c.coverage.mode = mode
                c.coverage.limit = limit
                if mode != .none { c.coverage.stop = "分享页未提供评论" }
                return c
            }
            if definition?.id == "alltrails", let url, url.path.contains("/widget/trail/") {
                if !restricted, try PublicTrailWidget.apply(doc,to:&c,mode:mode,limit:limit) { return c }
                c.title = url.host ?? name
                c.bodyResult = .failed
                c.warnings = ["无法核实嵌入页中的公开路线，请核对链接或导入有权保存的路线文件。"]
                return c
            }
            if definition?.id == "discord" {
                // A user-provided conversation may include multiple messages and
                // unrelated previews. Only keep the one the link points to.
                try doc.select("script,style,noscript,form,iframe,object,svg,template,[hidden],[aria-hidden=true]").remove()
                c.title = name
                guard !restricted, let url, let key = contentID(url),
                      let message = key.split(separator:"/").last,
                      let matches = try? doc.select("#message-content-\(message)"), matches.size() == 1,
                      let node = matches.first(), try node.select("[id^=message-content-]").size() == 1 else {
                    c.bodyResult = .failed
                    c.warnings = ["无法确认指定消息，请分享该条可见文字或截图。"]
                    return c
                }
                c.markdown = try md.render(node).trimmingCharacters(in:.whitespacesAndNewlines)
                c.assets = md.assets
                c.title = String(try node.text().prefix(100)).blankNil ?? name
                c.bodyResult = c.markdown.isEmpty ? .failed : .partial
                c.warnings = [c.markdown.isEmpty ? "消息没有可见内容，请补充文字或截图。" : "仅保留主动提供的目标消息，不读取其他会话。"]
                return c
            }
            if definition?.id == "tripadvisor", let url, url.host == "www.tripadvisor.cn",
               let id = c.sourceID, id.hasPrefix("Attraction_Review-"),
               try !doc.select("script#__NEXT_DATA__").isEmpty() {
                try doc.select("[hidden],[aria-hidden=true],template,noscript").remove()
                guard !restricted, let details = try AttractionDetails(doc,url:url,expected:id) else {
                    c.title = name
                    c.bodyResult = .failed
                    c.warnings = ["未能确认猫途鹰景点编号、名称和地址，已保留链接。"]
                    return c
                }
                c.title = details.name
                var lines = details.lines
                for photo in details.photos {
                    if let address = md.add(photo,.image,"景点展示图") {
                        lines.append("![景点展示图](\(address))")
                    }
                }
                c.markdown = lines.joined(separator:"\n\n")
                c.bodyResult = .partial
                c.assets = md.assets
                c.warnings = ["仅保存景点资料及页面展示图，未采集用户评价或核实当前营业情况。"]
                return c
            }
            if definition?.id == "nga", let id = c.sourceID, id.hasPrefix("event/") {
                try doc.select("[hidden],[aria-hidden=true],template,noscript").remove()
                guard !restricted, let rules = try Self.eventRules(doc,id:id) else {
                    c.title = name
                    c.bodyResult = .failed
                    c.warnings = ["未能核实活动规则，请分享可见文字。"]
                    return c
                }
                c.title = rules.0
                c.markdown = rules.1
                c.bodyResult = .partial
                c.warnings = ["仅收录公开活动规则，未读取论坛帖子、用户积分或抽奖结果。"]
                return c
            }
            if definition?.id == "tripadvisor", let page = try Self.tripListing(doc), contentID(page) != c.sourceID {
                c.bodyResult = .failed
                c.warnings = ["景点编号与原址不符，请核对链接。"]
                return c
            }
            if definition?.id == "codepen", let url, let owner = Self.penOwner(url) {
                let declared = try doc.select("head meta[property='og:url'], head link[rel=canonical]")
                guard declared.allSatisfy({ node in
                    guard let raw = node.field("content") ?? node.field("href"), let page = URL(string:raw) else { return false }
                    return Self.penOwner(page)?.lowercased() == owner.lowercased() && contentID(page) == c.sourceID
                }) else {
                    c.bodyResult = .failed
                    c.warnings = ["无法确认 CodePen 作品编号，请分享该作品的详情页。"]
                    return c
                }
                c.handle = owner
                c.profile = "https://codepen.io/" + owner
                if let id = c.sourceID, let work = try Self.penPermalink(doc,owner:owner,id:id) {
                    c.canonical = work
                }
            }
            if definition?.id == "qqmusic", let album = try Self.qqAlbumIdentity(doc),
               c.sourceID != "albumDetail/" + album {
                c.bodyResult = .failed
                c.warnings = ["页面中的专辑与来源链接不一致，请核对专辑地址。"]
                return c
            }
            if definition?.id == "weibo", url?.path == "/ttarticle/p/show" {
                // Keep the article separate from the normal post, its sidebar and follower prompts.
                guard !restricted, let url, let key = contentID(url),
                      let article = try weiboArticle(doc,id:String(key.dropFirst("article/".count))) else {
                    c.bodyResult = .failed
                    c.warnings = ["无法确认可公开阅读的微博文章。请分享已打开的可见页面或选文。"]
                    return c
                }
                c.title = article.title
                c.author = article.author
                c.profile = md.resolve(article.profile)
                c.publishedText = article.date
                c.published = article.published
                c.markdown = try md.render(article.body).trimmingCharacters(in:.whitespacesAndNewlines)
                _ = md.add(article.cover,.cover,nil)
                c.assets = md.assets
                c.bodyResult = c.markdown.isEmpty ? .failed : .partial
                c.warnings = [c.markdown.isEmpty ? "未取得文章正文，请补充可见内容。" : "已取得微博文章的公开内容，未确认全文和评论。"]
                return c
            }
            if restricted {
                // A non-free video can still advertise a public preview card.
                // Never render the underlying page, player, thread or script data.
                guard c.sourceKind == "视频", let title = meta("og:title"),
                      let summary = meta("og:description"), !cleanSummary(summary,title:title).isEmpty else {
                    c.title = url?.host ?? name
                    c.bodyResult = .failed
                    c.warnings = ["此页标注访问限制，请仅分享你有权保存的内容。"]
                    return c
                }
                c.title = title
                c.markdown = summary.replacingOccurrences(of:"<",with:"&lt;")
                c.bodyResult = .partial
                c.warnings = ["作品标注为非免费，仅取得网页公开的分享卡片与作品地址。"]
                _ = md.add(meta("og:image"),.cover,nil)
                _ = md.add(c.canonical,.video,nil)
                c.assets = md.assets
                return c
            }
            if definition?.id == "xueqiu", try !doc.select(".single-status").isEmpty() {
                guard let post = try SnowballPost(doc), post.key == c.sourceID,
                      let url, ["xueqiu.com","www.xueqiu.com"].contains(url.host) else {
                    c.title = name
                    c.bodyResult = .failed
                    c.warnings = ["无法确认雪球单帖和作者，请核对原帖地址。"]
                    return c
                }
                return try post.capture(c,markdown:md)
            }
            if try !scopeSharedPost(doc,id:c.sourceID) {
                c.title = url?.host ?? name
                c.bodyResult = .failed
                c.warnings = ["无法确认页面中的目标帖子，请分享单条原文或选中文字。"]
                return c
            }
            let heading = get("title") ?? get("h1")
            if meta("og:title") == nil {
                c.title = meta("twitter:title") ?? schema.data.str("name").blankNil ?? heading ?? c.title
            }
            switch definition?.id {
            case "zhidao":
                let headings = try doc.select("h1.wgt-header-title-text")
                let question = try doc.select("#wgt-ask h1 .ask-title")
                if question.size() == 1, let title = try question.first()?.text().blankNil {
                    c.title = title
                } else if headings.size() == 1, let title = try headings.first()?.text().blankNil {
                    c.title = title
                }
            case "lofter" where url?.path == "/selection":
                c.title = c.title.components(separatedBy:"| LOFTER").first?.blankNil ?? c.title
            case "miyoushe": c.title = get(".mhy-article-page__title h1") ?? c.title
            case "ximalaya": c.title = get(".sound-detail h1.title-wrapper") ?? c.title
            case "reddit": c.title = get("shreddit-post","post-title") ?? c.title
            case "netease-news":
                c.title = get("article.js-article > header h1.article-title") ?? c.title
            case "tieba": c.title = get(".core_title_txt") ?? c.title
            case "nga": c.title = get("#postsubject0") ?? c.title
            case "chiphell": c.title = get("#thread_subject") ?? get("#ct h1.ph") ?? c.title
            case "kuaishou" where url?.host == "ir.kuaishou.com":
                c.title = get("article.node--type-nir-news .field--name-field-nir-news-title .field__item") ?? c.title
            case "wikipedia":
                c.title = get("h1#firstHeading") ?? c.title
                if let path = get("head link[rel=license]","href"),
                   let address = URL(string:path), address.scheme == "https", address.host == "creativecommons.org",
                   address.user == nil, address.password == nil, address.port == nil,
                   let match = address.path.wholeMatch(of:#//licenses/by-sa/([1-9]\.[0-9])/(?:deed\.[a-zA-Z-]+)?/#) {
                    c.sourceDetails = "页面许可 · CC BY-SA " + String(match.1) + " · https://creativecommons.org/licenses/by-sa/" + String(match.1) + "/"
                }
            case "fandom": c.title = get("#firstHeading, .page-header__title") ?? c.title
            case "qqmusic": c.title = get(".data__name h1, h1.data__name, .data__tit") ?? c.title
            case "pixiv": c.title = meta("twitter:title") ?? c.title
            case "tumblr": c.title = heading ?? c.title
            case "amazon":
                c.title = get("#productTitle") ?? heading ?? c.title
                artwork = get("#landingImage, #imgBlkFront","src")
            case "toutiao" where url?.host == "baike.toutiao.com":
                c.title = get(".xgbk-markdown-container-title") ?? c.title
                if let stamp = get(".xgbk-markdown-container-time"), stamp.hasSuffix("更新") {
                    c.modifiedText = stamp
                    c.modified = Self.localTime(String(stamp.dropLast(2)))
                }
            case "meituan": c.title = get(".shop-name") ?? c.title
            case "dianping": c.title = get(".shop-info .shop-name") ?? c.title
            default: break
            }
            if name == "微信公众号", let heading = get("#activity-name") { c.title = heading }
        }
        c.author = meta("author") ?? get("[rel=author], [itemprop=author], .author-name, .author .name")
        if let headline = schema.data.str("headline").blankNil, !broad || meta("og:title") == nil { c.title = headline }
        c.author = c.author ?? schema.author.str("name").blankNil ?? schema.data.str("author").blankNil
        c.handle = c.handle ?? get("[data-author-id]","data-author-id") ?? schema.author.str("identifier").blankNil
        c.profile = c.profile ?? md.resolve(get("a[rel=author], .author a","href"))
        c.publishedText = meta("article:published_time") ?? schema.data.str("datePublished").blankNil
        if ["ithome","caixin"].contains(definition?.id ?? "") {
            c.publishedText = c.publishedText ?? get("#pubtime_baidu")
        }
        if schema.data.str("@type") == "VideoObject" { c.uploadedText = schema.data.str("uploadDate").blankNil }
        let vimeoCard = definition?.id == "vimeo" && c.sourceID != nil && meta("clipflow:vimeo") == c.sourceID
        if vimeoCard {
            // Provider timestamps have no zone. Preserve the upload label, not a guessed publication instant.
            if let stamp = meta("clipflow:uploaded"),
               stamp.wholeMatch(of:#/[0-9]{4}-[0-9]{2}-[0-9]{2} [0-9]{2}:[0-9]{2}:[0-9]{2}/#) != nil,
               Self.localTime(stamp) != nil { c.uploadedText = stamp }
            if let raw = meta("clipflow:creator"), let address = URL(string:raw),
               PublicWeb.allowed(address), address.host == "vimeo.com", address.port == nil,
               address.query == nil, address.fragment == nil,
               let path = address.path.wholeMatch(of:#//([a-zA-Z][a-zA-Z0-9_.-]{0,63})/?/#) {
                c.handle = String(path.1)
                c.profile = "https://vimeo.com/" + String(path.1)
            }
        }
        if broad {
            switch definition?.id {
            case "miyoushe":
                // Do not mistake a commenter's account or a recommendation
                // for the author when the detail page has more than one card.
                let writers = try doc.select("a.mhy-user-card__link")
                if writers.size() == 1, let path = writers.first()?.field("href"),
                   let raw = md.resolve(path), let link = URL(string:raw), link.host == url?.host,
                   link.port == nil, link.fragment == nil, let key = c.sourceID?.split(separator:"/").first,
                   ["/\(key)/accountCenter/postList","/\(key)/user"].contains(link.path),
                   let query = link.query?.wholeMatch(of:#/id=([1-9][0-9]{0,20})/#) {
                    c.profile = raw
                    c.handle = String(query.1)
                }
                for stamp in try doc.select(".mhy-article-page-updatetime span") {
                    let value = try stamp.text()
                    if let match = value.wholeMatch(of:#/文章发表：([0-9]{4}-[0-9]{2}-[0-9]{2})/#) {
                        c.publishedText = String(match.1)
                    } else if c.publishedText == nil,
                              let short = value.wholeMatch(of:#/文章发表：((?:0[1-9]|1[0-2])-(?:0[1-9]|[12][0-9]|3[01]))/#) {
                        // A month and day are not enough to assign a year.
                        c.publishedText = String(short.1)
                    } else if value.hasPrefix("最后编辑：") { c.modifiedText = value }
                }
            case "ximalaya": c.publishedText = c.publishedText ?? get(".sound-detail .category .time")
            case "reddit":
                c.publishedText = c.publishedText ?? get("shreddit-post","created-timestamp")
                if c.publishedText == nil, let date = try redditPostTime(doc,id:c.sourceID) {
                    c.publishedText = ISO8601DateFormatter().string(from:date)
                    c.published = date
                }
            case "weibo":
                c.publishedText = c.publishedText ?? get(".card-wrap time[datetime]","datetime") ?? get(".weibo-top .time")
                c.publishedText = c.publishedText ?? get("article header a[class*=head-info_time]")
                if let text = get(".wbpro-feed-ogText"), c.title.contains("的微博") {
                    c.title = String(text.prefix(100))
                }
            case "tieba":
                if let first = try doc.select(".l_post").first(), try firstTiebaFloor(first) {
                    let stamps = try first.select("span.tail-info").array().map { try $0.text() }
                    c.publishedText = c.publishedText ?? stamps.first {
                        $0.wholeMatch(of:#/[0-9]{4}-[0-9]{2}-[0-9]{2} [0-9]{2}:[0-9]{2}/#) != nil
                    }
                }
            case "netease-news":
                if let raw = get("article.js-article > header .article-info .author-homePage","href"),
                   let address = md.resolve(raw), let authorURL = URL(string:address),
                   authorURL.host == url?.host, authorURL.query == nil, authorURL.fragment == nil,
                   let account = authorURL.path.wholeMatch(of:#//news/sub/(T[0-9]{6,20})\.html/#) {
                    c.handle = String(account.1)
                    c.profile = address
                }
            case "nga": c.publishedText = c.publishedText ?? get("#postdate0")
            case "3839": c.publishedText = c.publishedText ?? get(".artInfo .sp1")
            default: break
            }
            let byline = try byline(doc)
            c.author = meta("author") ?? schema.author.str("name").blankNil ?? byline ?? meta("twitter:creator") ?? c.author
            switch definition?.id {
            case "dribbble":
                // Twitter's creator field may be a different account. Read the
                // actual shot owner's link before removing the profile panel.
                let links = try doc.select(".shot-content .user-details-section a.user-name[href]")
                if links.size() == 1, let link = links.first(), let writer = try link.text().blankNil,
                   let address = md.resolve(link.field("href")), let profile = URL(string:address),
                   profile.host == "dribbble.com", profile.query == nil, profile.fragment == nil,
                   let handle = profile.path.wholeMatch(of:#//[A-Za-z0-9_-]{1,64}/#),
                   meta("twitter:data1").map({ $0.lowercased() == "@" + handle.0.dropFirst().lowercased() }) ?? true {
                    c.handle = String(handle.0.dropFirst())
                    c.author = writer
                    c.profile = address
                }
            case "zhidao":
                if let key = c.sourceID, key.contains("/answer/"), let answer = key.split(separator:"/").last {
                    // Page-level author and time may identify the questioner.
                    let cards = try doc.select("#best-answer-\(answer)")
                    c.author = nil
                    c.publishedText = nil
                    if cards.size() == 1, let card = cards.first(),
                       try card.select("#target-content-\(answer)").size() == 1,
                       try card.select(".wgt-replyer-all-uname").size() == 1 {
                        c.author = get(".wgt-replyer-all-uname",nil,card)
                        if try card.select("a.reply-user-tohometip[href] .wgt-replyer-all-uname").size() == 1,
                           let href = try card.select(".wgt-replyer-all-uname").first()?.parent()?.field("href"),
                           let profile = URL(string:href), profile.host == "zhidao.baidu.com",
                           profile.path == "/usercenter", PublicWeb.allowed(profile),
                           let ids = URLComponents(url:profile,resolvingAgainstBaseURL:false)?.queryItems?.filter({ $0.name == "uid" }),
                           ids.count == 1, let uid = ids[0].value, uid.wholeMatch(of:#/[A-Za-z0-9_-]{1,64}/#) != nil {
                            c.handle = uid
                            c.profile = "https://zhidao.baidu.com/usercenter?uid=" + uid
                        }
                        if try card.select(".wgt-replyer-all-time").size() == 1,
                           let stamp = get(".wgt-replyer-all-time",nil,card),
                           stamp.wholeMatch(of:#/[0-9]{4}-[0-9]{2}-[0-9]{2}/#) != nil,
                           Self.localTime(stamp + " 00:00:00") != nil { c.publishedText = stamp }
                    }
                }
            case "guancha" where url?.host == "www.guancha.cn":
                if let article = try Self.guanchaArticle(doc) {
                    guard contentID(article.url) == c.sourceID else {
                        c.title = name
                        c.bodyResult = .failed
                        c.warnings = ["新闻编号与原址不一致，请重新分享原文。"]
                        return c
                    }
                    if let stamp = article.stamp {
                        c.publishedText = stamp
                        c.published = Self.localTime(stamp)
                    }
                    if let first = get(".content.all-txt p"),
                       let by = first.wholeMatch(of:#/【文/观察者网\s+([^】]{1,50})】/#) {
                        c.author = String(by.1)
                    }
                }
            case "lofter" where url?.path == "/selection":
                // The publisher tag and the first featured artist do not identify the editor.
                c.author = nil
                c.profile = nil
                c.handle = nil
            case "qqmusic":
                if c.sourceID?.hasPrefix("albumDetail/") == true {
                    let dates = try doc.select(".mod_data li.data_info__item_song").array()
                        .compactMap { try $0.text().wholeMatch(of:#/发行时间[：:]\s*([0-9]{4}-[0-9]{2}-[0-9]{2})/#).map { String($0.1) } }
                    if dates.count == 1 { c.publishedText = dates[0] }
                }
                if let artist = schema.data["byArtist"] as? JSON {
                    c.author = artist.str("name").blankNil ?? c.author
                }
            case "threads":
                if let title = meta("og:title"), let url,
                   let credit = title.wholeMatch(of:#/(.{1,100}) \(@([A-Za-z0-9._]+)\) on Threads/#),
                   let owner = url.path.wholeMatch(of:#//@([A-Za-z0-9._]+)/post/[A-Za-z0-9_-]+/#),
                   owner.1.lowercased() == credit.2.lowercased() {
                    c.author = String(credit.1)
                    c.handle = "@" + credit.2
                }
            case "pixiv":
                if let title = meta("twitter:title"), let label = meta("twitter:description"),
                   label.hasPrefix(title + " by "), let by = String(label.dropFirst(title.count + 4)).blankNil,
                   by.count <= 100, !by.contains("\n"), !by.contains("://") { c.author = by }
            case "chiphell" where c.sourceID?.wholeMatch(of:#/[0-9]+/#) != nil:
                if let op = try doc.select("#postlist > [id^=post_]").first() {
                    c.author = get(".authi .xw1",nil,op) ?? c.author
                    if let raw = get(".authi .xw1[href]","href",op), let resolved = md.resolve(raw),
                       let profile = URL(string:resolved), profile.host == url?.host,
                       profile.query == nil, profile.fragment == nil,
                       let account = profile.path.wholeMatch(of:#//space-uid-([0-9]+)\.html/#) {
                        c.profile = resolved
                        c.handle = String(account.1)
                    }
                    if let label = get(".authi [id^=authorposton]",nil,op),
                       let date = String(label.replacingOccurrences(of:"发表于",with:"")).blankNil,
                       let time = Self.localTime(date) {
                        c.publishedText = date
                        c.published = time
                    }
                }
            case "kuaishou" where url?.host == "ir.kuaishou.com":
                if let displayed = get("article.node--type-nir-news .field--name-field-nir-news-date .field__item"),
                   displayed.wholeMatch(of:#/[0-9]{4}\.[0-9]{2}\.[0-9]{2}/#) != nil {
                    c.publishedText = displayed
                }
            case "kuaishou" where c.sourceID != nil:
                if let card = try Self.shortVideoCard(doc) {
                    c.author = get(".user-name,.author-name",nil,card) ?? c.author
                    c.publishedText = get("time[datetime]","datetime",card) ?? c.publishedText
                    artwork = get("video[poster]","poster",card)
                    if let caption = get(Self.shortCaption,nil,card),
                       looksLikeHome(c.title) || c.title == url?.host { c.title = String(caption.prefix(100)) }
                }
            case "behance" where c.sourceID != nil:
                try behanceCredits(doc,clip:&c)
            case "apple-podcasts":
                let labels = try doc.select("li > div.title").array().filter {
                    try ["创作者","創作者","Creator"].contains($0.text())
                }
                if labels.count == 1, let container = labels.first?.parent(),
                   let creator = get("div.content",nil,container), creator.count <= 120 { c.author = creator }
            default: break
            }
            if definition?.id == "tencent-video", c.author == "Tencent VFE Team" { c.author = nil }
            // These works often have many hReview / schema.org Review
            // sections. Their first byline and date belong to a reviewer.
            if let id = definition?.id, ["ebay","etsy","yelp","imdb","tripadvisor","trakt","alltrails"].contains(id) {
                c.author = meta("author") ?? schema.author.str("name").blankNil
                c.handle = nil
                c.profile = nil
                if id == "ebay", c.sourceID?.hasPrefix("topic/") == true {
                    c.title = schema.data.str("headline")
                    c.author = schema.author.str("name").blankNil
                    c.publishedText = schema.data.str("datePublished").blankNil
                } else if id == "ebay" {
                    c.author = get("#mbgLink .mbg-nw") ?? c.author
                    if let key = c.sourceID, get("#descItemNumber") == key,
                       try doc.select("#descItemNumber").size() == 1 {
                        let titles = try doc.select("h1#itemTitle[itemprop=name]")
                        if titles.size() == 1, let title = titles.first()?.ownText().blankNil { c.title = title }
                        if let seller = c.author, seller.wholeMatch(of:#/[A-Za-z0-9._-]{1,64}/#) != nil,
                           try doc.select("a#mbgLink[href]").size() == 1, let href = get("a#mbgLink","href"),
                           let member = URL(string:href), member.web, member.host == url?.host, member.port == nil,
                           member.path == "/usr/" + seller, let host = member.host {
                            c.handle = seller
                            c.profile = "https://" + host + member.path
                        }
                    }
                }
                if id == "imdb" {
                    c.publishedText = c.publishedText ?? get(".title_wrapper [itemprop=datePublished]","content")
                }
            } else if definition?.id != "zhidao" || c.sourceID?.contains("/answer/") != true {
                c.publishedText = c.publishedText ?? get("[itemprop=datePublished]","content") ?? get("#publish_time, .article-time, #post-date")
            }
        }
        if let details = try publicDetails(doc,clip:&c) {
            c.contentRule = "work:" + name
            artwork = details.cover
            c.markdown = details.text.replacingOccurrences(of:"<",with:"&lt;")
            c.bodyResult = details.result
        }
        if let supplement = try supplement(doc,schema:schema,clip:&c) {
            fragment = supplement.body
            artwork = supplement.cover ?? artwork
        }
        if name == "YouTube" {
            c.author = c.author ?? get("[itemprop=author] [itemprop=name]","content")
            c.profile = c.profile ?? md.resolve(get("[itemprop=author] [itemprop=url]","href"))
            c.publishedText = c.publishedText ?? get("[itemprop=datePublished]","content")
        }
        if name == "Facebook", let heading = get("title"), heading.hasSuffix(" - " + c.title) {
            c.author = c.author ?? c.title
        }
        c.profile = c.profile ?? md.resolve(schema.author.str("url").blankNil)
        func date(_ value:String?) -> Date? {
            guard let value else { return nil }
            let format = ISO8601DateFormatter()
            if let d = format.date(from:value) { return d }
            format.formatOptions.insert(.withFractionalSeconds)
            return format.date(from:value)
        }
        var caption: String?
        var displayedCount:Int?
        c.modified = date(meta("article:modified_time") ?? schema.data.str("dateModified").blankNil) ?? c.modified
        if let id = c.sourceID, let url, let site = definition?.id,
           ["dribbble","yelp","ebay","trakt"].contains(site), !id.hasPrefix("topic/") {
            c.sourceDetails = try pageFacts(doc,url:url,id:id,site:site)
            if site == "dribbble", let stamp = try Self.shotUpload(doc,clip:c) {
                // The timestamp belongs to an attached video, not the Shot.
                c.sourceDetails = [c.sourceDetails, "配套视频上传时间 " + stamp].compactMap { $0 }.joined(separator:" · ")
            }
        }
        var mainArtwork:String?
        var merchantImages:[(String,String)] = []
        if let url, let id = c.sourceID, contentID(url) == id {
            if definition?.id == "deviantart" { mainArtwork = try displayArtwork(doc,id:id) }
            if definition?.id == "meituan", url.path.contains("/poi/album/") { merchantImages = try merchantPhotos(doc) }
        }
        try doc.select("script,style,noscript,nav,aside,footer,form,iframe,object,svg,template,[hidden],[aria-hidden=true]").remove()
        var lockedThread = name == "小黑盒" && doc.body()?.field("data-clipflow-restricted") == "comments"
        if name == "小黑盒" {
            for thread in try doc.select(".link-comment,.section-comments").array().reversed() {
                guard try !thread.select(".login-required").isEmpty(),
                      try thread.select(".tcaptcha-transform,.post-unavailable,.hb-article,.image-text__content,.post__content").isEmpty() else { continue }
                // Never extract an underlying row from a restricted thread.
                try thread.remove()
                lockedThread = true
            }
        }
        try placeDetails(doc,url:url,clip:&c)
        try tencentDetails(doc,url:url,clip:&c)
        let pageText = try doc.body()?.text() ?? ""
        let blocked = ["页面不见了","该功能正在维护中","你访问的内容不存在","访问受限","请完成安全验证","出错了","Access Denied","Just a moment..."].contains { c.title.contains($0) || pageText == $0 }
        let gate = domestic && (url?.path.hasPrefix("/404") == true || url?.path.hasPrefix("/login") == true ||
            ["请用酷安手机APP扫码查看详情","当前内容仅支持在小红书 APP 内查看","请完成安全验证","登录后查看全文"].contains { pageText.contains($0) } ||
            ["请先登录","登录","安全验证","验证码"].contains(c.title) ||
            (name == "小红书" && c.sourceID == nil && url?.path == "/"))
        func unavailable() -> Clip {
            var failure = Clip()
            failure.platform = name
            failure.platformID = c.platformID
            failure.sourceKind = c.sourceKind
            failure.adapter = c.adapter
            failure.sourceID = c.sourceID
            failure.original = original
            failure.canonical = c.sourceID == nil ? original : c.canonical
            failure.title = url?.host ?? "未取得页面"
            failure.bodyResult = .failed
            failure.warnings.append("页面不可用、需要登录或未加载，请从可访问的页面分享或补充截图。")
            return failure
        }
        let inaccessible = name == "小黑盒" && (try? doc.select(".post-unavailable, .tcaptcha-transform, .login-required").first()) != nil
        if blocked || gate || inaccessible || (fragment == nil && c.markdown.isEmpty && pageText.isEmpty && schema.data.isEmpty && douyin == nil && red == nil && meta("og:description") == nil && meta("twitter:description") == nil && meta("description") == nil) {
            return unavailable()
        }
        if name == "小黑盒" {
            if try !doc.select(".content .hb-empty").isEmpty(),
               try doc.select(".hb-bbs-link__content, .hb-article, .image-text__content").isEmpty() {
                return unavailable()
            }
            if let id = c.sourceID, let selected = try postScope(doc,id:id),
               selected.hasClass("hb-bbs-link__content") {
                let topics = try selected.select(".hb-bbs-post > .post__container > .link-section-user + .link-section-tags")
                if topics.size() == 1, let header = topics.first() {
                    let names = try header.select(".link-tags__tag-item .content-tag-text").array()
                        .map { try $0.text() }.filter { !$0.isEmpty && $0.count <= 50 && !$0.contains("://") }
                    if !names.isEmpty { c.sourceDetails = "原帖话题 · " + names.prefix(8).joined(separator:"、") }
                }
            }
            try doc.select(".com-game-card, .com-card-placeholder, .link-section-tags, .hb-bbs-link__reply-target, .post__actions, .link-section-link-data .link-data__ip").remove()
        }
        if domestic {
            try doc.select(".recommend-list, .related-posts, .recommend-container, .related-recommend-card, .swiper-slide-duplicate, [data-e2e=related-video-list]").remove()
        }
        guard let scope = try postScope(doc,id:c.sourceID) else { return unavailable() }
        if name == "小红书", let id = c.sourceID { try RedNote.scopeComments(scope,id:id) }
        if name == "小黑盒", let id = c.sourceID {
            for nested in try scope.select("[data-link-id]") where nested !== scope && nested.field("data-link-id") != id {
                try nested.remove()
            }
        }
        displayedCount = get("[data-comment-count]","data-comment-count",scope).flatMap(Int.init)
        if name == "小红书", let raw = get(".comments-container .total",nil,scope),
           let count = raw.firstMatch(of:#/共\s*([0-9]+)\s*条评论/#) { displayedCount = Int(count.1) }
        if name == "小黑盒", let raw = get(".section-comments .nav-title, .link-comment .comment__comment-header",nil,scope),
           let count = raw.firstMatch(of:#/评论\s*[（(]?\s*([0-9]+)\s*[）)]?\s*$/#) { displayedCount = Int(count.1) }
        let coolapk = name == "酷安" ? try CoolapkPage(doc,scope:scope,id:c.sourceID,base:url) : nil
        displayedCount = coolapk?.total ?? displayedCount
        var visible = try extractComments(scope,source:c.canonical,enabled:mode != .none)
        if structured {
            visible += red?.comments ?? []
            visible += douyin?.comments ?? []
            if !lockedThread { visible += schema.comments(source:c.canonical) }
        }
        if domestic {
            try scope.select(".comments-container, .comment-list, .reply-list, .feed-hot-reply, .link-comment, .section-comments, [data-e2e=comment-list]").remove()
            c.author = meta("author") ?? schema.author.str("name").blankNil ?? get("[rel=author], [itemprop=author], .author-name, .author .name",nil,scope)
            c.profile = md.resolve(get("a[rel=author], .author a","href",scope) ?? schema.author.str("url").blankNil)
            c.handle = schema.author.str("identifier").blankNil
            try readHeader(scope,into:&c,base:url)
            if let red {
                c.title = red.title ?? c.title
                c.handle = red.userID ?? c.handle
                c.author = red.author ?? c.author
                if let userID = red.userID, userID.wholeMatch(of:#/[a-fA-F0-9]{24}/#) != nil {
                    c.profile = "https://www.xiaohongshu.com/user/profile/" + userID
                }
                if let time = red.published, c.publishedText == nil {
                    c.publishedText = ISO8601DateFormatter().string(from:time)
                }
                c.modified = red.edited ?? c.modified
                displayedCount = red.total ?? displayedCount
            }
            if let post = douyin {
                c.author = post.author ?? c.author
                c.handle = post.handle ?? c.handle
                c.profile = post.profile ?? c.profile
                displayedCount = post.total ?? displayedCount
                if let time = post.published {
                    c.publishedText = ISO8601DateFormatter().string(from:time)
                }
                if let title = post.text?.split(whereSeparator:\.isNewline).first { c.title = String(title.prefix(100)) }
            }
        }
        // A social <main> often contains unrelated suggested posts. Bind to an individual post.
        let candidates = try doc.select(body)
        let articles = try doc.select("article")
        var root = candidates.first()
        var matched:String?
        if domestic {
            if name == "小黑盒" {
                try scope.select(".related-post, .recommended-posts, .post__recommend, .article-expand-button[aria-expanded=true]").remove()
            }
            root = try postBody(scope)
        } else if name == "网页" {
            root = articles.first() ?? root ?? doc.body()
        } else if broad {
            root = try fragment ?? platformRoot(doc,url:url,matched:&matched)
        } else if candidates.size() > 1 {
            root = nil
            if name == "X", let id = c.sourceID {
                root = try candidates.first { try !$0.select("a[href*='/status/\(id)']").isEmpty() }
            }
        }
        if definition?.id == "telegram", let url, url.path.hasPrefix("/s/") {
            guard matched == "site:telegram-post", let root, let id = c.sourceID else { return unavailable() }
            let channel = String(id.prefix { $0 != "/" })
            c.title = "Telegram · " + id
            c.author = "@" + channel
            c.publishedText = nil
            c.profile = nil
            c.markdown = try md.render(root).trimmingCharacters(in:.whitespacesAndNewlines)
            guard !c.markdown.isEmpty else { return unavailable() }
            c.contentRule = matched
            c.bodyResult = .partial
            c.warnings.append("仅保存该公开消息的可见文字。")
            c.assets = md.assets
            return c
        }
        if let root, !domestic, c.publishedText == nil,
           !["yelp","ebay","etsy","tripadvisor","alltrails"].contains(definition?.id ?? "") {
            c.publishedText = get("time[datetime]","datetime",root) ?? get(".publish-time",nil,root)
        }
        if name == "Instagram", let title = meta("og:title"),
           let boundary = title.range(of:" on Instagram: ") {
            let author = String(title[..<boundary.lowerBound]).blankNil
            let text = String(title[boundary.upperBound...]).trimmingCharacters(in:CharacterSet(charactersIn:"\"“” "))
            if let author, !text.isEmpty {
                c.author = author
                c.title = author + " · Instagram"
                caption = text
                if let description = meta("og:description"),
                   let post = description.firstMatch(of: #/([0-9,]+) comments? - ([A-Za-z0-9_.]+) on /#) {
                    displayedCount = Int(post.1.replacingOccurrences(of:",",with:""))
                    c.handle = String(post.2)
                    c.profile = md.resolve(get("a[href='/\(post.2)/']","href"))
                }
                // Accept only a timestamp in a caption container containing no competing dates.
                if root == nil {
                    let prefix = text.prefix(36).split(whereSeparator:\.isWhitespace).joined(separator:" ")
                    for time in try doc.select("main time[datetime]").prefix(6) {
                        var parent = time.parent()
                        for _ in 0..<6 {
                            guard let box = parent, try box.select("time").size() == 1 else { break }
                            if try box.text().contains(prefix) { c.publishedText = time.field("datetime"); break }
                            parent = box.parent()
                        }
                        if c.publishedText != nil { break }
                    }
                }
            }
        }
        c.published = red?.published ?? date(c.publishedText) ?? c.published
        if definition?.id == "medium", meta("clipflow:feed") == "medium", let text = c.publishedText {
            let format = DateFormatter()
            format.locale = Locale(identifier:"en_US_POSIX")
            format.dateFormat = "EEE, dd MMM yyyy HH:mm:ss zzz"
            c.published = format.date(from:text) ?? c.published
        }
        if c.published == nil, domestic || ["wechat","weibo","tieba","ximalaya"].contains(definition?.id) { c.published = Self.localTime(c.publishedText) }
        let unique = Comments.merging([],with:visible)
        if unique.detached { c.warnings.append("部分回复关系异常，已保留内容并解除无效关联。") }
        (c.comments,c.coverage) = await Comments.collect(mode:mode,limit:limit,budget:1) { _ in
            CommentPage(items:unique.items,total:displayedCount ?? schema.data.int("commentCount"))
        }
        if mode != .none {
            c.coverage.scope = mode == .visible ? "页面节点中有标识的评论" : "页面节点及结构化数据中有标识的评论"
            c.coverage.stop = visible.isEmpty ? "未识别到可取评论" : unique.items.count > limit ? "达到条数上限" : "仅本页，无分页"
        }
        if lockedThread && mode != .none {
            c.coverage.stop = "评论区要求登录，仅保留页面可核实的内容"
        }
        if name == "小黑盒", doc.body()?.field("data-clipflow-omitted") == "comments" {
            c.warnings.append("页面过大，本次未收录超出大小限制的评论区。可在同帖较小页面补采。")
            if mode != .none { c.coverage.stop = "页面过大，评论区未随正文传入" }
        }
        if mode != .none, name == "酷安", visible.isEmpty, let count = displayedCount, count > 0 {
            c.coverage.stop = "仅有评论计数，未取得原评论"
        }
        coolapk?.annotate(&c)
        if structured && red?.more == true && c.coverage.stop == "仅本页，无分页" {
            c.coverage.stop = "仅分享页附带评论，来源还有更多"
        }
        if name == "小红书" && mode != .none && c.commentRows.contains(where:{ ($0.comment.replies ?? 0) > $0.capturedReplies }) {
            c.warnings.append("部分楼层还有未展示的回复。可展开后从原帖补采。")
        }
        if name == "酷安", let cover = try scope.select(".message-cover img").first() {
            _ = md.add(cover.pictureSource,.cover,cover.field("alt"))
        }
        if name == "小黑盒" {
            // A gallery is displayed above the caption. A long article's header
            // artwork, thumbnails, game cards and commenter avatars are distinct.
            for img in try scope.select(".header-image__item-image img") {
                _ = md.add(img.pictureSource,.image,img.field("alt"))
            }
            if let header = try scope.select(".post__header-image img.post_header-image-item").first() {
                _ = md.add(header.pictureSource,.cover,header.field("alt"))
            }
            if let thumb = try scope.select(".bbs-link-section-thumb img").first() {
                _ = md.add(thumb.pictureSource,.thumbnail,thumb.field("alt"))
            }
        }
        if definition?.id == "weibo", root?.hasClass("wbpro-feed-ogText") == true {
            for image in try doc.select("article .wbpro-feed-content .picture img.woo-picture-img") {
                _ = md.add(image.pictureSource,.thumbnail,image.field("alt"))
            }
        }
        if let description = red?.body ?? douyin?.text {
            c.markdown = description.replacingOccurrences(of:"<",with:"&lt;")
            c.bodyResult = .saved
        } else if let root, c.markdown.isEmpty {
            c.markdown = try md.render(root).trimmingCharacters(in:.whitespacesAndNewlines)
            if !c.markdown.isEmpty {
                c.bodyResult = .saved
                c.contentRule = matched ?? (definition == nil ? "article" : nil)
                if matched == "site:caixin-blog" {
                    c.sourceKind = "文章"
                    c.author = get(".author_detail p.name") ?? c.author
                } else if definition?.id == "caixin" {
                    c.bodyResult = .partial
                    c.warnings.append("仅保存财新公开可见段落，全文可能需要订阅。")
                } else if ["gamersky","ali213"].contains(definition?.id ?? ""),
                          try !doc.select(".page_css, .page_fenye, .page_f, .page_nav").isEmpty() {
                    c.bodyResult = .partial
                    c.warnings.append("仅保存当前分页，可从原文继续阅读。")
                }
            }
        }
        if definition?.id == "3839", c.sourceID?.hasPrefix("wenda/") == true,
           let question = get(".artCon .artName"), let root, root.hasClass("content") {
            c.sourceKind = "问答"
            c.markdown = Clip.sharedLiteral(question) + "\n\n" + c.markdown
            if let answer = try doc.select("#reply_con .replyArea > .reply-item .content").first(),
               let name = get(".user .name",nil,answer), let text = get(".text",nil,answer) {
                c.markdown += "\n\n## 参考解答 · " + Clip.sharedLiteral(name) + "\n\n" + Clip.sharedLiteral(text)
                c.bodyResult = .partial
                c.warnings.append("仅保存问题和第一条可见参考解答。")
            }
        }
        if c.markdown.isEmpty, definition?.id == "zhidao", let url,
           let answer = schema.acceptedAnswer(for:url) {
            c.markdown = answer
            c.bodyResult = .partial
            c.warnings.append("仅取得问题页公开标注的采纳回答，未采集其他回答。")
        }
        if c.markdown.isEmpty, let body = schema.text {
            c.contentRule = schema.boundPostRule ?? "schema"
            if c.contentRule == "work:bluesky",
               let handle = schema.author.str("alternateName").blankNil, handle.hasPrefix("@"), handle.count <= 255 {
                c.handle = handle
            }
            c.markdown = body.replacingOccurrences(of:"<",with:"&lt;")
            c.bodyResult = .saved
        }
        if definition?.id == "quora", root == nil, c.markdown.isEmpty, let url {
            try questionPreview(doc,url:url,clip:&c)
        }
        if broad, root == nil, c.markdown.isEmpty {
            try visibleSection(doc,url:url,clip:&c)
        }
        if c.markdown.isEmpty, url != nil, let id = c.sourceID,
           ["dailymotion","niconico"].contains(definition?.id ?? ""),
           schema.data.str("@type") == "VideoObject",
           let page = URL(string:schema.data.str("url")), contentID(page) == id,
           let description = schema.data.str("description").blankNil, description.count <= 20_000,
           description != c.title, !description.contains("<") {
            c.contentRule = "work:VideoObject"
            c.markdown = Clip.sharedLiteral(description)
            c.bodyResult = .partial
            c.warnings.append("已收录视频说明，未下载音视频。")
        }
        if c.markdown.isEmpty {
            let card = meta("og:description") ?? meta("twitter:description") ?? schema.data.str("description").blankNil
            let summary = caption ?? card ?? (domestic ? nil : meta("description"))
            if broad {
                var preferred = summary
                switch definition?.id {
                case "spotify" where c.sourceID?.hasPrefix("episode/") == true:
                    if schema.data.str("@type") == "PodcastEpisode",
                       let address = URL(string:schema.data.str("url")), contentID(address) == c.sourceID,
                       let description = schema.data.str("description").blankNil { preferred = description }
                case "pixiv": preferred = meta("twitter:description") ?? summary
                case "iqiyi","soundcloud","mgtv": preferred = meta("description") ?? summary
                case "xiaoyuzhou","dailymotion": preferred = schema.data.str("description").blankNil ?? summary
                default: break
                }
                let summaryText = cleanSummary(preferred,title:c.title).blankNil
                let facts = looksLikeHome(c.title) ? nil : schema.details(for:definition?.id)
                c.markdown = [summaryText,facts].compactMap { $0 }.joined(separator:"\n\n")
                    .replacingOccurrences(of:"<",with:"&lt;")
            } else { c.markdown = summary ?? "" }
            c.bodyResult = c.markdown.isEmpty ? .unknown : .partial
            if !c.markdown.isEmpty { c.contentRule = "summary" }
            c.warnings.append(c.markdown.isEmpty ? "未取得正文，可从 Safari 分享或补充资料。" : "只取得描述或页面资料，未确认正文。")
        }
        if definition?.id == "trakt", url?.host == "app.trakt.tv",
           c.title.lowercased() == "trakt web: track your shows & movies" {
            // The loaded view may still retain the generic head of the original shell.
            guard !c.markdown.isEmpty else { return unavailable() }
            c.title = get("h1") ?? schema.data.str("name").blankNil ?? name
        }
        if definition?.id == "behance", c.sourceID != nil, let root,
           root.id() == "project-modules" || root.hasClass("project-modules") {
            let summary = cleanSummary(meta("og:description"),title:c.title)
            if !summary.isEmpty, !c.markdown.contains(summary) {
                c.markdown = summary.replacingOccurrences(of:"<",with:"&lt;")
                    .replacingOccurrences(of:"![",with:"!&#91;") + "\n\n" + c.markdown
            }
            if !c.markdown.isEmpty {
                c.bodyResult = .partial
                c.warnings.append("已收录作品介绍与页面可见的作品模块，图片可能为展示尺寸。")
            }
        }
        if definition?.id == "kuaishou", url?.host == "ir.kuaishou.com", let root,
           let first = try root.select("p").first(), let raw = get("a[href]","href",first),
           URL(string:raw)?.host == "mp.weixin.qq.com", c.bodyResult == .saved {
            c.bodyResult = .partial
            c.warnings.append("此页引用公众号文章，仅保存当前页可见的摘录。")
        }
        if definition?.id == "dianping", c.sourceID?.hasPrefix("shop/") == true {
            try merchantDetails(doc,clip:&c)
        }
        if definition?.id == "mafengwo", matched == "site:travel-chapter",
           let chapter = get("h1 .m-tit") {
            c.title += " · " + chapter
        }
        if definition?.id == "mgtv", c.markdown.isEmpty || c.contentRule == "summary",
           let url, let id = c.sourceID, contentID(url) == id,
           let declared = get("link[rel=canonical]","href").flatMap(URL.init(string:)), contentID(declared) == id,
           let synopsis = meta("description")?.components(separatedBy:"w.mgtv.com。").last?
               .components(separatedBy:"主演：").first,
           synopsis.count > 60, !synopsis.contains("在线观看") {
            c.markdown = Clip.sharedLiteral(synopsis)
            c.contentRule = "work:mgtv"
            c.bodyResult = .partial
            c.warnings.append("仅保存该节目的公开介绍和播放页链接。")
        }
        if matched == "site:sohu-program" || matched == "site:.album-intro" && definition?.id == "ximalaya" {
            c.bodyResult = .partial
            c.warnings.append(matched == "site:sohu-program" ? "已保存节目介绍，视频请在原站观看。" : "仅保存专辑公开介绍与可见节目资料，不下载音频。")
        }
        if definition?.id == "qqmusic", c.bodyResult == .saved {
            c.bodyResult = .partial
            c.warnings.append("仅保存公开资料简介，不获取音频、歌词或曲目列表。")
        }
        if definition?.id == "lofter", url?.path == "/selection", c.bodyResult == .saved {
            c.bodyResult = .partial
            c.warnings.append("已收录公开专题的可见内容，未逐篇获取其中的作品。")
        }
        if definition?.id == "tieba", let root, c.bodyResult == .saved,
           try root.select("img:not(.BDE_Smiley)").isEmpty(),
           try root.text().wholeMatch(of:#/(?:\s*#[^#]+#\s*)*/#) != nil {
            c.bodyResult = .partial
            c.warnings.append("首楼只有话题或表情，未取得文字正文。")
        }
        if definition?.id == "medium", meta("clipflow:feed") == "medium", c.bodyResult == .saved {
            c.bodyResult = .partial
            c.warnings.append("仅取得公开订阅中的文章内容，未核实全文。")
        }
        if let site = definition?.id, ["imdb","trakt","yelp","tripadvisor","quora"].contains(site), c.bodyResult == .saved,
           let root, site != "quora" || root.hasClass("qu-truncateLines--6") {
            c.bodyResult = .partial
            c.warnings.append("已取得页面可见的介绍或回答节选，未核实全文。")
        }
        if let root, name == "小黑盒" || definition?.id == "miyoushe" {
            let boxes = try root.select(name == "小黑盒" ? ".img-placeholder" : ".ql-image-box")
            let missing = try boxes.filter { box in
                try !box.select("img").contains { image in
                    md.resolve(image.archivedPictureSource(page:url)) != nil
                }
            }.count
            if missing > 0 {
                c.unloadedImages = missing
                c.warnings.append("正文有 \(missing) 处图片尚未加载。请在原网页滚动到图片后重新提取。")
            }
        }
        if name == "小黑盒", !c.markdown.isEmpty,
           try !scope.select(".post__content[aria-busy=true], .hb-article[aria-busy=true], .image-text__content[aria-busy=true], .post__container .hb-loading").isEmpty() {
            c.bodyResult = .partial
            c.warnings.append("网页正文仍在加载，建议稍后再提取。")
        }
        if name == "小黑盒", !c.markdown.isEmpty,
           try !scope.select(".bbs-link-article-collapsed, .article-expand-button").isEmpty() {
            c.bodyResult = .partial
            c.warnings.append("正文处于折叠状态，请在可读页面展开后再补采。")
        }
        if name != "网页" {
            c.warnings.append("仅提取页面已提供的内容，平台完整度未经确认。")
            if let red, !red.images.isEmpty {
                for image in red.images { _ = md.add(image,.image,nil) }
            } else if let post = douyin {
                for image in post.images { _ = md.add(image,.image,nil) }
                _ = md.add(post.cover,.cover,nil)
                _ = md.add(post.avatar,.avatar,nil)
                if post.video { _ = md.add(c.canonical,.video,nil) }
            } else if let media = name == "X" ? root : scope, domestic || name == "X" {
                let selector = name == "X" ? "[data-testid=tweetPhoto] img" : gallery
                for img in try media.select(selector) {
                    _ = md.add(img.pictureSource,.image,img.field("alt"))
                }
                if domestic {
                    _ = md.add(get("video[poster]","poster",scope),.cover,nil)
                    if name == "抖音", url?.path.contains("/video/") == true, !c.markdown.isEmpty {
                        _ = md.add(c.canonical,.video,nil)
                    }
                }
            }
        }
        if !merchantImages.isEmpty {
            for (address,label) in merchantImages { _ = md.add(address,.image,label) }
            c.contentRule = "work:merchant-album"
            c.bodyResult = .partial
            c.warnings.append("仅收录当前菜品相册展示的图片。")
        }
        if !md.assets.contains(where: { $0.role == .image }) {
            for image in schema.images { _ = md.add(image,.image,nil) }
        }
        let thumbnail = schema.data.str("thumbnailUrl").blankNil ?? (schema.data["thumbnailUrl"] as? [String])?.first
        _ = md.add(thumbnail,.thumbnail,nil)
        if name == "即刻" {
            for image in try doc.select(".image-item .image-wrap img") { _ = md.add(image.pictureSource,.image,nil) }
        }
        var poster = artwork ?? meta("og:image") ?? meta("twitter:image") ?? meta("twitter:image:src")
        if definition?.id == "pinterest", let id = c.sourceID, let url,
           contentID(url) == id, let canonical = get("link[rel=canonical]","href").flatMap(URL.init(string:)),
           contentID(canonical) == id, let raw = get("link#pin-image-preload[as=image][fetchpriority=high]","href"),
           raw == poster, let pin = URL(string:raw), PublicWeb.allowed(pin), pin.host == "i.pinimg.com" {
            mainArtwork = raw
        }
        if let mainArtwork, let address = md.add(mainArtwork,.image,nil) {
            poster = nil
            c.contentRule = "displayPhoto"
            c.markdown += "\n\n![作品展示图](" + address + ")"
            c.bodyResult = .partial
        }
        // A public display image must come from the work itself. An OG card
        // alone never upgrades to an inline image. Ignore sidebar thumbnails.
        if mainArtwork == nil, ["flickr","deviantart"].contains(definition?.id ?? ""),
           let id = c.sourceID, let url, contentID(url) == id,
           let canonical = get("head link[rel=canonical]","href").flatMap({ URL(string:$0,relativeTo:url)?.absoluteURL }),
           contentID(canonical) == id {
            var photo:Element?
            if definition?.id == "flickr" {
                let mains = try doc.select("img.main-photo[src]")
                if mains.size() == 1, let main = mains.first(), let raw = main.field("src"),
                   let picture = URL(string:raw,relativeTo:url)?.absoluteURL,
                   picture.host == "live.staticflickr.com", picture.lastPathComponent.hasPrefix(id + "_") {
                    photo = main
                }
            } else if definition?.id == "deviantart" {
                let mains = try doc.select("img[property=contentUrl][fetchpriority=high]")
                if mains.size() == 1, let main = mains.first(), let raw = main.field("src"),
                   let poster, let picture = URL(string:raw), picture.host?.hasSuffix(".wixmp.com") == true,
                   picture.host == URL(string:poster)?.host,
                   raw == poster || main.field("srcset")?.split(separator:",").contains(where:{ part in
                       part.split(whereSeparator: { $0.isWhitespace }).first.map(String.init) == poster
                   }) == true {
                    photo = main
                }
            }
            if let photo, let raw = photo.field("src"), let image = md.add(raw,.image,photo.field("alt")) {
                if !c.markdown.contains("](" + image + ")") { c.markdown += "\n\n![作品展示图](" + image + ")" }
                c.contentRule = "displayPhoto"
                poster = nil
            }
        }
        if definition?.id == "mgtv", poster?.hasPrefix("https://static.hitv.com/pc/icons/") == true { poster = nil }
        if definition?.id == "imgur", fragment != nil { poster = nil }
        if definition?.id == "google-maps" { poster = nil }
        if definition?.id == "netease-news", let card = poster, let url = URL(string:card),
           url.host == "nimg.ws.126.net", let fields = URLComponents(url:url,resolvingAgainstBaseURL:false)?.queryItems,
           fields.contains(where:{ $0.name == "thumbnail" }) {
            // This is a resized share card, not another full-size article photo.
            if let original = fields.first(where:{ $0.name == "url" })?.value,
               !md.assets.contains(where:{ $0.role == .image && $0.source == original }) {
                _ = md.add(card,.thumbnail,nil)
            }
            poster = nil
        }
        if definition?.id == "codepen", let shot = poster, URL(string:shot)?.host == "shots.codepen.io" {
            if let id = c.sourceID, let path = URL(string:shot)?.path,
               let key = path.wholeMatch(of:#//[A-Za-z0-9_-]+/pen/([a-zA-Z0-9-]+)-[0-9]+\.(?:jpg|png|webp)/#),
               key.1 == id, let address = URL(string:shot), PublicWeb.allowed(address) {
                _ = md.add(shot,.thumbnail,nil)
                if let account = c.handle { c.sourceDetails = "Pen 账号 @" + account }
            }
            poster = nil
        }
        if poster != thumbnail { _ = md.add(poster, (name == "YouTube" || vimeoCard) ? .thumbnail : .cover, nil) }
        if broad, c.sourceKind == "视频", !c.markdown.isEmpty || poster != nil || (c.sourceID != nil && c.title != url?.host && c.title != name) {
            _ = md.add(c.canonical,.video,nil)
        }
        _ = md.add(get("link[rel~=icon]","href"), .icon, nil)
        if douyin == nil {
            let avatar = get(".link-section-user .hb-avatar__image, .author img, img.avatar, .author-wrapper img, .feed-user img, .common-userinfo-group .avatar-item img, .post-author img, .author-avatar img, .bbs-link-section-author-avatar img","src",scope)
            _ = md.add(red?.avatar ?? avatar, .avatar, nil)
        }
        _ = md.add(meta("og:video") ?? meta("og:video:secure_url") ?? meta("og:video:url"), .video, nil)
        if domestic && c.markdown.isEmpty && !md.assets.contains(where:{ $0.role == .image || $0.role == .cover }) {
            return unavailable()
        }
        if broad, c.markdown.isEmpty {
            if looksLikeHome(c.title) || c.title == url?.host { return unavailable() }
            if !md.assets.contains(where:{ [.image,.video,.cover,.thumbnail].contains($0.role) }) {
                c.bodyResult = .failed
            }
        }
        c.assets = md.assets
        return c
    }
}

extension String {
    var blankNil: String? {
        let s = trimmingCharacters(in:.whitespacesAndNewlines)
        return s.isEmpty ? nil : s
    }
}
extension Element {
    func field(_ key:String) -> String? { (try? attr(key))?.blankNil }
}

/// Older single-post pages use a relative timestamp permalink. A feed, a
/// quoted status or an inline script on its own cannot identify the body.
struct SnowballPost {
    let key: String
    private let detail: Element
    private let body: Element
    private let byline: Element
    private var dates: JSON = [:]

    init?(_ doc:Document) throws {
        let posts = try doc.select(".single-status")
        guard posts.size() == 1, let post = posts.first(),
              let marker = post.id().wholeMatch(of:#/status_([0-9]+)/#),
              let detail = try post.select(".detail").first(),
              try post.select(".statusContent").size() == 1,
              let body = try detail.select(".statusContent").first(),
              try detail.select(".statusContent .single-status, .statusContent .editTime").isEmpty(),
              try detail.select(".detail > a[data-name]").size() == 1,
              let author = try detail.select(".detail > a[data-name]").first(),
              try post.select(".meta a.editTime").size() == 1,
              let href = try post.select(".meta a.editTime").first()?.field("href"),
              let path = href.wholeMatch(of:#//([0-9]{1,20})/([0-9]{1,20})/#),
              path.2 == marker.1 else { return nil }
        key = String(href.dropFirst())
        self.detail = detail
        self.body = body
        byline = author

        // Only read the dates from the exact status. The displayed edit
        // time lacks a year and must never become the publication date.
        let markerText = "SNB.data.status = "
        let entries = try doc.select("script:not([src])").array().compactMap { script -> Substring? in
            guard let first = try script.html().split(whereSeparator:\.isNewline).first,
                  first.hasPrefix(markerText), first.hasSuffix(";"), first.utf8.count < 512 << 10 else { return nil }
            return first.dropFirst(markerText.count).dropLast()
        }
        if entries.count == 1, let data = try? JSONSerialization.jsonObject(with:Data(entries[0].utf8)) as? JSON,
           data.str("target") == href, data.str("user_id") == String(path.1), data.str("id") == String(path.2) {
            guard data["blocked"] as? Bool != true, data["truncated"] as? Bool != true else { return nil }
            dates = data
        }
    }

    fileprivate func capture(_ input:Clip, markdown:MarkdownDOM) throws -> Clip {
        var clip = input
        try body.select("script,style,noscript,iframe,object,form,svg,template,[hidden],[aria-hidden=true],.commentContainer").remove()
        clip.markdown = try markdown.render(body).trimmingCharacters(in:.whitespacesAndNewlines)
        guard !clip.markdown.isEmpty else {
            clip.bodyResult = .failed
            clip.warnings = ["帖子正文尚未加载，请从已打开的单帖分享。"]
            return clip
        }
        clip.assets = markdown.assets
        clip.title = try detail.select(".detail > h3").first()?.text().blankNil ?? clip.title
        clip.author = byline.field("data-name")
        clip.handle = key.components(separatedBy:"/").first
        if let path = byline.field("href"), path.wholeMatch(of:#//[A-Za-z0-9_-]{1,80}/#) != nil {
            clip.profile = markdown.resolve(path)
        }
        func timestamp(_ field:String) -> Date? {
            let value = dates.str(field)
            guard value.wholeMatch(of:#/[1-9][0-9]{12}/#) != nil, let n = Double(value) else { return nil }
            return Date(timeIntervalSince1970:n/1000)
        }
        if let date = timestamp("created_at") {
            clip.published = date
            clip.publishedText = dates.str("created_at")
        }
        clip.modified = timestamp("edited_at")
        clip.bodyResult = .saved
        return clip
    }
}

private final class MarkdownDOM {
    var assets: [Asset] = []
    let base: URL?
    init(base:URL?) { self.base = base }
    func resolve(_ raw: String?) -> String? {
        guard let raw, let url = URL(string:raw,relativeTo:base)?.absoluteURL, url.web else { return nil }
        return url.absoluteString
    }
    func add(_ raw:String?, _ role:Role, _ caption:String?) -> String? {
        guard let source = resolve(raw), assets.count < 150 else { return nil }
        if !assets.contains(where: { $0.source == source && $0.role == role }) {
            assets.append(Asset(role:role,order:assets.count,source:source,caption:caption))
        }
        return source
    }
    func render(_ node:Node, depth:Int = 0) throws -> String {
        guard depth < 96 else { throw Problem("页面层级过深，请分享选中文字。") }
        if let text = node as? TextNode {
            return text.getWholeText().replacingOccurrences(of:#"\s+"#,with:" ",options:.regularExpression)
                .replacingOccurrences(of:"<",with:"&lt;")
        }
        guard let e = node as? Element else { return "" }
        let tag = e.tagName().lowercased()
        func children(_ root:Node) throws -> String {
            try root.getChildNodes().map { try render($0,depth:depth+1) }.joined()
        }
        switch tag {
        case "br": return "  \n"
        case "hr": return "\n\n---\n\n"
        case "img":
            let alt = e.field("alt") ?? ""
            if e.hasClass("feed-emoji"), PageAdapter.forURL(base).name == "酷安" {
                return alt.replacingOccurrences(of:"<",with:"&lt;")
            }
            let source = e.archivedPictureSource(page:base)
            var role:Role = .image
            if e.hasClass("img-item"), PageAdapter.forURL(base).name == "小黑盒",
               let raw = source, let image = URL(string:raw), image.host == "imgheybox.max-c.com",
               image.path.hasPrefix("/web/bbs/"), image.deletingPathExtension().lastPathComponent == "thumb" {
                role = .thumbnail
            }
            guard let url = add(source,role,alt) else { return alt.replacingOccurrences(of:"<",with:"&lt;") }
            return "![\(BundleIO.imageLabel(alt))](\(url))"
        case "video":
            _ = add(e.field("poster"),.cover,nil)
            _ = add(e.field("src") ?? (try? e.select("source").first()?.attr("src")),.video,nil)
            return ""
        case "pre":
            let code = try e.text(trimAndNormaliseWhitespace:false)
            var fence = "~~~"
            while code.contains(fence) { fence.append("~") }
            return "\n\n\(fence)\n\(code)\n\(fence)\n\n"
        case "ol","ul":
            var items: [String] = []
            for li in e.children() where li.tagName() == "li" {
                let prefix = tag == "ol" ? "\(items.count + 1). " : "- "
                let content = try render(li,depth:depth+1).trimmingCharacters(in:.whitespacesAndNewlines)
                items.append(prefix + content.replacingOccurrences(of:"\n",with:"\n    "))
            }
            return "\n\n"+items.joined(separator:"\n")+"\n\n"
        case "table":
            var rows: [String] = []
            for tr in try e.select("tr") {
                let cells = try tr.children().map { try $0.text().replacingOccurrences(of:"|",with:"\\|") }
                if cells.isEmpty { continue }
                rows.append("| " + cells.joined(separator:" | ") + " |")
                if rows.count == 1 { rows.append("|" + String(repeating:" --- |",count:cells.count)) }
            }
            return "\n\n"+rows.joined(separator:"\n")+"\n\n"
        default: break
        }
        let value = try children(e)
        let clean = value.trimmingCharacters(in:.whitespacesAndNewlines)
        switch tag {
        case "h1","h2","h3","h4","h5","h6": return "\n\n" + String(repeating:"#",count:Int(tag.suffix(1)) ?? 2) + " " + clean + "\n\n"
        case "p","section","div","figure","figcaption": return clean.isEmpty ? "" : "\n\n"+clean+"\n\n"
        case "blockquote": return "\n\n> " + clean.replacingOccurrences(of:"\n",with:"\n> ") + "\n\n"
        case "a":
            guard let address = resolve(e.field("href")) else { return value }
            if value.contains("![") {
                // Keep the navigation target separate from the local picture.
                return value + "\n\n[查看链接](\(address))"
            }
            return "[\(value)](\(address))"
        case "strong","b": return "**"+value+"**"
        case "em","i": return "*"+value+"*"
        case "code": return "\u{60}"+value+"\u{60}"
        default: return value
        }
    }
}
