import Foundation
import Intake
import SwiftSoup

/// Opt in only for ordinary public work URLs. Never forward a query, hash,
/// unlisted video key, browser state, or the provider's embed HTML to a reader.
enum EmbedCard {
    static func request(for url:URL) -> URL? {
        guard url.web, url.scheme == "https", url.port == nil, url.fragment == nil else { return nil }
        // The public player and "copy link" forms both name a single video.
        // Never forward player settings, unlisted hashes or arbitrary parameters.
        if url.host == "player.vimeo.com", url.query == nil,
           let match = url.path.wholeMatch(of:#//video/([1-9][0-9]{0,18})/?/#),
           let work = URL(string:"https://vimeo.com/\(match.1)") {
            return request(for:work)
        }
        // Known social share parameters never leave the device in an embed
        // request. Unknown keys and unlisted-video query strings stay ineligible.
        if url.query != nil {
            let allowed:Set<String>
            switch PlatformRegistry.match(url)?.id {
            case "vimeo" where url.query == "share=copy": allowed = ["share"]
            case "x": allowed = ["s","t"]
            case "reddit": allowed = ["utm_source","utm_medium","utm_name","utm_campaign","utm_term","utm_content"]
            default: return nil
            }
            guard var parts = URLComponents(url:url,resolvingAgainstBaseURL:false),
                  let fields = parts.queryItems, !fields.isEmpty,
                  fields.allSatisfy({ allowed.contains($0.name) }) else { return nil }
            parts.query = nil
            guard let permalink = parts.url, permalink.query == nil else { return nil }
            return request(for:permalink)
        }
        let endpoint:String
        if ["www.vimeo.com","vimeo.com"].contains(url.host), url.path.wholeMatch(of:#//[0-9]+/?/#) != nil {
            endpoint = "https://vimeo.com/api/oembed.json"
        } else if ["www.tiktok.com","tiktok.com"].contains(url.host),
                  url.path.wholeMatch(of:#//@[a-zA-Z0-9_.]+/video/[0-9]+/?/#) != nil {
            endpoint = "https://www.tiktok.com/oembed"
        } else if ["x.com","twitter.com","www.x.com","www.twitter.com"].contains(url.host),
                  url.path.wholeMatch(of:#//[a-zA-Z0-9_]{1,15}/status/[0-9]{1,20}/?/#) != nil {
            endpoint = "https://publish.x.com/oembed"
        } else if ["www.reddit.com","reddit.com"].contains(url.host),
                  url.path.wholeMatch(of:#//r/[A-Za-z0-9_]+/comments/[a-z0-9]+(?:/[a-z0-9_-]+)?/?/#) != nil {
            endpoint = "https://www.reddit.com/oembed"
        } else if url.host == "gitlab.com", url.query == nil,
                  let item = url.path.wholeMatch(of:#//([a-zA-Z0-9_-][a-zA-Z0-9_.-]{0,90})/([a-zA-Z0-9_-][a-zA-Z0-9_.-]{0,90})/-/(?:issues|work_items)/([1-9][0-9]{0,12})/?/#) {
            return URL(string:"https://gitlab.com/api/v4/projects/\(item.1)%2F\(item.2)/issues/\(item.3)")
        } else if url.host == "stackoverflow.com",
                  let match = url.path.wholeMatch(of:#//(?:questions|q)/([1-9][0-9]{0,12})(?:/[a-zA-Z0-9_-]+)?/?/#) {
            return URL(string:"https://api.stackexchange.com/2.3/questions/\(match.1)?site=stackoverflow&filter=withbody")
        } else { return nil }
        var parts = URLComponents(string:endpoint)
        let value = url.absoluteString.addingPercentEncoding(withAllowedCharacters:.alphanumerics.union(CharacterSet(charactersIn:"-._~")))
        guard let value else { return nil }
        parts?.percentEncodedQuery = "url=" + value + (endpoint == "https://publish.x.com/oembed" ? "&omit_script=true&dnt=true" : "")
        return parts?.url
    }

    static func emptyDiscussion(_ data:Data) -> Bool {
        guard let html = WebAccess.decode(data), let doc = try? SwiftSoup.parse(html),
              (try? doc.title().lowercased()) == "reddit",
              (try? doc.select("script,style,noscript").remove()) != nil,
              (try? doc.select("shreddit-post,article,form,iframe,meta[property='og:description'],#challenge-stage").isEmpty()) == true
        else { return false }
        return (try? doc.body()?.text()) == ""
    }

    static func decode(_ data:Data,source:URL) -> Fetch? {
        let site = PageAdapter.forURL(source)
        guard request(for:source) != nil, let id = site.contentID(source),
              data.count <= 256 << 10, let row = try? JSONSerialization.jsonObject(with:data) as? JSON else { return nil }
        switch site.definition?.id {
        case "gitlab":
            guard row["confidential"] as? Bool == false, row.str("iid") == source.lastPathComponent,
                  let link = URL(string:row.str("web_url")), PublicWeb.allowed(link), link.host == "gitlab.com",
                  site.contentID(link) == id, let title = row.str("title").blankNil,
                  let text = row.str("description").blankNil, text.utf8.count <= 128 << 10 else { return nil }
            let author = (row["author"] as? JSON)?.str("name") ?? ""
            let head = tag("og:title",title) + tag("author",author) + tag("article:published_time",row.str("created_at"))
                + tag("article:modified_time",row.str("updated_at"))
            // Do not execute or fetch issue markup and upload links.
            let plain = text.replacingOccurrences(of:"(?s)<!--.*?-->",with:"",options:.regularExpression)
                .replacingOccurrences(of:"![",with:"!&#91;")
            guard plain.blankNil != nil else { return nil }
            let body = escaped(plain).replacingOccurrences(of:"\n",with:"<br>")
            return page(source,head:head,body:"<div id=\"gitlab-issue-description\">" + body + "</div>")
        case "x": return try? tweet(row,source:source,id:id)
        case "reddit": return try? discussion(row,source:source,id:id)
        case "stackoverflow": return try? question(row,source:source,id:id)
        default: break
        }
        guard row.str("type") == "video", row.str("provider_name").lowercased() == site.name.lowercased(),
              let title = row.str("title").blankNil else { return nil }
        let field = site.name == "TikTok" ? "embed_product_id" : "video_id"
        guard row.str(field) == id else { return nil }
        var head = tag("og:title",title) + tag("author",row.str("author_name"))
        if site.name == "Vimeo" {
            if let uri = row.str("uri").blankNil, uri != "/videos/" + id { return nil }
            head += tag("clipflow:vimeo",id) + tag("og:description",row.str("description"))
            head += tag("clipflow:uploaded",row.str("upload_date"))
            head += tag("clipflow:creator",row.str("author_url"))
        } else {
            head += tag("og:description",row.str("description").blankNil ?? title)
        }
        if let photo = URL(string:row.str("thumbnail_url")), PublicWeb.allowed(photo) {
            head += tag("og:image",photo.absoluteString)
        }
        return page(source,head:head)
    }
}

extension EmbedCard {
    static func escaped(_ value:String) -> String {
        value.replacingOccurrences(of:"&",with:"&amp;").replacingOccurrences(of:"<",with:"&lt;")
            .replacingOccurrences(of:">",with:"&gt;").replacingOccurrences(of:"\"",with:"&quot;")
    }

