import Foundation
import Intake

public struct RenderedPage {
    public let url: URL
    public let html: String
    public let selection: String?

    // Public permalinks only. Keep the existing cross-host short link handling
    // for the three established adapters separate from the exact-host policy.
    private static let manualSites:Set<String> = [
        "kuaishou","weibo","tieba","wechat","tencent-video","nga","lofter","chiphell","xueqiu",
        "miyoushe","zhidao","guancha","ximalaya","qqmusic","reddit","medium","behance","dribbble","codepen","imdb","trakt",
        "producthunt","google-maps","tripadvisor","yelp","ebay","etsy","fandom","alltrails"
    ]

    static func manual(_ clip:Clip) -> Bool {
        guard let site = PlatformRegistry.byName[clip.platform] else { return false }
        return manualSites.contains(site.id)
    }

    // A provider-confirmed work ID can survive an expired short link. Only
    // reopen its exact public work path, never an arbitrary imported canonical.
    static func entryURL(_ clip:Clip) -> URL? {
        guard let raw = clip.original, let original = URL(string:raw) else { return nil }
        if clip.platform == "快手", original.host == "v.kuaishou.com", original.web, original.port == nil,
           let key = clip.sourceID, let canonical = clip.canonical, let url = URL(string:canonical),
           PlatformRegistry.isKuaishouShare(url), PublicWeb.allowed(url), url.port == nil,
           PageAdapter.forURL(url).contentID(url) == key {
            return PageAdapter.pageRequest(url)
        }
        return original
    }

    static func matches(_ url:URL, clip:Clip) -> Bool {
        guard let entry = entryURL(clip),
              entry.web, entry.port == nil, url.web, url.scheme == "https", url.port == nil,
              let host = entry.host?.lowercased(), host == url.host?.lowercased(),
              let site = PlatformRegistry.match(entry), site.name == clip.platform, manualSites.contains(site.id),
              PlatformRegistry.match(url)?.id == site.id, site.acceptsNetwork(url),
              PublicWeb.allowed(url) else { return false }
        let adapter = PageAdapter.forURL(entry)
        guard let id = adapter.contentID(entry), id == adapter.contentID(url),
              clip.sourceID == nil || clip.sourceID == id else { return false }
        if site.id == "codepen" {
            guard let owner = PageAdapter.penOwner(entry), PageAdapter.penOwner(url) == owner,
                  entry.query == nil, url.query == nil, entry.fragment == nil, url.fragment == nil else { return false }
            return true
        }
        if site.id == "dribbble", host == "dribbble.com", entry.path != url.path, !id.hasPrefix("story/") {
            // A bare /shots/ID can acquire a human-readable slug.
            return [entry,url].allSatisfy {
                $0.path.wholeMatch(of:#//shots/[0-9]+(?:-[A-Za-z0-9_-]+)?/?/#) != nil &&
                $0.query == nil && $0.fragment == nil
            }
        }
        if site.id == "zhidao" {
            // Keep a question separate from any individual answer. The public
            // daily column needs its full HTML declaration, removed by Safari.
            guard host == "zhidao.baidu.com", entry.path.hasPrefix("/question/"),
                  url.path.hasPrefix("/question/"), entry.fragment == nil, url.fragment == nil else { return false }
            return entry.path == url.path || (id.contains("/answer/") &&
                (entry.path + ".html" == url.path || entry.path == url.path + ".html"))
        }
        if site.id == "guancha", host == "user.guancha.cn", id.hasPrefix("column/") {
            // Column permalinks use either the numeric path or an id query.
            return entry.fragment == nil && url.fragment == nil
        }
        if site.id == "guancha" {
            guard ["www.guancha.cn","m.guancha.cn","user.guancha.cn","trade.guancha.cn"].contains(host),
                  entry.path == url.path else { return false }
        }
        if site.id == "reddit" {
            // A permalink without its optional slug often redirects to the same thread.
            guard let subreddit = PageAdapter.redditCommunity(entry), PageAdapter.redditCommunity(url) == subreddit else { return false }
        } else if entry.path != url.path {
            // Trail, Explore and widget permalinks can designate the same
            // itinerary. The host and complete route key were checked above.
            guard site.id == "alltrails", !id.hasPrefix("blog/") else { return false }
        }
        if ["tieba","nga","chiphell"].contains(site.id) {
            let query = URLComponents(url:url,resolvingAgainstBaseURL:false)?.queryItems ?? []
            if query.contains(where:{ ["page","pn"].contains($0.name) && $0.value != "1" }) { return false }
            if site.id == "tieba" && !url.path.hasPrefix("/p/") { return false }
        }
        return true
    }

    // Some legacy item pages still declare an http canonical. Compare it
    // to the exact, already validated HTTPS page. Never navigate to it.
    static func matchesDeclaration(_ declared:URL, page:URL, clip:Clip) -> Bool {
        if matches(declared,clip:clip) { return true }
        guard declared.scheme == "http", declared.host == "www.ebay.com",
              declared.web, declared.port == nil, declared.path.hasPrefix("/itm/"),
              declared.query == nil, declared.fragment == nil,
              var parts = URLComponents(url:declared,resolvingAgainstBaseURL:false) else { return false }
        parts.scheme = "https"
        return parts.url == page && matches(page,clip:clip)
    }

    public static func canOpen(_ clip: Clip) -> Bool {
        if manual(clip) {
            guard let url = entryURL(clip) else { return false }
            return matches(PageAdapter.pageRequest(url),clip:clip)
        }
        guard let raw = clip.original, let url = URL(string:raw), let host = url.host?.lowercased(),
              url.web, url.port == nil,
              ["www.xiaoheihe.cn","xiaoheihe.cn","api.xiaoheihe.cn","www.heybox.cn",
               "www.xiaohongshu.com","xiaohongshu.com","xhslink.com",
               "www.coolapk.com","coolapk.com"].contains(host) else { return false }
        return PageAdapter.forURL(url).name == clip.platform
    }

    func validate(for clip: Clip) throws {
        if Self.manual(clip), !Self.matches(url,clip:clip) { throw PostFailure.wrongPost }
        let site = PageAdapter.forURL(url)
        guard Self.canOpen(clip), url.web, url.scheme == "https", url.port == nil, site.name == clip.platform,
              let id = site.contentID(url), clip.sourceID == nil || id == clip.sourceID else {
            throw PostFailure.wrongPost
        }
    }
}

extension Library {
    @discardableResult public func enqueueSelection(_ page:RenderedPage,for clip:Clip) throws -> UUID {
        try page.validate(for:clip)
        guard let source = clip.original, let words = page.selection?.blankNil else {
            throw Problem("请先在原帖中选中文字，再点保存选文。")
        }
        let title = clip.title == page.url.host || clip.title == clip.platform || clip.excerptOnly == true ? "" : clip.title
        return try inbox.enqueueExcerpt(source:source,title:String(title.prefix(300)),text:words)
    }

