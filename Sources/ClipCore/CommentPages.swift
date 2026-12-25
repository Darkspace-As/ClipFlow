import Foundation
import SwiftSoup
import Intake

extension PageAdapter {
    var supportsCommentPages: Bool { name == "酷安" || name == "小红书" }

    // Follow only a published HTML pagination link on the exact same permalink.
    // No guessed API endpoints or replay of opaque application cursors.
    func accepts(_ next: URL, from base: URL) -> Bool {
        guard supportsCommentPages, Self.forURL(next).name == name, next.web, next.scheme == "https", next.port == nil,
              next.host == base.host, next.path == base.path, next.fragment == nil,
              let id = contentID(base), id == contentID(next),
              let parts = URLComponents(url:next,resolvingAgainstBaseURL:false),
              parts.percentEncodedPath == URLComponents(url:base,resolvingAgainstBaseURL:false)?.percentEncodedPath,
              let query = parts.queryItems, query.count == 1, let param = query.first,
              ["page","commentPage","replyPage","comment_page","reply_page"].contains(param.name),
              let number = param.value, number.wholeMatch(of:#/[1-9][0-9]{0,5}/#) != nil else { return false }
        return true
    }

    /// Fragment identifiers only tell the browser where to scroll. Drop an
    /// explicit comment-section anchor for the HTTP request, never a reply ID,
    /// route, opaque token or additional query field.
    private func publishedNext(_ raw:String, base:URL, documentLevel:Bool) -> URL? {
        guard let target = URL(string:raw,relativeTo:base)?.absoluteURL,
              var parts = URLComponents(url:target,resolvingAgainstBaseURL:false) else { return nil }
        if let fragment = parts.fragment {
            guard ["comments","replies","comment-list","reply-list","comments-container","feed-hot-reply"].contains(fragment)
            else { return nil }
            parts.fragment = nil
        }
        // A document-wide link with a plain page number may paginate the
        // article itself. Require an explicit comment/reply parameter there.
        guard !documentLevel || parts.queryItems?.first?.name != "page",
              let url = parts.url, accepts(url,from:base) else { return nil }
        // A single-page budget can span multiple jobs. The in-memory set of
        // visited URLs cannot catch a "next" link that goes back on a later run.
        // Preserve identical URLs for the caller's explicit repeat diagnosis.
        if url != base, let current = URLComponents(url:base,resolvingAgainstBaseURL:false)?.queryItems,
           current.count == 1, let from = current.first, let to = parts.queryItems?.first,
           from.name == to.name, let previous = from.value.flatMap(Int.init),
           let following = to.value.flatMap(Int.init), following <= previous { return nil }
        return url
    }

    /// A separate comment page need not repeat the post body. Bind its visible
    /// comments to the same post and omit any links embedded in comment text.
    func commentSlice(_ page:RenderedPage, source:String?, links:Bool, fileMode:CommentMode? = nil,
                      visibleOnly:Bool = false) throws
        -> (items:[Comment],next:URL?,structured:Bool,total:Int?,more:Bool) {
        guard supportsCommentPages, let id = contentID(page.url), page.html.utf8.count <= 5 << 20 else {
            throw Problem("缺少可核验的帖子编号。")
        }
        let doc = try SwiftSoup.parse(page.html)
        let allowEmbedded = !visibleOnly && (links || fileMode == .first || fileMode == .authorized)
        let note = name == "小红书" && !visibleOnly && (links || fileMode != nil)
            ? RedNote(doc,id:id,source:source,includeComments:allowEmbedded) : nil
        var attributed = note != nil
        for node in try doc.select("head link[rel=canonical], head meta[property=og:url]") {
            guard let raw = node.field("href") ?? node.field("content"),
                  raw.hasPrefix("/") || URL(string:raw)?.host != nil,
                  let link = URL(string:raw,relativeTo:page.url)?.absoluteURL,
                  let other = PageAdapter.forURL(link).contentID(link) else { continue }
            guard link.web, PageAdapter.forURL(link).name == name, other == id else {
                throw Problem("评论页标注的来源不同。")
            }
            attributed = true
        }
        try doc.select("script,style,noscript,aside,footer:not(.reply-pagination):not(.comment-pagination),form,iframe,object,svg,template,[hidden],[aria-hidden=true],.recommend-list,.related-posts,.recommend-container,.related-recommend-card").remove()
        let text = try doc.body()?.text() ?? ""
        guard !["登录","安全验证","验证码","请先登录"].contains(try doc.title()),
              !["请用酷安手机APP扫码查看详情","当前内容仅支持在小红书 APP 内查看","请完成安全验证","登录后查看全文"].contains(where:text.contains),
              let scope = try postScope(doc,id:id) else { throw Problem("评论页面不可读或与原帖不符。") }
        if name == "小红书" { try RedNote.scopeComments(scope,id:id) }
        let coolapk = name == "酷安" ? try CoolapkPage(doc,scope:scope,id:id,base:page.url) : nil
        if fileMode != nil, name == "酷安", try !scope.select(".hot-reply-footer").isEmpty(),
           try scope.select(".feed-hot-reply .hot-reply-item, .reply-item, [data-reply-id], [data-comment-id], .sub-reply-item").isEmpty() {
            throw Problem("这个酷安页面只提供打开 App 的入口。请选已展开原评论的网页。")
        }
        if fileMode != nil, !attributed {
            let key = name == "小红书" ? "data-note-id" : "data-feed-id"
            guard scope.field(key) == id else {
                throw Problem("未核实同帖编号。请选含原帖规范链接或帖子编号的 HTML。")
            }
        }
        let visible = try extractComments(scope,source:source,enabled:true)
        let embedded = note?.comments ?? []
        let rows = visible + embedded
        var total = coolapk?.total ?? note?.total
        if total == nil, name == "小红书", let label = try scope.select(".comments-container .total").first()?.text(),
           let number = label.firstMatch(of:#/共\s*([0-9]+)\s*条评论/#) { total = Int(number.1) }
        let more = note?.more == true ||
            (coolapk?.appPrompt == true && (total ?? 0) > Set(rows.map(\.id)).count)
        if rows.isEmpty, fileMode == .visible, note != nil {
            throw Problem("没有带编号的可见评论。如需读取网页附带的原评论，请在设置中选择前 N 条。")
        }
        guard links else { return (rows,nil,!embedded.isEmpty,total,more) }
        let boxes = try scope.select(".comments-container, .comment-list, .feed-hot-reply, .reply-list, .feed-replies, .comment-pagination, .reply-pagination")
        var urls = Set<URL>()
        if !boxes.isEmpty() || !rows.isEmpty {
            for link in try doc.select("head link[rel=next][href]") {
                if let href = link.field("href"), let url = publishedNext(href,base:page.url,documentLevel:true) {
                    urls.insert(url)
                }
            }
        }
        for link in try boxes.select("a[href]") {
            let labels = [try link.text().blankNil, link.field("aria-label"), link.field("title")].compactMap { $0 }
            let rel = link.field("rel")?.lowercased().split(separator:" ") ?? []
            guard !link.hasClass("app-open"), !link.hasClass("disabled"), !link.hasAttr("onclick"), !link.hasAttr("disabled"),
                  link.field("aria-disabled") != "true" else { continue }
            guard rel.contains("next") || link.hasClass("next") ||
                  labels.contains(where: { ["下一页","下一页评论","更多评论","加载更多评论","下一页回复"].contains($0) })
            else { continue }
            var ancestor = link.parent(), blocked = false
            while let element = ancestor {
                if element.hasClass("disabled") || element.field("aria-disabled") == "true" ||
                    element.hasClass("reply-text") || element.hasClass("reply-message") ||
                    element.hasClass("reply-content") || element.hasClass("comment-text") ||
                    element.field("itemprop") == "text" || element.hasAttr("data-comment-body") {
                    blocked = true
                    break
                }
                if element === scope { break }
                ancestor = element.parent()
            }
            guard !blocked else { continue }
            guard let raw = link.field("href"), let url = publishedNext(raw,base:page.url,documentLevel:false)
            else { continue }
            urls.insert(url)
        }
        return (rows,urls.count == 1 ? urls.first : nil,!embedded.isEmpty,total,more)
    }
}

extension Library {
    func parsePage(_ page:RenderedPage, original:String?, options:Options, network:Bool,
                   prior:Set<String> = []) async throws -> Clip {
        var site = PageAdapter.forURL(page.url)
        site.largeRedImages = options.preferLargeRedImages == true
        // Re-reading the original page may return the whole old thread before
        // the first new reply. Give that page room for all known IDs, then
        // enforce the caller's budget before binding pictures or following links.
        let repair = site.supportsCommentPages && !prior.isEmpty && options.mode != .none && options.limit > 0
        let readLimit = repair ? min(10_000,prior.count + min(10_000,options.limit)) : options.limit
        var clip = try await site.parse(html:page.html,url:page.url,original:original,mode:options.mode,limit:readLimit)
        var additions = clip.comments.count
        if repair {
            let selected = Comments.selecting(clip.comments,prior:prior,limit:options.limit)
            additions = selected.additions
            clip.comments = selected.items
            clip.coverage.limit = options.limit
            clip.coverage.fetched = selected.items.count
            if selected.truncated { clip.coverage.stop = "达到条数上限" }
        }
        guard network, site.supportsCommentPages, options.mode == .first || options.mode == .authorized,
              clip.sourceID != nil, clip.bodyResult != .failed,
              page.html.localizedCaseInsensitiveContains("href"),
              let next = try? site.commentSlice(page,source:clip.canonical,links:true).next else { return clip }
        if additions >= options.limit {
            // If the first page itself was truncated, retry with a larger limit
            // rather than silently skipping the remaining rows of that page.
            if clip.coverage.stop != "达到条数上限", next != page.url {
                clip.coverage.cursor = next.absoluteString
                clip.coverage.stop = "达到条数上限"
            }
            return clip
        }
        return try await followComments(from:next,base:page.url,clip:clip,options:options,prior:prior)
    }

    func resumeComments(_ base:Clip,options:Options) async throws -> Clip {
        guard let next = base.commentContinuation, let raw = base.canonical, let url = URL(string:raw),
              options.mode == .authorized || options.mode == .first else { throw BundleIO.invalid }
        var slice = Clip()
        slice.coverage = Coverage(mode:options.mode,limit:options.limit,total:base.coverage.total)
        return try await followComments(from:next,base:url,clip:slice,options:options,prior:Set(base.comments.map(\.id)))
    }

    private func followComments(from start:URL,base:URL,clip initial:Clip,options:Options,prior:Set<String>) async throws -> Clip {
        var clip = initial, next = start
        let site = PageAdapter.forURL(base)
        var seen: Set<URL> = [base]
        let budget = options.commentPageBudget
        clip.coverage.scope = prior.isEmpty ? "原页及同帖公开评论页，按评论编号去重" : "继续读取同帖公开评论页，按编号去重"
        while true {
            try Task.checkCancellation()
            guard seen.insert(next).inserted else { clip.coverage.stop = "分页链接重复"; break }
            clip.coverage.cursor = next.absoluteString
            guard clip.coverage.requests < budget else { clip.coverage.stop = "达到页数上限"; break }
            guard Date().timeIntervalSince(clip.coverage.date) < 20 else { clip.coverage.stop = "达到翻页时间上限"; break }
            clip.coverage.requests += 1
            do {
                let fetch = try await web.get(next,image:false)
                guard fetch.finalURL == next, let html = String(data:fetch.data,encoding:.utf8) else { throw BundleIO.invalid }
                let slice = try site.commentSlice(RenderedPage(url:next,html:html,selection:nil),source:next.absoluteString,links:true)
                clip.coverage.cursor = nil
                clip.coverage.total = slice.total ?? clip.coverage.total
                guard !slice.items.isEmpty else {
                    clip.coverage.stop = site.name == "酷安" && slice.more
                        ? "后续页面需在酷安 App 查看评论" : "后续页无可核验评论"
                    break
                }
                if site.name == "酷安" { clip.coverage.sort = "原页及后续页的展示顺序" }
                let combined = Comments.merging(clip.comments,with:slice.items)
                if combined.detached { clip.warnings.append("部分回复关系异常，已解除无效关联。") }
                // A resumed page can repeat the previous rows. They may fill in
                // counters or parents but must not consume the new-item budget.
                let selected = Comments.selecting(combined.items,prior:prior,limit:options.limit)
                clip.comments = selected.items
                clip.coverage.fetched = clip.comments.count
                if selected.additions >= options.limit {
                    clip.coverage.stop = "达到条数上限"
                    if selected.truncated {
                        clip.coverage.cursor = next.absoluteString
                    } else if let following = slice.next, !seen.contains(following) {
                        clip.coverage.cursor = following.absoluteString
                    }
                    break
                }
                guard let following = slice.next else { clip.coverage.stop = slice.more ? "来源还有更多，未提供公开翻页链接" : "没有后续可靠分页链接"; break }
                next = following
            } catch {
                try Task.checkCancellation()
                clip.coverage.stop = "后续页获取失败，已保留之前的评论，可重试补采"
                break
            }
        }
        return clip
    }
}

extension Comments {
    /// Input is already de-duplicated by ID. Keep repeated rows for updated
    /// counts and parent links. Only new IDs consume the acquisition budget.
    static func selecting(_ rows:[Comment],prior:Set<String>,limit:Int)
        -> (items:[Comment],additions:Int,truncated:Bool) {
        var additions = 0
        let selected = rows.filter { row in
            guard !prior.contains(row.id) else { return true }
            guard additions < limit else { return false }
            additions += 1
            return true
        }
        return (selected,additions,selected.count < rows.count)
    }
}

extension Clip {
    // Imported archives may contain arbitrary cursors. Only offer a user-initiated
    // continuation after checking the platform, post ID, path and page parameter.
    var commentContinuation: URL? {
        guard let cursor = coverage.cursor, let url = URL(string:cursor),
              let canonical, let base = URL(string:canonical), base.web, base.scheme == "https",
              let sourceID else { return nil }
        let site = PageAdapter.forURL(base)
        guard site.name == platform, site.contentID(base) == sourceID, site.accepts(url,from:base) else { return nil }
        return url
    }
    public var canContinueComments: Bool { commentContinuation != nil }
}

/// A user can expand replies and scroll a virtualized view across several screens.
/// Pending selections stay in memory. Only a confirmed batch enters the inbox.
public struct VisibleReplies: Codable {
    let identity: String
    private(set) var items: [Comment] = []
    public private(set) var pages = 0
    var imported: Bool?
    var embeddedMode: CommentMode?
    var displayed: Int?
    var hasMore: Bool?
    // Live navigation belongs to this disposable browser session only.
    // Never serialize a browser URL (which can include tokens) into a receipt.
    private var seen = Set<URL>()
    private var lastPage:URL?
    private var proposed:URL?
    // The live counter is relative to the selected snapshot. A resumed
    // receipt recomputes it against the current library before merging.
    public private(set) var additions = 0
    private enum CodingKeys:String,CodingKey {
        case identity, items, pages, imported, embeddedMode, displayed, hasMore
    }
    public func budgetMessage(_ options:Options) -> String? {
        if options.mode == .none { return "当前已关闭评论采集。" }
        if additions >= options.limit { return "已达到本次新增条数上限。" }
        if pages >= options.commentPageBudget { return "已达到所选页数上限。" }
        return nil
    }
    public func continuation(on current:URL?,options:Options) -> URL? {
        guard imported != true, options.mode == .first || options.mode == .authorized,
              options.limit > additions, options.commentPageBudget > pages,
              let current, current == lastPage, let proposed, !seen.contains(proposed),
              PageAdapter.forURL(current).accepts(proposed,from:current) else { return nil }
        return proposed
    }
    public var count: Int { items.count }
    public init(_ clip:Clip) { identity = clip.identity }

    public mutating func append(_ page:RenderedPage, for clip:Clip, options:Options) throws {
        try page.validate(for:clip)
        guard clip.identity == identity, clip.sourceID != nil, options.mode != .none else {
            throw Problem("请核对原帖，并在设置中开启评论。")
        }
        if let reason = budgetMessage(options) { throw Problem(reason + "请提交已选评论。") }
        let browser = imported != true
        let follow = browser && (options.mode == .first || options.mode == .authorized)
        let slice = try PageAdapter.forURL(page.url).commentSlice(page,source:clip.canonical,links:follow,
                                                                  fileMode:browser ? nil : options.mode,
                                                                  visibleOnly:browser)
        let rows = slice.items
        guard !rows.isEmpty else { throw Problem("未识别到带编号的原评论，请展开后重试。") }
        let combined = Comments.merging(items,with:rows)
        let enriched = zip(items,combined.items).contains { old,new in
            (old.directTarget != true && new.directTarget == true) ||
                (old.parent == nil && new.parent != nil) ||
                (old.content.isEmpty && !new.content.isEmpty) ||
                (old.author == nil && new.author != nil) ||
                (old.time == nil && new.time != nil) ||
                old.likes != new.likes || old.replies != new.replies ||
                (old.pendingPictures == nil && new.pendingPictures != nil)
        }
        // A pinned thread can fill a whole intermediate page. Accept that
        // page once only if it leads to a distinct, trusted continuation.
        let onward = slice.next.flatMap { $0 == page.url || seen.contains($0) ? nil : $0 }
        let bridge = onward != nil && !seen.contains(page.url)
        guard combined.items.count > count || enriched || bridge else {
            throw Problem("这一页没有新增评论，请展开回复或翻页。")
        }
        let selected = Comments.selecting(combined.items,prior:Set(clip.comments.map(\.id)),limit:options.limit)
        guard try JSONEncoder().encode(selected.items).count <= 5 << 20 else { throw Problem("本次评论过大，请分批补采。") }
        if browser {
            seen.insert(page.url)
            lastPage = page.url
            proposed = onward
            hasMore = onward != nil || slice.more || selected.truncated
        } else if slice.more || selected.truncated { hasMore = true }
        if slice.structured { embeddedMode = options.mode }
        displayed = slice.total ?? displayed
        items = selected.items
        additions = selected.additions
        pages += 1
    }
}

extension Library {
    /// Explicitly selected HTML pages, never rendered in WebKit. Only the
    /// attributed comments are frozen, not the input files or next links.
    @discardableResult public func enqueueReplyFiles(_ files:[URL],for clip:Clip,options:Options) throws -> UUID {
        guard options.mode != .none, !files.isEmpty, files.count <= options.commentPageBudget,
              clip.sourceID != nil, ["小红书","酷安"].contains(clip.platform) else {
            throw Problem("请开启评论并按设置的页数上限选择同帖 HTML。")
        }
        var batch = VisibleReplies(clip)
        batch.imported = true
        for file in files {
            try Task.checkCancellation()
            guard file.isFileURL, ["htm","html"].contains(file.pathExtension.lowercased()), try file.bytes <= 5 << 20 else {
                throw Problem("每份评论页必须是 5 MiB 以内的 HTML 文件。")
            }
            let html = try String(contentsOf:file,encoding:.utf8)
            // Use the saved post only as a base URL. The file must independently
            // name the same post, even if it has no canonical URL.
            guard let url = clip.canonical.flatMap({ URL(string:$0) }) else {
                throw Problem("原条目缺少可核验的帖子链接。")
            }
            try batch.append(RenderedPage(url:url,html:html,selection:nil),for:clip,options:options)
        }
        return try enqueueRepair(clip,kind:.comments,replies:batch)
    }
}