    static func tag(_ key:String,_ value:String) -> String {
        value.isEmpty ? "" : "<meta property=\"\(key)\" content=\"\(escaped(value))\">"
    }

}

private extension EmbedCard {
    static func page(_ source:URL,head:String,body:String = "") -> Fetch {
        let html = "<html><head>" + head + "</head><body>" + body + "</body></html>"
        return Fetch(data:Data(html.utf8),finalURL:source,type:"application/json")
    }

    /// The provider returns an embed. Only copy the words and byline of the bound post.
    static func tweet(_ row:JSON,source:URL,id:String) throws -> Fetch? {
        let author = source.pathComponents[1].lowercased()
        func matches(_ link:String) -> Bool {
            guard let url = URL(string:link), PublicWeb.allowed(url), ["x.com","twitter.com"].contains(url.host) else { return false }
            return url.path.lowercased() == "/\(author)/status/\(id)"
        }
        guard ["X","Twitter"].contains(row.str("provider_name")), row.str("type") == "rich",
              matches(row.str("url")), let name = row.str("author_name").blankNil,
              let profile = URL(string:row.str("author_url")), PublicWeb.allowed(profile),
              ["x.com","twitter.com"].contains(profile.host), profile.path.lowercased() == "/" + author else { return nil }
        let quote = try SwiftSoup.parseBodyFragment(row.str("html")).select("blockquote.twitter-tweet")
        guard quote.size() == 1 else { return nil }
        try quote.select("script,style,iframe,blockquote blockquote").remove()
        let posts = try quote.select("blockquote.twitter-tweet > p")
        let dates = try quote.select("blockquote.twitter-tweet > a[href]").filter { matches($0.field("href") ?? "") }
        guard posts.size() == 1, let text = try posts.first()?.text().blankNil, dates.count == 1 else { return nil }
        var head = tag("author",name) + tag("og:title",String(text.prefix(100)))
        head += tag("article:published_time",try dates[0].text())
        return page(source,head:head,body:"<article data-testid=\"tweet\"><p>\(escaped(text))</p></article>")
    }