    @discardableResult public func enqueuePage(_ page: RenderedPage, for clip: Clip) async throws -> UUID {
        try page.validate(for:clip)
        guard page.html.utf8.count <= 5 << 20 else { throw Problem("网页过大，请在 Safari 分享选中文字。") }
        let site = PageAdapter.forURL(page.url)
        let preview = try await site.parse(html:page.html,url:page.url,original:clip.original,mode:.none,limit:0)
        if RenderedPage.manual(clip), let declared = try PageAdapter.importedPostURL(page.html),
           !RenderedPage.matchesDeclaration(declared,page:page.url,clip:clip) { throw PostFailure.wrongPost }
        guard !preview.markdown.isEmpty, preview.bodyResult != .failed else {
            throw Problem("尚未识别到正文，请等页面加载、展开原文后再试。也可以用 Safari 分享选区。")
        }
        if clip.platform == "小黑盒", preview.bodyResult != .saved {
            throw Problem("目前只取得摘要或折叠内容，请展开原文后再提取。")
        }
        try Task.checkCancellation()
        let receipt = try inbox.start()
        receipt.input.link = clip.original
        receipt.input.text = clip.sharedText ?? ""
        receipt.input.selection = page.selection
        receipt.input.html = page.html
        receipt.input.renderedURL = page.url.absoluteString
        receipt.input.forceVersion = true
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
    private let entry:URL
    private var navigationIssue:PostFailure?
    private(set) var navigationCode:Int?
    private var loading: WKNavigation?
    private var stopped = false
    private var awaitingCommit = false
    private var document = UUID()
    private var inFlight: PageRead?
    private(set) var diagnostics = PostCapture()

    public init(clip: Clip, scriptURL: URL) async throws {
        guard RenderedPage.canOpen(clip), let source = RenderedPage.entryURL(clip) else {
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
        entry = PageAdapter.pageRequest(source)
        script = try String(contentsOf:scriptURL,encoding:.utf8)
        view = WKWebView(frame:CGRect(x:0,y:0,width:390,height:810),configuration:config)
        super.init()
        view.navigationDelegate = self
        reloadOriginal()
    }

    public func stop() {
        stopped = true
        inFlight?.cancel()
        view.stopLoading()
    }

    public func reloadOriginal() {
        guard !stopped else { return }
        load(entry)
    }

    private func load(_ url: URL) {
        navigationIssue = nil
        navigationCode = nil
        awaitingCommit = true
        loading = view.load(URLRequest(url:url,timeoutInterval:22))
        if loading == nil { navigationIssue = .navigation }
    }

    // Provisional navigation still exposes the preceding document to JavaScript.
    // Never consume it as a new sample or as the requested next page.
    public func webView(_ webView: WKWebView, didStartProvisionalNavigation navigation: WKNavigation!) {
        loading = navigation
        awaitingCommit = true
        navigationIssue = nil
        navigationCode = nil
    }

    public func webView(_ webView: WKWebView, didCommit navigation: WKNavigation!) {
        guard navigation === loading else { return }
        document = UUID()
        awaitingCommit = false
    }

    // Never persist a failure URL, error description, request or response.
    private func failed(_ navigation:WKNavigation?,_ error:Error) {
        guard navigation === loading, (error as? URLError)?.code != .cancelled, navigationIssue != .gate else { return }
        navigationCode = (error as NSError).code
        navigationIssue = .navigation
    }

    public func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation:WKNavigation!, withError error:Error) {
        failed(navigation,error)
    }

    public func webView(_ webView: WKWebView, didFail navigation:WKNavigation!, withError error:Error) {
        failed(navigation,error)
    }

    public func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        navigationIssue = .interrupted
    }

