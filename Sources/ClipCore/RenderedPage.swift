import Foundation
import Intake

public struct RenderedPage {
    public let url: URL
    public let html: String
    public let selection: String?

    public static func canOpen(_ clip: Clip) -> Bool {
        guard let raw = clip.original, let url = URL(string:raw), let host = url.host?.lowercased(),
              url.web, url.port == nil,
              ["www.xiaoheihe.cn","xiaoheihe.cn","api.xiaoheihe.cn","www.heybox.cn",
               "www.xiaohongshu.com","xiaohongshu.com","xhslink.com",
               "www.coolapk.com","coolapk.com"].contains(host) else { return false }
        return PageAdapter.forURL(url).name == clip.platform
    }

    func validate(for clip: Clip) throws {
        let site = PageAdapter.forURL(url)
        guard Self.canOpen(clip), url.web, url.scheme == "https", site.name == clip.platform,
              let id = site.contentID(url), clip.sourceID == nil || id == clip.sourceID else {
            throw Problem("当前页面不是原帖子，请返回原文或用 Safari 重新分享。")
        }
    }
}

extension Library {
    @discardableResult public func enqueuePage(_ page: RenderedPage, for clip: Clip) async throws -> UUID {
        try page.validate(for:clip)
        guard page.html.utf8.count <= 5 << 20 else { throw Problem("网页过大，请在 Safari 分享选中文字。") }
        let site = PageAdapter.forURL(page.url)
        let preview = try await site.parse(html:page.html,url:page.url,original:clip.original,mode:.none,limit:0)
        guard !preview.markdown.isEmpty, preview.bodyResult != .failed else {
            throw Problem("尚未识别到正文，请等页面加载、展开原文后再试。也可以用 Safari 分享选区。")
        }
        let receipt = try inbox.start()
        receipt.input.link = clip.original
        receipt.input.text = clip.sharedText ?? ""
        receipt.input.selection = page.selection
        receipt.input.html = page.html
        receipt.input.renderedURL = page.url.absoluteString
        receipt.input.resolvedPostID = preview.sourceID
        return try receipt.commit()
    }
}

#if canImport(WebKit)
import WebKit

/// Isolated, user-started browser for the original HTTPS post only. Never pass
/// a saved/imported document to WebKit. Snapshot reads the DOM in a client world.
@MainActor public final class PostBrowser: NSObject, WKNavigationDelegate {
    public let view: WKWebView
    private let original: Clip
    private let script: String

    public init(clip: Clip, scriptURL: URL) async throws {
        guard RenderedPage.canOpen(clip), let raw = clip.original, let source = URL(string:raw) else {
            throw Problem("请从 Safari 分享可访问的页面。")
        }
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .nonPersistent()
        #if os(iOS)
        config.defaultWebpagePreferences.preferredContentMode = .mobile
        #endif
        config.mediaTypesRequiringUserActionForPlayback = .all
        config.preferences.javaScriptCanOpenWindowsAutomatically = false
        let filters = """
        [{"trigger":{"url-filter":".*","resource-type":["media"]},"action":{"type":"block"}},
         {"trigger":{"url-filter":".*[.]mp4"},"action":{"type":"block"}},
         {"trigger":{"url-filter":".*[.]mp3"},"action":{"type":"block"}},
         {"trigger":{"url-filter":".*[.]m3u8"},"action":{"type":"block"}}]
        """
        let store: WKContentRuleListStore? = WKContentRuleListStore.default()
        guard let rules = try await store?.compileContentRuleList(forIdentifier:"ClipFlowReadPost1",encodedContentRuleList:filters)
        else { throw Problem("无法载入阅读限制，请从 Safari 分享。") }
        config.userContentController.add(rules)
        original = clip
        script = try String(contentsOf:scriptURL,encoding:.utf8)
        view = WKWebView(frame:CGRect(x:0,y:0,width:390,height:810),configuration:config)
        super.init()
        view.navigationDelegate = self
        view.load(URLRequest(url:PageAdapter.pageRequest(source),timeoutInterval:25))
    }

    public func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction) async -> WKNavigationActionPolicy {
        guard navigationAction.targetFrame?.isMainFrame == true, let url = navigationAction.request.url,
              url.web, url.scheme == "https", url.port == nil, PageAdapter.forURL(url).name == original.platform else {
            return .cancel
        }
        if let expected = original.sourceID, let id = PageAdapter.forURL(url).contentID(url), id != expected {
            return .cancel
        }
        return .allow
    }

    public func snapshot() async throws -> RenderedPage {
        guard let current = view.url else { throw Problem("网页还未就绪，请稍后重试。") }
        let body = script + """

        let result;
        ExtensionPreprocessingJS.run({completionFunction: value => { result = value }});
        return result;
        """
        let values: [String:String] = try await withCheckedThrowingContinuation { continuation in
            view.callAsyncJavaScript(body,arguments:[:],in:nil,in:.defaultClient) { result in
                guard case .success(let value) = result, let fields = value as? [String:String] else {
                    continuation.resume(throwing:Problem("读取当前页面失败，请稍后重试。"))
                    return
                }
                continuation.resume(returning:fields)
            }
        }
        guard let html = values["html"], let raw = values["url"], URL(string:raw) == current, view.url == current else {
            throw Problem("网页已跳转或内容过大，请在原文加载完成后重试。")
        }
        let page = RenderedPage(url:current,html:html,selection:values["selection"]?.blankNil)
        try page.validate(for:original)
        return page
    }
}
#endif