    /// A Reddit embed often contains no post body. Keep a partial source card only.
    static func discussion(_ row:JSON,source:URL,id:String) throws -> Fetch? {
        let community = source.pathComponents[2]
        guard row.str("provider_name").lowercased() == "reddit", row.str("type") == "rich",
              let title = row.str("title").blankNil, let author = row.str("author_name").blankNil else { return nil }
        let doc = try SwiftSoup.parseBodyFragment(row.str("html"))
        let quotes = try doc.select("blockquote.reddit-embed-bq")
        guard quotes.size() == 1, let link = try quotes.select("a[href]").first(),
              let url = link.field("href").flatMap(URL.init(string:)), PublicWeb.allowed(url),
              ["www.reddit.com","reddit.com"].contains(url.host),
              url.pathComponents.count == 5 || url.pathComponents.count == 6,
              url.pathComponents.prefix(5).map({ $0.lowercased() }) == ["/","r",community.lowercased(),"comments",id],
              try link.text().blankNil == title else { return nil }
        // A creator's public profile is optional. Rebuild the profile anchor
        // from its matching path and visible label, never copy embed markup.
        var profile = ""
        let writers = try quotes.select("a[href]").array().filter {
            $0.field("href").flatMap(URL.init(string:))?.path.hasPrefix("/user/") == true
        }
        if writers.count == 1, let node = writers.first, let address = node.field("href").flatMap(URL.init(string:)),
           PublicWeb.allowed(address), address.port == nil, address.fragment == nil, address.query == nil,
           ["reddit.com","www.reddit.com"].contains(address.host),
           let path = address.path.wholeMatch(of:#//user/([a-zA-Z0-9_-]{1,32})/?/#),
           String(path.1).lowercased() == author.lowercased(), try node.text().lowercased() == "u/" + author.lowercased() {
            profile = "<a rel=\"author\" data-author-id=\"\(path.1)\" href=\"\(escaped(address.absoluteString))\"></a>"
        }
        return page(source,head:tag("og:title",title) + tag("author",author) + tag("og:description","r/" + community),body:profile)
    }

    static func question(_ row:JSON,source:URL,id:String) throws -> Fetch? {
        guard row["error_id"] == nil, let items = row["items"] as? [JSON], items.count == 1,
              let question = items.first, question.str("question_id") == id,
              let url = URL(string:question.str("link")), url.host == "stackoverflow.com", PublicWeb.allowed(url),
              PageAdapter.forURL(url).contentID(url) == id,
              let title = question.str("title").blankNil, let raw = question.str("body").blankNil,
              let owner = question["owner"] as? JSON, let author = owner.str("display_name").blankNil,
              let licence = question.str("content_license").wholeMatch(of:#/CC BY-SA (2\.5|3\.0|4\.0)/#),
              let body = try SwiftSoup.clean(raw,url.absoluteString,Whitelist.relaxed())?.blankNil else { return nil }
        let name = try Entities.unescape(author)
        var head = tag("og:title",try Entities.unescape(title)) + tag("author",name)
        for (key,field) in [("creation_date","article:published_time"),("last_edit_date","article:modified_time")] {
            if let seconds = question.int(key), seconds > 0 {
                head += tag(field,ISO8601DateFormatter().string(from:Date(timeIntervalSince1970:Double(seconds))))
            }
        }
        var by = escaped(name)
        if let profile = URL(string:owner.str("link")), profile.host == "stackoverflow.com",
           PublicWeb.allowed(profile), profile.path.hasPrefix("/users/") {
            by = "<a rel=\"author\" href=\"\(escaped(profile.absoluteString))\">\(by)</a>"
        }
        let credit = """
        <p>问题来自 <a href="\(escaped(url.absoluteString))">Stack Overflow</a> · \(by) ·
        <a href="https://creativecommons.org/licenses/by-sa/\(licence.1)/">\(licence.0)</a> · 已转换为 Markdown</p>
        """
        return page(source,head:head,body:"<div id=\"question\"><div class=\"s-prose\">\(body)\(credit)</div></div>")
    }
}

/// The API can impose method-wide backoff. Concurrent and repeated requests
/// fall back to the normal page instead of retrying the API.
actor QuestionBudget {
    static let shared = QuestionBudget()
    private var pending = false
    private var next = Date.distantPast
    private var recent = [String:Date]()

    func begin(_ path:String,now:Date = Date()) -> Bool {
        recent = recent.filter { $0.value > now }
        guard !pending, next <= now, recent[path] == nil else { return false }
        pending = true
        recent[path] = now.addingTimeInterval(60)
        return true
    }

    func finish(_ data:Data?,now:Date = Date()) {
        pending = false
        guard let data, let row = try? JSONSerialization.jsonObject(with:data) as? JSON else {
            next = now.addingTimeInterval(60)
            return
        }
        let seconds = max(row.int("backoff") ?? 0,row.int("quota_remaining") == 0 ? 86400 : 0)
        next = now.addingTimeInterval(Double(seconds))
    }
}
