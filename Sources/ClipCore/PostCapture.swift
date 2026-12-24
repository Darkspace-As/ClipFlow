import Foundation
import SwiftSoup
import Intake

/// Only these fixed codes and counters are suitable for diagnostics.
public enum PostFailure: String, LocalizedError {
    case navigation, interrupted, stillLoading, moved, wrongPost, tooLarge, unreadable, gate, empty, changing, collapsed
    public var errorDescription:String? {
        switch self {
        case .navigation: return "原网页加载失败，请检查网络后重新加载。"
        case .interrupted: return "网页进程已中断，请重新加载原帖。"
        case .stillLoading,.changing,.moved: return "原帖还在加载或变化，请稍后再点提取。"
        case .wrongPost: return "当前页面与原帖不符，请返回原帖。"
        case .tooLarge: return "网页过大，请从 Safari 分享选区。"
        case .unreadable: return "无法读取当前网页，请重新加载或从 Safari 分享。"
        case .gate: return "页面提示不可用或需要登录，请从可访问的页面分享。"
        case .empty: return "未取得可确认的正文。可重新加载，或从 Safari 分享正文。"
        case .collapsed: return "请在页面展开完整正文，再点提取。"
        }
    }
    var retryable:Bool {
        switch self {
        case .navigation,.interrupted,.stillLoading,.moved,.unreadable,.empty: return true
        default: return false
        }
    }
}

extension RenderedPage {
    /// A client-side redirect may change the route or fragment before WebKit
    /// updates its URL. Only tolerate it if every address identifies this post.
    static func checked(_ fields:[String:String],before:URL,after:URL?,clip:Clip) throws -> Self {
        guard let raw = fields["url"], let url = URL(string:raw), let after else { throw PostFailure.moved }
        if [before,url,after].contains(where:{ $0.absoluteString == "about:blank" }) { throw PostFailure.stillLoading }
        let site = PageAdapter.forURL(url)
        for address in [before,url,after] {
            guard address.web, address.scheme == "https", address.port == nil,
                  PageAdapter.forURL(address).name == clip.platform else { throw PostFailure.wrongPost }
            if address.path.hasPrefix("/login") || address.path.hasPrefix("/404") { throw PostFailure.gate }
            if let target = clip.sourceID, let actual = site.contentID(address), target != actual {
                throw PostFailure.wrongPost
            }
        }
        if before != url || after != url {
            guard clip.platform == "小黑盒", let id = clip.sourceID,
                  [before,url,after].allSatisfy({ site.contentID($0) == id }) else { throw PostFailure.moved }
        }
        guard site.contentID(url) != nil else { throw PostFailure.stillLoading }
        guard let html = fields["html"], html.utf8.count <= 5_000_000 else { throw PostFailure.tooLarge }
        guard !html.isEmpty else { throw PostFailure.stillLoading }
        return Self(url:url,html:html,selection:fields["selection"]?.blankNil)
    }

    func articleSignature(for clip:Clip) async throws -> Signature {
        try validate(for:clip)
        let site = PageAdapter.forURL(url)
        let preview = try await site.parse(html:html,url:url,original:clip.original,mode:.none,limit:0)
        guard preview.bodyResult == .saved, !preview.markdown.isEmpty else {
            let doc = try SwiftSoup.parse(html)
            // Comment empty states and unrelated replies cannot decide the post's access state.
            try doc.select(".link-comment, .section-comments, .related-posts, .related-recommend-card, [hidden], [aria-hidden=true]").remove()
            if try !doc.select(".post-unavailable, .hb-empty_desc, .login-required, .tcaptcha-transform").isEmpty() { throw PostFailure.gate }
            if try !doc.select(".bbs-link-article-collapsed, .article-expand-button").isEmpty() { throw PostFailure.collapsed }
            if try !doc.select("[aria-busy=true], .hb-loading").isEmpty() { throw PostFailure.stillLoading }
            let body = try doc.body()?.text() ?? ""
            if ["请完成安全验证","登录后查看全文","访问受限","页面不见了","内容已删除","请先登录"].contains(where:body.contains) {
                throw PostFailure.gate
            }
            throw PostFailure.empty
        }
        var pending = false
        if html.contains("img-placeholder") {
            let doc = try SwiftSoup.parse(html)
            pending = try !doc.select(".hb-article .img-placeholder, .post__content .img-placeholder, .image-text__content .img-placeholder").isEmpty()
        }
        return Signature(text:preview.markdown,title:preview.title,author:preview.author,images:preview.pictures.map(\.source),
                         placeholder:pending)
    }
    struct Signature: Equatable {
        let text:String
        let title:String
        let author:String?
        let images:[String?]
        let placeholder:Bool
    }
}

/// A single explicit capture. Never compare unrelated DOM churn such as clocks,
/// counters, recommendations or comments to decide whether the article is ready.
@MainActor struct PostCapture {
    private(set) var samples = 0
    private(set) var reloads = 0
    private(set) var lastIssue:PostFailure?
    private(set) var initialIssue:PostFailure?
    var attempts = 14
    var delay:Duration = .milliseconds(850)

    mutating func run(for clip:Clip, read:() async throws -> RenderedPage,
                      reload:() -> Bool, progress:(String) -> Void) async throws -> RenderedPage {
        var previous:RenderedPage.Signature?
        var hadContent = false
        var placeholderSamples = 0
        let deadline = ContinuousClock.now.advanced(by:.seconds(30))
        for pass in 0...1 {
            for index in 0..<attempts {
                try Task.checkCancellation()
                if ContinuousClock.now >= deadline { break }
                if index > 0 || pass > 0 { try await Task.sleep(for:delay) }
                samples += 1
                do {
                    let page = try await read()
                    let signature = try await page.articleSignature(for:clip)
                    try Task.checkCancellation()
                    if previous == signature {
                        if !signature.placeholder || placeholderSamples >= 3 { return page }
                        placeholderSamples += 1
                        progress("正文已加载，仍有图片占位。可滚动页面加载图片…")
                        continue
                    }
                    placeholderSamples = 0
                    previous = signature
                    hadContent = true
                    lastIssue = .changing
                    progress("已找到正文，正在核对图片和段落…")
                } catch let failure as PostFailure {
                    previous = nil
                    placeholderSamples = 0
                    initialIssue = initialIssue ?? failure
                    lastIssue = failure
                    guard failure.retryable else { throw failure }
                    if failure == .interrupted || failure == .navigation { break }
                }
            }
            guard pass == 0, let issue = lastIssue, ContinuousClock.now < deadline else { break }
            // If the first pass ended just as the article appeared, preserve
            // that sample and allow it to settle without discarding navigation.
            if hadContent && issue != .interrupted && issue != .navigation { continue }
            guard issue.retryable else { break }
            try Task.checkCancellation()
            if reload() {
                reloads += 1
                progress("尚未读到正文，正在重新加载原帖（1/1）…")
            } else {
                progress("原帖仍在加载，继续等候…")
            }
        }
        throw lastIssue ?? PostFailure.stillLoading
    }
}
