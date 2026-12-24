#if os(macOS)
import AppKit
import WebKit
import XCTest
@testable import ClipCore

/// Optional DOM compatibility check. Only fixed public links, no sessions,
/// screenshots, attribute values, arbitrary page text, network traces or query strings.
final class PublicLayoutTests: XCTestCase {
    @MainActor func testPublicLayout() async throws {
        guard ProcessInfo.processInfo.environment["CLIPFLOW_LAYOUT"] == "1" else {
            throw XCTSkip("公开页面结构检查未启用")
        }
        _ = NSApplication.shared
        let script = URL(fileURLWithPath:#filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().appendingPathComponent("Share/Preprocess.js")
        let posts = ["65ea71f5262c","7b35719116f7","104629720","981772cbd935","1c6072b69a17"]
        let links = posts.map { "https://www.xiaoheihe.cn/bbs/post_share?link_id=" + $0 } +
            ["https://www.xiaoheihe.cn/app/bbs/link/65ea71f5262c","https://www.coolapk.com/feed/75606989"]
        for (index,address) in links.enumerated() {
            let url = try XCTUnwrap(URL(string:address))
            var source = Clip()
            let site = PageAdapter.forURL(url)
            source.original = address
            source.platform = site.name
            source.sourceID = site.contentID(url)
            let browser = try await PostBrowser(clip:source,scriptURL:script)
            defer { browser.view.stopLoading() }
            for attempt in 1...6 {
                try await Task.sleep(for:.seconds(3))
                let view = browser.view
                guard let destination = view.url, PageAdapter.forURL(destination).name == source.platform else { continue }
                let same = site.contentID(destination) == source.sourceID
                let shape = destination.path.hasPrefix("/app/bbs/link/") ? "desktop" :
                    destination.path.contains("post_share") ? "share" : "other"
                let data = await describe(view)
                if attempt == 6 || data.contains("article=1") {
                    print("LAYOUT",index,shape,"matched",same,"loading",view.isLoading,data)
                    if let page = try? await browser.snapshot() {
                        let c = try await site.parse(html:page.html,url:page.url,original:address,mode:.visible,limit:50)
                        print("SNAPSHOT",index,c.bodyResult.rawValue,c.markdown.count,"author",c.author != nil,
                              "date",c.publishedText != nil,"images",c.pictures.count,"comments",c.comments.count)
                    }
                    break
                }
            }
        }
    }

    @MainActor private func describe(_ view: WKWebView) async -> String {
        let js = #"""
        const article = document.querySelector(".bbs-link-article-content,.hb-article,article,.feed-message")
        const nodes = Array.from(document.querySelectorAll("body *")).filter(e=>e.getClientRects().length)
        const classes = e=>Array.from(e.classList).filter(c=>/^[a-zA-Z][a-zA-Z_-]{1,54}$/.test(c)).slice(0,3).join(".")
        const sig = e=>(classes(e)||e.tagName.toLowerCase())+":"+e.innerText?.trim().length
        const selected = nodes.filter(e=> /author|comment|date|name|time|article|link-|user|post-|reply|content|title|detail|text-info|desc|publish|avatar|error|empty|unavailable/.test(classes(e)))
        const labels = [...new Set(selected.map(sig))].slice(0,90)
        const clocks = nodes.filter(e=>e.children.length<3 && e.innerText && e.innerText.length<45 &&
            /([0-9]{1,2}[-./月][0-9]{1,2}|[0-9]{1,2}:[0-9]{2}|天前|小时前|昨天)/.test(e.innerText)).slice(0,8)
            .map(e=>classes(e.parentElement)+">"+sig(e))
        const links = nodes.filter(e=>e.matches('a[href*="/user/"],a[href*="/profile/"]')).slice(0,4).map(e=>classes(e.parentElement)+">"+sig(e))
        const images = [...new Set(nodes.filter(e=>e.tagName==="IMG").map(e=>{
            const u=new URL(e.currentSrc||e.src||"",document.baseURI)
            return classes(e.parentElement)+">"+classes(e)+"/"+(u.hostname.endsWith(".max-c.com")?u.hostname:"other")+"/"+e.naturalWidth
        }))].slice(0,14)
        return "article="+Number(!!article)+" size="+(document.body?.innerText.length||0)+" labels="+labels.join(",")+" times="+clocks.join(",")+" links="+links.join(",")+" img="+images.join(",")
        """#
        return await withCheckedContinuation { continuation in
            view.callAsyncJavaScript(js,arguments:[:],in:nil,in:.defaultClient) { result in
                let text = (try? result.get()) as? String ?? "empty"
                continuation.resume(returning:String(text.prefix(3400)))
            }
        }
    }
}
#endif
