import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
import Intake

public struct Fetch {
    public var data: Data
    public var finalURL: URL
    public var type: String
    var redirectedID: String?
}
public protocol WebClient {
    func get(_ url: URL, image: Bool) async throws -> Fetch
    func picture(_ url: URL, page: URL?) async throws -> Fetch
}
public extension WebClient {
    func picture(_ url: URL, page: URL?) async throws -> Fetch { try await get(url,image:true) }
}
public struct PublicWeb: WebClient {
    public init() {}
    static func allowed(_ url: URL) -> Bool {
        guard url.web, url.scheme == "https", let host = url.host?.lowercased(),
              host.contains("."), !host.hasSuffix(".local"), !host.hasSuffix(".localhost"),
              url.port == nil || url.port == 443, !host.contains(".."), !host.contains("%"),
              ![".internal",".lan",".home",".home.arpa",".localdomain",".onion"].contains(where:host.hasSuffix),
              host.last?.isLetter == true else { return false }
        return true
    }
    // A short link can redirect through the real post and then to an app-only
    // notice. Keep just the stable identifier, never intermediate query strings.
    actor Route {
        private var site: PageAdapter?
        private let image: Bool
        private(set) var id: String?
        private var hops = 0
        init(start: URL, image: Bool) {
            self.image = image
            let origin = PageAdapter.forURL(start)
            site = !image && origin.definition != nil ? origin : nil
            id = site?.contentID(start)
        }
        func accepts(_ url: URL) -> Bool {
            hops += 1
            guard hops <= 8, PublicWeb.allowed(url), PlatformRegistry.match(url)?.acceptsNetwork(url) != false else { return false }
            let destination = PageAdapter.forURL(url)
            // A neutral URL shortener acquires a source only after the first
            // recognised redirect. Keep it bound on the remaining hops.
            if site == nil && !image && destination.definition != nil { site = destination }
            guard let site else { return true }
            guard destination.name == site.name else { return false }
            if let next = site.contentID(url) {
                guard id == nil || id == next else { return false }
                id = next
            }
            return true
        }
    }
    final class Redirects: NSObject, URLSessionTaskDelegate {
        let route: Route
        let follow: Bool
        init(_ route: Route, follow:Bool = true) { self.route = route; self.follow = follow }
        func urlSession(_ session: URLSession, task: URLSessionTask,
            willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest,
            completionHandler: @escaping (URLRequest?) -> Void) {
            guard follow, let url = request.url else { completionHandler(nil); return }
            var next = request
            if url.host != response.url?.host { next.setValue(nil,forHTTPHeaderField:"Referer") }
            if PlatformRegistry.isKuaishouShare(url) {
                guard url.scheme == "https", PageAdapter.forURL(url).contentID(url) != nil else {
                    completionHandler(nil)
                    return
                }
                // Keep the provider's Location in this ephemeral session only.
                // The public result below excludes the redirect query.
            }
            Task {
                guard await route.accepts(url), await WebAccess.publicHost(url) else { completionHandler(nil); return }
                completionHandler(next)
            }
        }
    }
    public func get(_ url: URL, image: Bool) async throws -> Fetch {
        if !image, let article = PageAdapter.publicArticle(url) {
            return try await fetch(article,image:false,page:nil)
        }
        if !image, let endpoint = PublicFeed.request(for:url) {
            // A rotating feed can miss an older article. Only ever retry the original URL.
            do {
                let reply = try await fetch(endpoint,image:false,page:nil,feed:true)
                if let entry = PublicFeed.decode(reply.data,source:url) { return entry }
            } catch { try Task.checkCancellation() }
        }
        guard !image, let target = EmbedCard.request(for:url) else {
            return try await fetch(url,image:image,page:nil)
        }
        var fallback:Fetch?
        if target.host == "www.reddit.com", url.pathComponents.count > 5 {
            // A short /comments/<id> permalink goes straight to oEmbed.
            // For full slugs, prefer the actual thread. A successful empty app shell can use the
            // public card. Do not follow access failures with another request.
            let page = try await fetch(url,image:false,page:nil)
            guard page.finalURL == url, EmbedCard.emptyDiscussion(page.data) else { return page }
            fallback = page
        }
        let limited = target.host == "api.stackexchange.com"
        if limited, !(await QuestionBudget.shared.begin(target.path)) {
            return try await fetch(url,image:false,page:nil)
        }
        do {
            let data = try await fetch(target,image:false,page:nil,metadata:true)
            if limited { await QuestionBudget.shared.finish(data.data) }
            if let result = EmbedCard.decode(data.data,source:url) { return result }
        } catch {
            if limited { await QuestionBudget.shared.finish(nil) }
            try Task.checkCancellation()
        }
        if let fallback { return fallback }
        return try await fetch(url,image:false,page:nil)
    }
    public func picture(_ url: URL, page: URL?) async throws -> Fetch {
        try await fetch(url,image:true,page:page)
    }
    static func pictureRequest(_ source: URL, page: URL?) -> URLRequest {
        var request = URLRequest(url:source,timeoutInterval:20)
        guard let page, page.web, page.port == nil, page.scheme == "https", let host = page.host?.lowercased(),
              source.web, source.port == nil, let cdn = source.host?.lowercased() else { return request }
        let cool = ["coolapk.com","www.coolapk.com"].contains(host) &&
            ["image.coolapk.com","avatar.coolapk.com"].contains(cdn)
        let red = ["xiaohongshu.com","www.xiaohongshu.com"].contains(host) && cdn.hasSuffix(".xhscdn.com")
        let box = ["www.xiaoheihe.cn","xiaoheihe.cn","api.xiaoheihe.cn"].contains(host) &&
            ["imgheybox1.max-c.com","imgheybox.max-c.com","heyboxbj.max-c.com","cdn.max-c.com"].contains(cdn)
        let netease = ["m.163.com","www.163.com"].contains(host) && cdn == "dingyue.ws.126.net"
        guard cool || red || box || netease else { return request }
        if source.scheme == "http", var parts = URLComponents(url:source,resolvingAgainstBaseURL:false) {
            parts.scheme = "https"
            request.url = parts.url
        }
        request.setValue("https://" + host + "/",forHTTPHeaderField:"Referer")
        request.setValue("ClipFlow/1.0 (iOS) Mobile",forHTTPHeaderField:"User-Agent")
        return request
    }
    /// Keep response bodies, credentials and URLs out of user-facing failures.
    /// The caller can retain the share text and original link for a later retry.
    static func requireSuccess(_ response:URLResponse) throws -> HTTPURLResponse {
        guard let http = response as? HTTPURLResponse else { throw Problem("未收到网页响应，请稍后重试。") }
        switch http.statusCode {
        case 200...299: return http
        case 300...399: throw Problem("无法确认跳转后的作品，请从 Safari 分享最终打开的原页。")
        case 401,403: throw Problem("来源限制访问。如有阅读权限，请从 Safari 分享可见内容。")
        case 404,410: throw Problem("来源未找到这条内容，请检查链接或补充已保存的网页。")
        case 429: throw Problem("来源暂时限制请求频率，请稍后重试。")
        case 451: throw Problem("此来源当前无法提供该内容，已保留原始链接。")
        case 500...599: throw Problem("来源服务暂时不可用，请稍后重试。")
        default: throw Problem("来源未接受请求，请检查链接或分享可见内容。")
        }
    }

