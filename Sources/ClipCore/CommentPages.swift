import Foundation
import SwiftSoup
import Intake

extension PageAdapter {
    var supportsCommentPages: Bool { name == "酷安" || name == "小红书" }

    // Follow only a published HTML pagination link on the exact same permalink.
    // No guessed API endpoints or replay of opaque application cursors.
    private func accepts(_ next: URL, from base: URL) -> Bool {
        guard supportsCommentPages, next.web, next.scheme == "https", next.port == nil,
              next.host == base.host, next.path == base.path, next.fragment == nil,
              let id = contentID(base), id == contentID(next),
              let parts = URLComponents(url:next,resolvingAgainstBaseURL:false),
              parts.percentEncodedPath == URLComponents(url:base,resolvingAgainstBaseURL:false)?.percentEncodedPath,
              let query = parts.queryItems, query.count == 1, let param = query.first,
              ["page","commentPage","replyPage","comment_page","reply_page"].contains(param.name),
              let number = param.value, number.wholeMatch(of:#/[1-9][0-9]{0,5}/#) != nil else { return false }
        return true
    }

    /// A separate comment page need not repeat the post body. Bind its visible
    /// comments to the same post and omit any links embedded in comment text.
    func commentSlice(_ page:RenderedPage, source:String?, links:Bool) throws -> (items:[Comment],next:URL?) {
        guard supportsCommentPages, let id = contentID(page.url), page.html.utf8.count <= 5 << 20 else {
            throw Problem("缺少可核验的帖子编号。")
        }
        let doc = try SwiftSoup.parse(page.html)
        try doc.select("script,style,noscript,aside,footer,form,iframe,object,svg,template,[hidden],[aria-hidden=true],.recommend-list,.related-posts,.recommend-container,.related-recommend-card").remove()
        let text = try doc.body()?.text() ?? ""
        guard !["登录","安全验证","验证码","请先登录"].contains(try doc.title()),
              !["请用酷安手机APP扫码查看详情","当前内容仅支持在小红书 APP 内查看","请完成安全验证","登录后查看全文"].contains(where:text.contains),
              let scope = try postScope(doc,id:id) else { throw Problem("评论页面不可读或与原帖不符。") }
        let rows = try extractComments(scope,source:source,enabled:true)
        guard links else { return (rows,nil) }
        let boxes = try scope.select(".comments-container, .comment-list, .feed-hot-reply, .reply-list, .feed-replies, .comment-pagination, .reply-pagination")
        var urls = Set<URL>()
        for link in try boxes.select("a[rel~=next][href], a.next[href]") {
            guard let raw = link.field("href"), let url = URL(string:raw,relativeTo:page.url)?.absoluteURL,
                  accepts(url,from:page.url) else { continue }
            urls.insert(url)
        }
        return (rows,urls.count == 1 ? urls.first : nil)
    }
}

extension Library {
    func parsePage(_ page:RenderedPage, original:String?, options:Options, network:Bool) async throws -> Clip {
        let site = PageAdapter.forURL(page.url)
        var clip = try await site.parse(html:page.html,url:page.url,original:original,mode:options.mode,limit:options.limit)
        guard network, site.supportsCommentPages, options.mode == .first || options.mode == .authorized,
              clip.sourceID != nil, clip.bodyResult != .failed, clip.comments.count < options.limit,
              page.html.contains("next"),
              var next = try? site.commentSlice(page,source:clip.canonical,links:true).next else { return clip }
        var seen: Set<URL> = [page.url]
        let budget = options.commentPageBudget
        clip.coverage.scope = "原页及同帖公开评论页，按评论编号去重"
        while true {
            try Task.checkCancellation()
            guard seen.insert(next).inserted else { clip.coverage.stop = "分页链接重复"; break }
            guard clip.coverage.requests < budget else { clip.coverage.stop = "达到页数上限"; break }
            guard Date().timeIntervalSince(clip.coverage.date) < 20 else { clip.coverage.stop = "达到翻页时间上限"; break }
            clip.coverage.requests += 1
            do {
                let fetch = try await web.get(next,image:false)
                guard fetch.finalURL == next, let html = String(data:fetch.data,encoding:.utf8) else { throw BundleIO.invalid }
                let slice = try site.commentSlice(RenderedPage(url:next,html:html,selection:nil),source:next.absoluteString,links:true)
                guard !slice.items.isEmpty else { clip.coverage.stop = "后续页无可核验评论"; break }
                let combined = Comments.merging(clip.comments,with:slice.items)
                if combined.detached { clip.warnings.append("部分回复关系异常，已解除无效关联。") }
                clip.comments = Array(combined.items.prefix(options.limit))
                clip.coverage.fetched = clip.comments.count
                guard clip.comments.count < options.limit else { clip.coverage.stop = "达到条数上限"; break }
                guard let following = slice.next else { clip.coverage.stop = "没有后续可靠分页链接"; break }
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

/// A user can expand replies and scroll a virtualized view across several screens.
/// Pending selections stay in memory. Only a confirmed batch enters the inbox.
public struct VisibleReplies: Codable {
    let identity: String
    private(set) var items: [Comment] = []
    public private(set) var pages = 0
    public var count: Int { items.count }
    public init(_ clip:Clip) { identity = clip.identity }

    public mutating func append(_ page:RenderedPage, for clip:Clip, options:Options) throws {
        try page.validate(for:clip)
        guard clip.identity == identity, clip.sourceID != nil, options.mode != .none else {
            throw Problem("请核对原帖，并在设置中开启评论。")
        }
        guard pages < options.commentPageBudget, count < options.limit else { throw Problem("已达到本次采集上限，请提交已选评论。") }
        let rows = try PageAdapter.forURL(page.url).commentSlice(page,source:clip.canonical,links:false).items
        guard !rows.isEmpty else { throw Problem("未识别到带编号的原评论，请展开后重试。") }
        let combined = Comments.merging(items,with:rows)
        guard combined.items.count > count else { throw Problem("这一页没有新增评论，请展开回复或翻页。") }
        let updated = Array(combined.items.prefix(options.limit))
        guard try JSONEncoder().encode(updated).count <= 5 << 20 else { throw Problem("本次评论过大，请分批补采。") }
        items = updated
        pages += 1
    }
}