    public func webView(_ webView: WKWebView, decidePolicyFor navigationResponse: WKNavigationResponse) async -> WKNavigationResponsePolicy {
        guard navigationResponse.isForMainFrame, let http = navigationResponse.response as? HTTPURLResponse else { return .allow }
        navigationCode = http.statusCode
        if (400...499).contains(http.statusCode) { navigationIssue = .gate }
        else if (500...599).contains(http.statusCode) { navigationIssue = .navigation }
        else { navigationIssue = nil }
        return .allow
    }

    public func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction) async -> WKNavigationActionPolicy {
        guard navigationAction.targetFrame?.isMainFrame == true, let url = navigationAction.request.url,
              url.web, url.scheme == "https", url.port == nil, PageAdapter.forURL(url).name == original.platform else {
            return .cancel
        }
        if RenderedPage.manual(original) {
            guard RenderedPage.matches(url,clip:original), await WebAccess.publicHost(url) else {
                navigationIssue = .wrongPost
                return .cancel
            }
        }
        if let expected = original.sourceID, let id = PageAdapter.forURL(url).contentID(url), id != expected {
            return .cancel
        }
        return .allow
    }

    /// Navigate only after a tap and only to a unique same-post link from
    /// the just-added visible page. The next page needs separate confirmation.
    public func openNextReplies(_ selection: VisibleReplies, options: Options) throws {
        guard !stopped, !view.isLoading, selection.identity == original.identity,
              let next = selection.continuation(on:view.url,options:options),
              PageAdapter.forURL(next).contentID(next) == original.sourceID else {
            throw Problem("页面已变化或超过本次上限。请确认原帖后再添加。")
        }
        load(next)
        guard loading != nil else { throw PostFailure.navigation }
    }

    public func articleSnapshot(progress:@escaping (String) -> Void = { _ in }) async throws -> RenderedPage {
        guard original.platform == "小黑盒" else { return try await snapshot() }
        var capture = PostCapture()
        defer { diagnostics = capture }
        let deadline = ContinuousClock.now.advanced(by:.seconds(30))
        let result = try await capture.run(for:original,read:{
            try await self.readPage(timeout:min(.seconds(4),ContinuousClock.now.duration(to:deadline)))
        },reload:{
            if self.view.isLoading && self.navigationIssue == nil { return false }
            self.reloadOriginal()
            return true
        },progress:progress)
        if let navigationIssue { throw navigationIssue }
        guard !awaitingCommit, !stopped, let last = view.url, PageAdapter.forURL(last).name == original.platform,
              PageAdapter.forURL(last).contentID(last) == PageAdapter.forURL(result.url).contentID(result.url)
        else { throw PostFailure.moved }
        return result
    }

    public func snapshot(selectionOnly:Bool = false) async throws -> RenderedPage {
        try await readPage(timeout:.seconds(5),selectionOnly:selectionOnly)
    }

    private func readPage(timeout:Duration,selectionOnly:Bool = false) async throws -> RenderedPage {
        try Task.checkCancellation()
        guard timeout > .zero else { throw PostFailure.timedOut }
        if stopped { throw CancellationError() }
        if let navigationIssue { throw navigationIssue }
        guard !awaitingCommit, inFlight == nil, let current = view.url else { throw PostFailure.stillLoading }
        let generation = document
        let request = PageRead()
        inFlight = request
        defer { inFlight = nil }
        let body = script + """

        let result;
        ExtensionPreprocessingJS.run({checkArticle:checkArticle, selectionOnly:selectionOnly, completionFunction: value => { result = value }});
        return result;
        """
        let values = try await request.read(timeout:timeout) { reply in
            view.callAsyncJavaScript(body,arguments:["checkArticle": original.platform == "小黑盒", "selectionOnly": selectionOnly],
                                     in:nil,in:.defaultClient) { result in
                guard case .success(let value) = result, let fields = value as? [String:String] else {
                    reply(.failure(.unreadable))
                    return
                }
                reply(.success(fields))
            }
        }
        try Task.checkCancellation()
        if stopped { throw CancellationError() }
        if let navigationIssue { throw navigationIssue }
        guard !awaitingCommit, generation == document else { throw PostFailure.moved }
        return try RenderedPage.checked(values,before:current,after:view.url,clip:original,selectionOnly:selectionOnly)
    }
}
#endif