    public func preview(_ lookup: TraktLookup) async throws -> TraktLookup.Summary {
        let request = lookup.request
        guard let url = request.url, url.host == "api.trakt.tv" else { throw Problem("无效的 Trakt 请求。") }
        let reply = try await fetch(url,image:false,page:nil,metadata:true,trakt:lookup)
        try Task.checkCancellation()
        return try lookup.summary(reply.data)
    }

    private func fetch(_ source: URL, image: Bool, page: URL?, metadata:Bool = false, feed:Bool = false,
                       trakt: TraktLookup? = nil) async throws -> Fetch {
        var request = trakt?.request ?? (image ? Self.pictureRequest(source,page:page) : URLRequest(url:source,timeoutInterval:20))
        guard let url = request.url, Self.allowed(url), PlatformRegistry.match(url)?.acceptsNetwork(url) != false else { throw Problem("仅自动加载公开 HTTPS 页面，请从 Safari 分享正文。") }
        guard await WebAccess.publicHost(url) else { throw Problem("地址无法解析或不是公共网络地址。") }
        try Task.checkCancellation()
        let filing = !image && !metadata && PublicFiling.accepts(url)
        let accept = feed ? PublicFeed.types.joined(separator:", ") : filing ? "application/pdf" : "text/html, application/xhtml+xml"
        request.setValue(metadata ? "application/json" : image ? "image/*" : accept, forHTTPHeaderField:"Accept")
        if !image, PageAdapter.forURL(url).domestic {
            request.setValue("ClipFlow/1.0 (iOS) Mobile", forHTTPHeaderField:"User-Agent")
        }
        let config = URLSessionConfiguration.ephemeral
        config.httpShouldSetCookies = false
        config.urlCredentialStorage = nil
        config.timeoutIntervalForResource = 40
        let route = Route(start:url,image:image)
        if trakt != nil { config.urlCache = nil }
        let session = URLSession(configuration:config,delegate:Redirects(route,follow:!feed && trakt == nil),delegateQueue:nil)
        defer { session.invalidateAndCancel() }
        let limit = feed ? PublicFeed.limit : metadata ? 256 << 10 : image ? 20 << 20 : 5 << 20
        #if os(Linux)
        let (data,response) = try await session.data(for:request)
        let http = try Self.requireSuccess(response)
        #else
        let (stream,response) = try await session.bytes(for:request)
        let http = try Self.requireSuccess(response)
        guard response.expectedContentLength <= limit else { throw Problem("资源过大，请手动导入。") }
        var data = Data()
        for try await byte in stream {
            guard data.count < limit else { throw Problem("资源过大，请手动导入。") }
            data.append(byte)
        }
        #endif
        guard data.count <= limit else { throw Problem("资源过大，请手动导入。") }
        guard !data.isEmpty else { throw Problem("来源没有返回内容，请从 Safari 分享可见页面。") }
        guard let final = response.url, Self.allowed(final),
              let mime = response.mimeType, feed ? (http.statusCode == 200 && PublicFeed.types.contains(mime) && final == url) :
                metadata ? (mime == "application/json" && final == url && (trakt == nil || http.statusCode == 200)) : image ? mime.hasPrefix("image/") :
                filing ? (http.statusCode == 200 && mime == "application/pdf" && final == url) : ["text/html","application/xhtml+xml"].contains(mime)
        else { throw Problem("来源响应的地址或文件类型不符合预期，请用 Safari 分享已打开的页面。") }
        let resolved = PlatformRegistry.isKuaishouShare(final) ? PageAdapter.pageRequest(final) : final
        return Fetch(data:data, finalURL:resolved, type:mime, redirectedID:await route.id)
    }
}

public struct Options: Codable {
    public var pictures = true
    public var preferLargeRedImages:Bool?
    public var mode: CommentMode = .none
    public var limit = 50
    private var pageLimit: Int?
    public var commentPageBudget: Int {
        get { min(8,max(1,pageLimit ?? 3)) }
        set { pageLimit = min(8,max(1,newValue)) }
    }
    public var sourceOnly = false
    public init() {}
}
public struct OfflineReport:Sendable {
    public let files:Int
    public let bytes:Int64
    public let unavailable:Int
    public let comments:Int
    public let hasBody:Bool
}

