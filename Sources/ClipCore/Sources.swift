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
    let name: String
    let hosts: [String]
    let idPattern: String
    let body: String
    let comment: String
    var version: String { "dom/1.2" }
    var abilities: [String:Support] {
        ["正文":.partial, "元数据":.partial, "图片":.partial, "视频文件":.unavailable,
         "评论":.partial, "回复":.partial, "分页":.unavailable, "授权":.permission,
         "导出":.partial, "保留":.partial]
    }
    static let sites: [Self] = [
        .init(name:"小红书", hosts:["xiaohongshu.com","xhslink.com"], idPattern:"/(?:explore|discovery/item)/([a-zA-Z0-9]+)",
              body:"#detail-desc, .note-content", comment:".comment-item[id], .comment-item[data-comment-id]"),
        .init(name:"酷安",hosts:["coolapk.com","coolapk.cn"],idPattern:"/feed/([0-9]+)",
              body:".feed-detail, .feed-message",comment:".reply-item[data-id]"),
        .init(name:"小黑盒",hosts:["xiaoheihe.cn","heybox.cn"],idPattern:"/(?:link|bbs|share/detail)/([0-9]+)",
              body:".article-content, .post-content",comment:".comment-item[data-id]"),
        .init(name:"抖音",hosts:["douyin.com","iesdouyin.com"],idPattern:"/(?:video|note)/([0-9]+)",
              body:"[data-e2e=video-desc], .video-info",comment:"[data-e2e=comment-item][data-id]"),
        .init(name:"YouTube",hosts:["youtube.com","youtu.be"],idPattern:"/(?:shorts/|embed/)?([\\w-]{11})(?:/|$)",
              body:"#description-inline-expander, #description",comment:"ytd-comment-view-model[data-id]"),
        .init(name:"X",hosts:["x.com","twitter.com"],idPattern:"/status/([0-9]+)",
              body:"article[data-testid=tweet]",comment:"article[data-comment-id]"),
        .init(name:"Instagram",hosts:["instagram.com"],idPattern:"/(?:p|reel|tv)/([\\w-]+)",
              body:"article",comment:"li[data-comment-id]"),
        .init(name:"Facebook",hosts:["facebook.com","fb.watch"],idPattern:"/(?:posts|videos|reel)/([0-9]+)",
              body:"[data-ad-preview=message]",comment:"[role=article][data-comment-id]")
    ]
    static let web = Self(name:"网页",hosts:[],idPattern:"",body:"article, main, [role=main]",comment:"[itemprop=comment][id]")
    static func forURL(_ url: URL?) -> Self {
        let host = url?.host?.lowercased() ?? ""
        return sites.first { $0.hosts.contains { host == $0 || host.hasSuffix("." + $0) } } ?? web
    }
    func contentID(_ url: URL) -> String? {
        if name == "小黑盒", let id = URLComponents(url:url,resolvingAgainstBaseURL:false)?.queryItems?.first(where:{$0.name == "link_id"})?.value,
           id.wholeMatch(of:#/[0-9]+/#) != nil { return id }
        if name == "YouTube", url.path == "/watch",
           let id = URLComponents(url:url,resolvingAgainstBaseURL:false)?.queryItems?.first(where:{$0.name == "v"})?.value,
           id.wholeMatch(of: #/[\w-]{11}/#) != nil { return id }
        guard !idPattern.isEmpty, let regex = try? NSRegularExpression(pattern:idPattern),
              let match = regex.firstMatch(in:url.path,range:NSRange(url.path.startIndex...,in:url.path)),
              let range = Range(match.range(at:1),in:url.path) else { return nil }
        return String(url.path[range])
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
        c.adapter = name + "/" + version
        c.original = original
        c.canonical = url?.absoluteString
        if let canonical = md.resolve(get("link[rel=canonical]","href")), let parsed = URL(string:canonical),
           parsed.host == url?.host, parsed.path != "/" || url?.path == "/",
           url?.query == nil || url?.query == parsed.query { c.canonical = canonical }
        c.sourceID = url.flatMap(contentID) ?? original.flatMap { URL(string:$0) }.flatMap(contentID)
        let schema = try StructuredPost(doc)
        c.title = meta("og:title") ?? get("h1") ?? get("title") ?? url?.host ?? "网页摘存"
        c.author = meta("author") ?? get("[rel=author], [itemprop=author], .author-name, .author .name")
        if let headline = schema.data.str("headline").blankNil { c.title = headline }
        c.author = c.author ?? schema.author.str("name").blankNil ?? schema.data.str("author").blankNil
        c.handle = get("[data-author-id]","data-author-id") ?? schema.author.str("identifier").blankNil
        c.profile = md.resolve(get("a[rel=author], .author a","href"))
        c.publishedText = meta("article:published_time") ?? schema.data.str("datePublished").blankNil
        if schema.data.str("@type") == "VideoObject" { c.uploadedText = schema.data.str("uploadDate").blankNil }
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
        c.modified = date(meta("article:modified_time") ?? schema.data.str("dateModified").blankNil)
        try doc.select("script,style,noscript,nav,aside,footer,form,iframe,object,svg,template,[hidden],[aria-hidden=true]").remove()
        var visible: [Comment] = []
        let nodes = try doc.select(comment + ", [data-comment-id]")
        for node in nodes {
            let id = node.field("data-comment-id") ?? node.field("data-id") ?? node.field("id")
            let text = get(".content, .reply-content, [itemprop=text], [data-comment-body]",nil,node)
            if let id, let text {
                var item = Comment(id:id,parent:node.field("data-parent-id"),author:get(".name, .author, [itemprop=author]",nil,node),
                                   content:text,time:get("time","datetime",node),source:url?.absoluteString)
                item.likes = node.field("data-likes").flatMap(Int.init)
                item.replies = node.field("data-replies").flatMap(Int.init)
                visible.append(item)
            }
        }
        if mode == .authorized || mode == .first { visible += schema.comments(source:url?.absoluteString) }
        try nodes.remove()
        // A social <main> often contains unrelated suggested posts. Bind to an individual post.
        let candidates = try doc.select(body)
        let articles = try doc.select("article")
        var root = candidates.first()
        if name == "网页" {
            root = articles.first() ?? root ?? doc.body()
        } else if candidates.size() > 1 {
            root = nil
            if name == "X", let id = c.sourceID {
                root = try candidates.first { try !$0.select("a[href*='/status/\(id)']").isEmpty() }
            }
        } else if root == nil && articles.size() == 1 && ["小红书","酷安","小黑盒"].contains(name) {
            root = articles.first()
        }
        if let root, c.publishedText == nil {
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
        c.published = date(c.publishedText)
        (c.comments,c.coverage) = await Comments.collect(mode:mode,limit:limit,budget:1) { _ in
            CommentPage(items:visible,total:displayedCount ?? get("[data-comment-count]","data-comment-count").flatMap(Int.init) ?? schema.data.int("commentCount"))
        }
        if mode != .none {
            c.coverage.scope = mode == .visible ? "页面节点中有标识的评论" : "页面节点及结构化数据中有标识的评论"
            c.coverage.stop = visible.isEmpty ? "未识别到可取评论" : visible.count > limit ? "达到条数上限" : "仅本页，无分页"
        }
        let pageText = try doc.body()?.text() ?? ""
        let blocked = ["页面不见了","该功能正在维护中","你访问的内容不存在","访问受限","请完成安全验证","出错了","Access Denied","Just a moment..."].contains { c.title.contains($0) || pageText == $0 }
        if blocked || (pageText.isEmpty && schema.data.isEmpty && meta("og:description") == nil) {
            c.bodyResult = .failed
            c.title = url?.host ?? "未取得页面"
            c.canonical = original
            c.warnings.append("页面不可用、需要登录或未加载，请从可访问的页面分享。")
            return c
        }
        if let root {
            c.markdown = try md.render(root).trimmingCharacters(in:.whitespacesAndNewlines)
            if !c.markdown.isEmpty { c.bodyResult = .saved }
        }
        if c.markdown.isEmpty, let body = schema.text {
            c.markdown = body
            c.bodyResult = .saved
        }
        if c.markdown.isEmpty {
            c.markdown = caption ?? meta("og:description") ?? meta("description") ?? ""
            c.bodyResult = c.markdown.isEmpty ? .unknown : .partial
            c.warnings.append(c.markdown.isEmpty ? "未取得正文，可从 Safari 分享或补充资料。" : "只取得描述，未确认正文。")
        }
        if name != "网页" {
            c.warnings.append("仅提取页面可见内容，平台完整度未经确认。")
            let media = name == "X" ? root : doc
            let selector = name == "X" ? "[data-testid=tweetPhoto] img" : ".swiper-slide img, .image-list img"
            if let media, ["小红书","酷安","小黑盒","抖音","X"].contains(name) {
                for img in try media.select(selector) {
                    _ = md.add(img.field("data-src") ?? img.field("src"), .image, img.field("alt"))
                }
            }
        }
        if !md.assets.contains(where: { $0.role == .image }) {
            for image in schema.images { _ = md.add(image,.image,nil) }
        }
        let thumbnail = schema.data.str("thumbnailUrl").blankNil ?? (schema.data["thumbnailUrl"] as? [String])?.first
        _ = md.add(thumbnail,.thumbnail,nil)
        if meta("og:image") != thumbnail { _ = md.add(meta("og:image"), name == "YouTube" ? .thumbnail : .cover, nil) }
        _ = md.add(get("link[rel~=icon]","href"), .icon, nil)
        _ = md.add(get(".author img, img.avatar","src"), .avatar, nil)
        _ = md.add(meta("og:video") ?? meta("og:video:secure_url") ?? meta("og:video:url"), .video, nil)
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
            guard let url = add(e.field("data-src") ?? e.field("src"),.image,alt) else { return alt }
            return "![\(alt)](\(url))"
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
        case "a": return resolve(e.field("href")).map { "[\(value)](\($0))" } ?? value
        case "strong","b": return "**"+value+"**"
        case "em","i": return "*"+value+"*"
        case "code": return "\u{60}"+value+"\u{60}"
        default: return value
        }
    }
}