public actor Library {
    public nonisolated let inbox: Inbox
    private var root: URL { inbox.root.at("Library") }
    let web: WebClient
    private var working = Set<UUID>()
    public init(inbox: Inbox, web: WebClient = PublicWeb()) { self.inbox = inbox; self.web = web }
    public nonisolated func draft(_ id: UUID) -> URL { inbox.folder(id).at("draft") }
    public nonisolated func saved(_ id: UUID) -> URL { inbox.root.at("Library").at(id.uuidString) }
    private func personal(_ id: UUID) -> URL { inbox.root.at("Personal").at(id.uuidString + ".json") }
    public func annotate(_ c: Clip) throws {
        try inbox.root.at("Personal").mkdir()
        try c.personal.persist(to:personal(c.item))
    }
    @discardableResult public func updatePersonal(_ item:UUID, change:(inout Personal) throws -> Void) throws -> Personal {
        try recoverPendingBackup()
        let file = personal(item)
        var value:Personal
        if fm.fileExists(atPath:file.path) { value = try file.read(Personal.self) }
        else if let c = try entries().first(where: { $0.item == item }) { value = c.personal }
        else { throw Problem("未找到这份收藏。") }
        let old = value
        try change(&value)
        if value != old {
            try file.deletingLastPathComponent().mkdir()
            try value.persist(to:file)
        }
        return value
    }

    public func entries() throws -> [Clip] {
        let result = try readableEntries()
        guard result.unreadable.isEmpty else { throw Problem("有收藏损坏，已暂停写入。请从备份恢复，原件仍保留。") }
        return result.clips
    }

    // Only the browsing path may skip a damaged item. Backup, sync, duplicate
    // checks and destructive operations must still see a complete library.
    public func readableEntries() throws -> (clips:[Clip], unreadable:[UUID]) {
        try recoverPendingBackup()
        try root.mkdir()
        let dirs = try fm.contentsOfDirectory(at:root,includingPropertiesForKeys:nil,options:.skipsHiddenFiles)
        var list: [Clip] = []
        var unreadable = [UUID]()
        for dir in dirs {
            guard let id = UUID(uuidString:dir.lastPathComponent) else { continue }
            do {
                var c = try dir.at("metadata.json").read(Clip.self)
                guard c.id == id else { throw BundleIO.invalid }
                c.comments = try dir.at("comments.json").read([Comment].self)
                if fm.fileExists(atPath:personal(c.item).path) { c.personal = try personal(c.item).read(Personal.self) }
                list.append(c)
            } catch { unreadable.append(id) }
        }
        // Old versions had no collection dates. Derive bounds in memory; never
        // rewrite historical metadata, dates or checksums just because it was read.
        let groups = Dictionary(grouping:list.indices,by:{ list[$0].item })
        for indices in groups.values {
            guard let first = indices.map({ list[$0].firstSaved }).min(),
                  let last = indices.map({ list[$0].lastSaved }).max() else { continue }
            for i in indices {
                list[i].personal.firstCollectedAt = first
                list[i].personal.lastCollectedAt = last
            }
        }
        return (list.sorted { $0.captured > $1.captured }, unreadable)
    }
    public func purgeTrash(_ item:UUID) throws {
        let rows = try entries().filter { $0.item == item }
        guard !rows.isEmpty, rows.allSatisfy(\.isTrashed) else { throw Problem("请先将收藏移到回收站。") }
        // Delete the version used by an edit last, so interruption never orphans that edit.
        let owner = rows.first?.personal.bodySnapshot
        for row in rows.filter({ $0.id != owner }) + rows.filter({ $0.id == owner }) {
            try deleteSnapshot(row.id)
        }
    }
    public func deleteSnapshot(_ id:UUID) throws {
        let current = try entries()
        guard let clip = current.first(where:{ $0.id == id }) else { return }
        if clip.personal.bodySnapshot == id, clip.personal.bodyOverride != nil,
           current.contains(where:{ $0.item == clip.item && $0.id != id }) {
            throw Problem("这份快照关联人工编辑的正文，请保留它或先还原正文。")
        }
        let trash = root.at(".removing-" + UUID().uuidString)
        try fm.moveItem(at:saved(id),to:trash)
        try fm.removeItem(at:trash)
        if !current.contains(where:{ $0.id != id && $0.item == clip.item }) {
            let notes = personal(clip.item)
            if fm.fileExists(atPath:notes.path) { try fm.removeItem(at:notes) }
        }
    }

    public func preview(_ id: UUID) throws -> Clip? {
        let previous = inbox.folder(id).at(".previous")
        if !fm.fileExists(atPath:draft(id).path), fm.fileExists(atPath:previous.path) {
            try fm.moveItem(at:previous,to:draft(id))
        }
        let path = draft(id).at("preview.json")
        guard fm.fileExists(atPath:path.path) else { return nil }
        let value = try path.read(Clip.self)
        guard value.id == id else { throw BundleIO.invalid }
        return value
    }
    public func discard(_ id: UUID) throws {
        guard !working.contains(id) else { throw Problem("正在提取，请稍后再试。") }
        try fm.removeItem(at:inbox.folder(id))
    }

    /// Start a second receipt. The first input and any readable snapshot stay intact.
    /// This is an explicit user-supplied page, not a fetch using the browser's session.
    @discardableResult public func supplement(_ clip: Clip, page file: URL) throws -> UUID {
        guard let original = clip.original, let source = URL(string:original), source.web,
              file.isFileURL, ["htm","html"].contains(file.pathExtension.lowercased()),
              try file.bytes <= 5 << 20 else { throw Problem("请选择不超过 5 MiB 的 HTML 网页。") }
        guard let html = WebAccess.decode(try Data(contentsOf:file)), html.blankNil != nil else { throw Problem("网页为空，请换一份文件。") }
        if let page = try PageAdapter.importedPostURL(html) {
            let adapter = PageAdapter.forURL(page)
            guard adapter.name == clip.platform,
                  adapter.definition?.id != "quora" || (source.host == page.host && source.path == page.path),
                  clip.sourceID == nil || adapter.contentID(page) == clip.sourceID
            else { throw Problem("网页标明的来源或帖子编号不同，请作为独立文件导入。") }
        }
        let receipt = try inbox.start()
        receipt.input.link = original
        receipt.input.text = clip.sharedText ?? original
        receipt.input.html = html
        receipt.input.suppliedPage = true
        receipt.input.forceVersion = true
        receipt.input.resolvedPostID = clip.sourceID
        return try receipt.commit()
    }

    public func prepare(_ input: Input, options: Options = Options(), explicit:Bool = false,
                        recognize: (@Sendable (URL) throws -> String)? = nil) async throws -> Clip {
        guard !input.isSharedArchive else { throw Problem("请在收录中确认恢复 ZIP。") }
        guard working.insert(input.id).inserted else { throw Problem("正在处理，请稍后再试。") }
        defer { working.remove(input.id) }
        let temp = inbox.folder(input.id).at("." + UUID().uuidString)
        try temp.at("assets").mkdir()
        defer { try? fm.removeItem(at:temp) }
        if let repair = input.repair {
            var result = try await repairSnapshot(input,kind:repair,options:options,to:temp)
            if let prior = try entries().first(where:{ $0.item == result.item }) { result.personal = prior.personal }
            result.receivedAt = input.received
            result.parsedAt = Date()
            result.createdAt = nil
            return try finish(result,temp:temp)
        }
        var options = options
        if !explicit && input.forceVersion == true {
            // A requested repair must parse the supplied page even when ordinary
            // background receipts default to link-only. Explicit preview wins.
            options.sourceOnly = false
        } else if !explicit {
            if input.sourceOnly == true { options.sourceOnly = true }
            else if !options.sourceOnly, try captureAsLinkOnly(input) { options.sourceOnly = true }
        }
        var c = Clip()
        let link = input.link.flatMap { URL(string:$0) }
        c.original = input.link
        c.canonical = input.link
        c.title = link?.host ?? String(input.text.prefix(60)).blankNil ?? input.files.first ?? "新摘存"
        if let link {
            let adapter = PageAdapter.forURL(link)
            c.platform = adapter.name
            c.adapter = adapter.name + "/" + adapter.version
            c.sourceID = adapter.contentID(link)
        }
        if input.providedSource != nil {
            guard link == nil, input.html == nil, input.renderedURL == nil,
                  !input.files.contains(where: { ["htm","html"].contains(($0 as NSString).pathExtension.lowercased()) })
            else { throw Problem("主动提供的材料不能附带待提取的网页。") }
            options.sourceOnly = true
            options.pictures = false
        }
        let excerpt = input.localExcerpt == true
        let selectedOnly = input.selection?.blankNil != nil && input.html == nil && link != nil
        if excerpt || selectedOnly {
            options.sourceOnly = true
            options.pictures = false
        }
        let pin = !options.sourceOnly && input.html == nil && input.files.isEmpty ? link.flatMap(PageAdapter.sharedPin) : nil
        var html = input.html
        var document: Fetch?
        var final = input.renderedURL.flatMap { URL(string:$0) } ?? link
        var redirectID: String?
        var origin = input.suppliedPage == true ? "用户补充 HTML" : "Safari 当前页面"
        if input.renderedURL != nil { origin = "用户确认的已加载网页" }
        do {
            if let file = input.files.first, ["html","htm"].contains((file as NSString).pathExtension) {
                let source = inbox.folder(input.id).at(file)
                guard try source.bytes <= 5 << 20 else { throw Problem("HTML 文件过大。") }
                guard let decoded = WebAccess.decode(try Data(contentsOf:source)) else { throw Problem("无法识别网页编码。") }
                html = decoded
                origin = "用户导入 HTML"
            }
            let provided = PlatformRegistry.provided(input.text)
            if provided != nil || link.map({ PlatformRegistry.match($0)?.acceptsNetwork($0) == false }) == true {
                // Do not let a private HTML receipt start third-party image requests.
                options.pictures = false
            }
            if html == nil, let link, !options.sourceOnly, provided != nil || PlatformRegistry.match(link)?.acceptsNetwork(link) == false {
                options.sourceOnly = true
                c.warnings.append("此来源仅接收你主动提供的内容。可附上已打开的页面、文字或截图。")
            }
            // For an explicit image address use the bounded picture pipeline,
            // including its retry state. Never reinterpret a platform post as a file.
            let pictureLink = link.flatMap { url -> URL? in
                guard !options.sourceOnly, html == nil, pin == nil, input.files.isEmpty,
                      PlatformRegistry.match(url) == nil, PublicWeb.allowed(url),
                      ["jpg","jpeg","png","gif","webp","avif","heic","svg"].contains(url.pathExtension.lowercased())
                else { return nil }
                return url
            }
            if html == nil, let link, !options.sourceOnly, pin == nil, pictureLink == nil {
                let fetch = try await web.get(PageAdapter.pageRequest(link),image:false)
                let site = PageAdapter.forURL(link)
                if site.definition != nil {
                    guard PageAdapter.forURL(fetch.finalURL).name == site.name else { throw Problem("分享链接跳转到其他网站。") }
                    if let id = site.contentID(link), let redirected = site.contentID(fetch.finalURL), id != redirected {
                        throw Problem("分享链接跳转到另一条内容。")
                    }
                }
                redirectID = fetch.redirectedID
                final = fetch.finalURL
                if fetch.type == "application/pdf" {
                    document = fetch
                } else {
                    guard let decoded = WebAccess.decode(fetch.data) else { throw Problem("无法识别网页编码。") }
                    html = decoded
                }
                if fetch.type == "application/json" {
                    switch site.definition?.id {
                    case "gitlab": origin = "GitLab API 公开议题"
                    case "stackoverflow": origin = "Stack Exchange API 公开问题"
                    default: origin = "官方 oEmbed 公开资料"
                    }
                } else if fetch.type == "application/rss+xml" {
                    origin = site.definition?.id == "ximalaya" ? "喜马拉雅公开 RSS 专辑简介" : "Medium 公开 RSS 文章"
                } else if fetch.type == "application/atom+xml" { origin = "Product Hunt 公开 Atom 发布说明" }
                else { origin = "公开链接" }
            }
            if let file = input.files.first, input.files.count == 1, ["gpx","kml"].contains((file as NSString).pathExtension),
               input.providedSource == nil, link == nil, html == nil {
                let source = inbox.folder(input.id).at(file)
                guard try source.bytes <= TrailFile.limit, let trail = TrailFile(try Data(contentsOf:source),format:source.pathExtension) else {
                    throw Problem("请导入 8 MiB 以内、只含一条有效路线或轨迹的 GPX 1.1 或 KML 2.2 文件。原件仍可保存。")
                }
                trail.apply(to:&c)
                c.sharedText = input.text.blankNil
            } else if let pictureLink {
                c.title = String(pictureLink.lastPathComponent.prefix(160))
                c.provenance = "图片直链"
                c.sourceKind = "图片"
                c.bodyResult = .skipped
                c.assets = [Asset(role:.image,order:0,source:pictureLink.absoluteString)]
            } else if let document, let link {
                try PublicFiling.capture(document,requested:link,to:temp,clip:&c)
            } else if let html, !options.sourceOnly {
                if final == nil || input.suppliedPage == true, let declared = try PageAdapter.importedPostURL(html) {
                    final = declared
                    if PlatformRegistry.match(declared)?.acceptsNetwork(declared) == false { options.pictures = false }
                }
                let original = input.link ?? final?.absoluteString
                if let final {
                    c = try await parsePage(RenderedPage(url:final,html:html,selection:nil),original:original,
                                            options:options,network:origin == "公开链接")
                } else {
                    c = try await PageAdapter.web.parse(html:html,url:nil,original:original,mode:options.mode,limit:options.limit)
                }
                c.sourceID = c.sourceID ?? input.resolvedPostID
                c.provenance = origin
                if c.platformID == "reddit", origin == "官方 oEmbed 公开资料" {
                    c.warnings.append("仅取得官方来源卡片，社区名不是帖子正文。")
                }
            } else if let pin {
                c.title = pin.label
                c.markdown = pin.body
                c.provenance = "Google Maps 分享网址"
                c.bodyResult = .partial
                c.warnings.append("坐标和地点 ID 来自链接，没有向地图服务查询或核实地址。")
            } else if link == nil {
                c.markdown = input.text
                if !input.text.isEmpty { c.bodyResult = .saved }
            } else { c.bodyResult = .skipped }
        } catch {
            try Task.checkCancellation()
            c.bodyResult = .failed
            c.warnings.append((error as? Problem)?.message ?? "未取得网页，请检查网络、重试或从 Safari 分享已打开的页面。")
        }
        if c.bodyResult == .failed, let link {
            let source = PageAdapter.forURL(link)
            c.platform = source.name
            c.sourceID = source.contentID(link) ?? c.sourceID ?? redirectID
            if link.host == "v.kuaishou.com", let final, PlatformRegistry.isKuaishouShare(final),
               let key = source.contentID(final), key == c.sourceID {
                c.canonical = PageAdapter.pageRequest(final).absoluteString
            } else { c.canonical = input.link }
        }
        if let provided = input.providedSource {
            c.platform = provided.rawValue
            c.adapter = provided.rawValue + "/user"
            c.provenance = "本人提供的文字或附件"
            c.title = input.providedTitle?.blankNil ?? input.text.blankNil.map { String($0.prefix(60)) }
                ?? (provided.rawValue + " · 附件")
            c.markdown = Clip.sharedLiteral(input.text)
            c.bodyResult = c.markdown.blankNil == nil ? .skipped : .partial
            c.warnings.append("来源由你指定，未访问平台或核实完整性。")
        } else if link == nil, c.platform == "本机", let provided = PlatformRegistry.provided(input.text) {
            c.platform = provided.name
            c.adapter = provided.name + "/user"
            c.provenance = "用户指定来源"
        }
        if let site = PlatformRegistry.byName[c.platform] {
            c.platformID = site.id
            c.sourceKind = c.sourceKind ?? site.category(c.canonical.flatMap { URL(string:$0) } ?? link)
            if ["rednote","douyin","instagram","facebook","x"].contains(site.id),
               c.assets.contains(where:{ $0.role == .video }) { c.sourceKind = "视频" }
        }
        if c.coverage.mode == .none && options.mode != .none {
            c.coverage.mode = options.mode
            c.coverage.limit = options.limit
            c.coverage.stop = "无可解析的页面"
        }
        c.id = input.id
        c.receivedAt = input.received
        if !options.sourceOnly { c.parsedAt = Date() }
        c.selection = input.selection
        if !excerpt, let link, let text = input.text.blankNil, text != input.link {
            c.sharedText = text
            let site = PageAdapter.forURL(link)
            if !options.sourceOnly || (site.definition?.id == "kuaishou" && !selectedOnly && link.host == "v.kuaishou.com") {
                site.applyShareText(text,to:&c)
            }
        }
        if let link, let selection = input.selection?.blankNil, c.markdown.isEmpty,
           excerpt || selectedOnly || (!options.sourceOnly && c.bodyResult != .saved) {
            c.excerptOnly = true
            c.excerptSource = excerpt ? input.excerptSource : nil
            c.provenance = c.excerptSource != nil ? "转载或介绍页选文" : excerpt ? "主动摘录" : "页面选中文字"
            if excerpt || c.title == link.host || c.title == c.platform {
                let first = selection.split(whereSeparator:\.isNewline).first.map { String($0.prefix(90)) }
                c.title = (excerpt ? input.text.blankNil : nil) ?? first ?? c.title
            }
            // The selection is plain text, never a request to embed resources.
            c.markdown = selection.replacingOccurrences(of:"&",with:"&amp;")
                .replacingOccurrences(of:"<",with:"&lt;").replacingOccurrences(of:"![",with:"!&#91;")
            c.bodyResult = .partial
            c.warnings.append(c.excerptSource == nil ? "只保存了主动提供的选文，未取得完整原文。" : "选文来自你指定的另一网页，未向原帖核实内容。")
            if c.coverage.fetched == 0 { c.coverage.stop = "选文未包含可核对的评论" }
        }
        if let link, c.bodyResult == .failed, c.markdown.isEmpty, c.sharedText == nil || c.title == link.host,
           let label = PageAdapter.mapLabel(link) {
            c.title = label
            c.provenance = "分享链接中的地点或搜索词"
            c.warnings.append("名称来自网址，未取得地点详情。")
        }
        if let prior = try entries().first(where:{ $0.identity == c.identity }) {
            c.item = prior.item
            c.personal = prior.personal
            if prior.bodyResult == .saved && c.bodyResult != .saved { c.warnings.append("已有完整版本，本次仅另存快照。") }
        }
        if c.personal.firstCollectedAt == nil, let target = input.destination?.blankNil { c.personal.collection = target }
        c.bindReplyPictures()
        var total = c.assets.reduce(0) { $0 + ($1.size ?? 0) }
        var remainingText = (2 << 20) - input.text.utf8.count
        let files = input.files.enumerated().map { index,file -> (String,Role,String) in
            let ext = (file as NSString).pathExtension
            let role: Role
            switch ext {
            case "mp4","mov","m4v": role = .video
            case "vtt","srt": role = .subtitle
            case "txt","md","pdf","html","htm","gpx","kml": role = .document
            default: role = input.screenshots ? .screenshot : .image
            }
            return (file,role,"assets/\(c.assets.count + index)." + ext)
        }
        var selected = [String:String](), seen = Set<String>()
        var picturePaths = Set<String>()
        for (file,role,path) in files {
            if role.picture { picturePaths.insert(path) }
            guard let name = input.fileNames?[file] else { continue }
            selected[name] = seen.insert(name).inserted ? path : nil
        }
        var missing = 0, remote = 0, unmatchedFiles = 0
        for (file,role,path) in files {
            try Task.checkCancellation()
            let source = inbox.folder(input.id).at(file)
            let ext = source.pathExtension
            try fm.copyItem(at:source,to:temp.at(path))
            let size = try source.bytes
            total += size
            c.assets.append(Asset(role:role,order:c.assets.count,path:path,size:size,type:ext,result:.saved))
            if ["gpx","kml"].contains(ext), c.adapter != ext + "/1" {
                c.warnings.append(ext.uppercased() + " 原件含位置数据，请注意分享范围。单独导入一条路线可生成摘要。")
            }
            if role.picture, let recognize {
                do {
                    let text = try recognize(source)
                    if !text.isEmpty { c.ocr += "〔图片 \(file)〕\n" + text + "\n\n" }
                } catch let problem as Problem { if !c.warnings.contains(problem.message) { c.warnings.append(problem.message) } }
                catch { c.warnings.append("无法识别 \(file)，原图已保留。") }
            }
            if ["md","txt"].contains(ext), input.providedSource != nil {
                // Treat an owner's file exactly like pasted text, even if it
                // contains links, Markdown images, or a different source label.
                guard size <= remainingText, let plain = try? String(contentsOf:source,encoding:.utf8),
                      !plain.contains("\u{0}"), plain.blankNil != nil else {
                    c.warnings.append("已保留 \(file) 原件。正文仅收录合计不超过 2 MiB 的非空 UTF-8 文本。")
                    continue
                }
                remainingText -= size
                if c.markdown.blankNil == nil, input.providedTitle?.blankNil == nil,
                   let heading = plain.blankNil?.prefix(60).split(whereSeparator:\.isNewline).first {
                    c.title = String(heading)
                }
                if !c.markdown.isEmpty { c.markdown += "\n\n" }
                c.markdown += Clip.sharedLiteral(plain)
                c.bodyResult = .partial
            } else if ["md","txt"].contains(ext) {
                guard size <= remainingText, let text = try? String(contentsOf:source,encoding:.utf8),
                      !text.contains("\u{0}"), text.blankNil != nil else {
                    c.warnings.append("已保留 \(file) 原件。正文仅收录合计不超过 2 MiB 的非空 UTF-8 文本。")
                    continue
                }
                remainingText -= size
                if ext == "md", link == nil, c.markdown.blankNil == nil {
                    if let first = text.prefix(160).split(whereSeparator:\.isNewline).first,
                       first.hasPrefix("# "), let heading = String(first.dropFirst(2)).blankNil {
                        c.title = heading
                    } else if let name = input.fileNames?[file] {
                        c.title = (name as NSString).deletingPathExtension.blankNil ?? c.title
                    }
                }
                if ext == "md" {
                    let resolved = ReadingDocument.importAttachments(text,selected:selected,pictures:picturePaths)
                    unmatchedFiles += resolved.unmatchedFiles
                    missing += resolved.missing
                    remote += resolved.remote
                    c.markdown += "\n\n" + resolved.body
                } else {
                    c.markdown += "\n\n" + text
                }
                c.bodyResult = .saved
            }
        }
        if missing > 0 { c.warnings.append("有 \(missing) 处图片未匹配，请同时导入 Markdown 和文件名唯一的图片。") }
        if remote > 0 { c.warnings.append("有 \(remote) 处远程图片仅保留链接，未下载。") }
        if unmatchedFiles > 0 {
            c.warnings.append("有 \(unmatchedFiles) 处附件未匹配，请同时选择 Markdown 引用的文件。")
            c.bodyResult = .partial
        }
        if missing + remote > 0 {
            c.unloadedImages = (c.unloadedImages ?? 0) + missing + remote
            c.bodyResult = .partial
        }
        if options.pictures {
            c = try await downloadPictures(c,to:temp,startingAt:total,failedOnly:false)
        } else {
            for i in c.assets.indices where c.assets[i].role.picture && c.assets[i].source != nil {
                c.assets[i].result = .skipped
            }
        }
        return try finish(c,temp:temp)
    }

    private func finish(_ c: Clip, temp: URL) throws -> Clip {
        try Task.checkCancellation()
        try c.persist(to:temp.at("preview.json"))
        let destination = draft(c.id)
        let previous = inbox.folder(c.id).at(".previous")
        if fm.fileExists(atPath:destination.path) {
            if fm.fileExists(atPath:previous.path) { try fm.removeItem(at:previous) }
            try fm.moveItem(at:destination,to:previous)
        }
        do { try fm.moveItem(at:temp,to:destination) }
        catch {
            if fm.fileExists(atPath:previous.path) { try fm.moveItem(at:previous,to:destination) }
            throw error
        }
        if fm.fileExists(atPath:previous.path) { try? fm.removeItem(at:previous) }
        return c
    }
    static func isPicture(_ data:Data, _ ext:String) -> Bool {
        ext == "svg" ? PassiveSVG.accepts(data) : Receipt.rasterSuffix(data) == ext
    }
    @discardableResult public func save(_ edited:Clip, duplicates:DuplicatePolicy = .version,
                                        applyRules:Bool = false, platformTag:Bool = false, at now:Date = Date()) throws -> Clip {
        guard !working.contains(edited.id) else { throw Problem("请等预览更新完成。") }
        var clip = edited
        let known = try entries()
        if let existing = known.first(where:{ $0.id == edited.id }) {
            // Recover after an interruption between publication and receipt cleanup.
            guard existing.identity == edited.identity else { throw BundleIO.invalid }
            _ = try BundleIO.check(saved(existing.id))
            if fm.fileExists(atPath:inbox.folder(edited.id).path) { try discard(edited.id) }
            return existing
        }
        let preview = try self.preview(clip.id)
        let matches = known.filter { $0.identity == clip.identity }
        if let prior = Clip.preferred(matches) {
            guard !prior.isTrashed else { throw Problem("相同内容在回收站中，请先恢复再收录。") }
            let receipt = duplicates == .version ? nil : try inbox.load(edited.id)
            if duplicates != .version, receipt?.forceVersion != true, receipt?.repair == nil {
                guard let input = receipt, input.files.isEmpty,
                      input.selection?.blankNil == nil, edited.correction == preview?.correction,
                      edited.ocr == preview?.ocr, edited.title == preview?.title,
                      edited.personal.tags == preview?.personal.tags, edited.personal.collection == preview?.personal.collection
                else { throw Problem("重复内容包含附件、选区或你的修改。请另存为新版本，或保留预览。") }
                var kept = prior
                if duplicates == .touch {
                    let latest = max(prior.lastSaved,now)
                    kept.personal = try updatePersonal(prior.item) { $0.lastCollectedAt = latest }
                }
                try discard(edited.id)
                return kept
            }
            clip.item = prior.item
            clip.personal = prior.personal
            if let preview {
                let conflict = Problem("预览期间个人资料有变动，请先复制你的修改并刷新预览。")
                if edited.title != preview.title && prior.personal.titleOverride != preview.personal.titleOverride { throw conflict }
                for key in [\Personal.tags, \.collection] where edited.personal[keyPath:key] != preview.personal[keyPath:key] {
                    guard prior.personal[keyPath:key] == preview.personal[keyPath:key] else { throw conflict }
                    clip.personal[keyPath:key] = edited.personal[keyPath:key]
                }
            }
        } else {
            if applyRules { clip = try applyCaptureRules(to:clip) }
            if platformTag && !clip.tagNames.contains(clip.platform) {
                clip.personal.tags = (clip.tagNames + [clip.platform]).joined(separator:", ")
            }
            clip.personal.firstCollectedAt = clip.personal.firstCollectedAt ?? now
        }
        if let preview, clip.title != preview.title {
            clip.personal.titleOverride = clip.title
            clip.personal.editedAt = now
        }
        clip.createdAt = now
        clip.personal.lastCollectedAt = max(clip.personal.lastCollectedAt ?? now,now)
        let temp = root.at("." + UUID().uuidString)
        defer { try? fm.removeItem(at:temp) }
        if !fm.fileExists(atPath:saved(clip.id).path) {
            try BundleIO.write(clip,files:draft(clip.id),to:temp)
            try fm.moveItem(at:temp,to:saved(clip.id))
        } else {
            clip = try BundleIO.check(saved(clip.id))
            if fm.fileExists(atPath:personal(clip.item).path) { clip.personal = try personal(clip.item).read(Personal.self) }
        }
        try annotate(clip)
        try discard(clip.id)
        return clip
    }

    /// Do not send a stale selection after the user hid or deleted it.
    public func exportForUpload(_ selected:Clip) throws -> URL {
        try recoverPendingBackup()
        let file = personal(selected.item)
        let current = try fm.fileExists(atPath:file.path) ? file.read(Personal.self) : saved(selected.id).at("metadata.json").read(Clip.self).personal
        var expected = selected.personal
        expected.firstCollectedAt = current.firstCollectedAt
        expected.lastCollectedAt = current.lastCollectedAt
        guard !selected.isTrashed, expected == current else { throw Problem("收藏已更改，请刷新后重新选择归档内容。") }
        return try export(selected,zipped:true)
    }

    /// Verify the immutable files and apply the current personal overlay before
    /// export. Never silently replace a newer note with an old reader's copy.
    private func checkedSnapshot(_ id:UUID) throws -> Clip {
        try recoverPendingBackup()
        var value = try BundleIO.validated(saved(id),cancellable:true)
        guard value.id == id else { throw BundleIO.invalid }
        let edits = personal(value.item)
        if fm.fileExists(atPath:edits.path) {
            value.personal = try edits.read(Personal.self)
            try BundleIO.validate(value)
        }
        return value
    }

    public func verifyOffline(_ id:UUID) throws -> OfflineReport {
        let item = try checkedSnapshot(id)
        let saved = item.assets.compactMap(\.size)
        let pending = item.unloadedImages ?? 0
        guard pending >= 0, pending <= Int.max - item.assets.count else { throw BundleIO.invalid }
        return OfflineReport(files:saved.count,bytes:saved.reduce(Int64(0)) { $0 + Int64($1) },
                             unavailable:item.assets.count - saved.count + pending,
                             comments:item.comments.count,hasBody:item.displayBody.blankNil != nil)
    }

    /// Missing local files only. A single-article ZIP supplies candidate bytes,
    /// while the installed snapshot's manifest remains the source of truth.
    /// Validate everything before the first move. Each rename adds a previously
    /// absent file, so relaunching after an interruption can safely finish the rest.
    public func restoreMissingAssets(_ id:UUID, from zip:URL) throws -> Int {
        try fillMissingAssets(expected:id,from:zip)
    }

    /// Only called after explicit confirmation in the inbox. Use the validated
    /// donor's snapshot ID, then prove each file against the local manifest.
    public func repairFromSharedArchive(_ receipt:UUID) throws -> Int {
        let input = try inbox.load(receipt)
        guard input.isSharedArchive else { throw BundleIO.invalid }
        let count = try fillMissingAssets(expected:nil,from:inbox.folder(receipt).at("0.zip"))
        guard count > 0 else { throw Problem("该快照没有缺失附件。ZIP 仍在收件箱，可核对后丢弃。") }
        do { try discard(receipt) }
        catch { throw Problem("已补回附件，暂存 ZIP 未能移除。请核对后丢弃这条收件。") }
        return count
    }

    private func fillMissingAssets(expected:UUID?,from zip:URL) throws -> Int {
        guard zip.isFileURL, zip.pathExtension.lowercased() == "zip" else { throw BundleIO.invalid }
        try recoverPendingBackup()
        try root.mkdir()
        let stage = root.at("." + UUID().uuidString)
        try stage.mkdir()
        defer { try? fm.removeItem(at:stage) }
        let donor = stage.at("donor"), proof = stage.at("check")
        let incoming = try BundleIO.unpack(zip,to:donor)
        let id = incoming.id
        if let expected, expected != id { throw Problem("版本不匹配，请选择此快照导出的单篇 ZIP。") }
        let destination = saved(id)
        guard fm.fileExists(atPath:destination.path) else {
            throw Problem("本机没有该版本，请选择恢复收藏。")
        }
        let local = Set(try BundleIO.inventory(destination))

        // Use original local Markdown, metadata, comments and checksums in a
        // private scratch directory. User annotations never leave Personal/.
        try proof.mkdir()
        try fm.moveItem(at:donor.at("assets"),to:proof.at("assets"))
        for path in local.intersection(BundleIO.fixed) {
            try Task.checkCancellation()
            try fm.copyItem(at:destination.at(path),to:proof.at(path))
        }
        let current = try BundleIO.validated(proof,cancellable:true)
        guard current.id == id, current.item == incoming.item, current.identity == incoming.identity else {
            throw BundleIO.invalid
        }
        let paths = Set(current.assets.compactMap(\.path))
        let present = local.subtracting(BundleIO.fixed)
        guard present.isSubset(of:paths) else { throw BundleIO.invalid }
        let manifest = try proof.at("manifest.json").read(Manifest.self)
        for record in manifest.files where present.contains(record.path) {
            guard try Record(record.path,in:destination,cancellable:true) == record else {
                throw Problem("本机已有附件校验失败，未覆盖或补写文件。请先保留原件并核对备份。")
            }
        }
        let missing = paths.subtracting(present)
        try Task.checkCancellation()
        guard !missing.isEmpty else { return 0 }
        try destination.at("assets").mkdir()
        for path in missing.sorted() {
            try Task.checkCancellation()
            try fm.moveItem(at:proof.at(path),to:destination.at(path))
        }
        return missing.count
    }

    public func export(_ clip:Clip, zipped:Bool) throws -> URL {
        let temp = fm.temporaryDirectory.at(UUID().uuidString)
        let folder = temp.at("ClipFlow-" + clip.id.uuidString)
        var handedOff = false
        defer { if !handedOff { try? fm.removeItem(at:temp) } }
        var current = try checkedSnapshot(clip.id)
        guard current.item == clip.item, current.isTrashed == clip.isTrashed,
              current.personal.hidden == clip.personal.hidden else {
            throw Problem("收藏状态已改变，请刷新后再导出。")
        }
        // Older archives derive collection bounds at read time.
        if current.personal.firstCollectedAt == nil { current.personal.firstCollectedAt = clip.personal.firstCollectedAt }
        if current.personal.lastCollectedAt == nil { current.personal.lastCollectedAt = clip.personal.lastCollectedAt }
        try Task.checkCancellation()
        try BundleIO.write(current,files:saved(clip.id),to:folder)
        if !zipped { handedOff = true; return folder }
        let zip = folder.appendingPathExtension("zip")
        try BundleIO.zip(folder,to:zip)
        try fm.removeItem(at:folder)
        handedOff = true
        return zip
    }

    public func restore(_ source: URL) throws -> Clip {
        try root.mkdir()
        let temp = root.at("." + UUID().uuidString)
        defer { try? fm.removeItem(at:temp) }
        let c: Clip
        if source.pathExtension.lowercased() == "zip" {
            c = try BundleIO.unpack(source,to:temp)
        } else {
            _ = try BundleIO.check(source)
            try temp.at("assets").mkdir()
            for name in try BundleIO.inventory(source) {
                try Task.checkCancellation()
                try fm.copyItem(at:source.at(name),to:temp.at(name))
            }
            c = try BundleIO.check(temp)
        }
        try Task.checkCancellation()
        let destination = saved(c.id)
        if fm.fileExists(atPath:destination.path) {
            try checkDuplicate(c,from:temp)
        } else {
            guard try !entries().contains(where:{ $0.item == c.item && $0.identity != c.identity })
            else { throw Problem("归档标识与已有来源冲突。") }
            try Task.checkCancellation()
            try fm.moveItem(at:temp,to:destination)
        }
        return c
    }

    func checkDuplicate(_ clip:Clip,from folder:URL) throws {
        let destination = saved(clip.id)
        var previous = try BundleIO.check(destination)
        previous.personal = clip.personal
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        func assets(_ directory:URL) throws -> [Record] {
            try directory.at("manifest.json").read(Manifest.self).files
                .filter { $0.path.hasPrefix("assets/") }.sorted { $0.path < $1.path }
        }
        guard try assets(destination) == assets(folder), try encoder.encode(previous) == encoder.encode(clip)
        else { throw Problem("同一快照 ID 已存在且内容不同，原件未改动。") }
    }
}
