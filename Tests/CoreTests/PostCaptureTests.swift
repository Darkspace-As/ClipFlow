import Foundation
import XCTest
import Intake
@testable import ClipCore

final class PostCaptureTests: XCTestCase {
    private let start = URL(string:"https://www.xiaoheihe.cn/bbs/post_share?link_id=65ea71f5262c")!
    private let target = URL(string:"https://www.xiaoheihe.cn/app/bbs/link/65ea71f5262c")!
    private var clip:Clip {
        var clip = Clip()
        clip.platform = "小黑盒"
        clip.sourceID = "65ea71f5262c"
        clip.original = start.absoluteString
        return clip
    }
    private func page(_ text:String) -> RenderedPage {
        RenderedPage(url:target,html:"<div class='hb-bbs-link__content'>" + text + "</div>",selection:nil)
    }

    func testTransitionMustStayWithExactPost() throws {
        let fields = ["url":target.absoluteString,"html":"<p>内容</p>"]
        let result = try RenderedPage.checked(fields,before:start,after:target,clip:clip)
        XCTAssertEqual(result.url,target)
        XCTAssertThrowsError(try RenderedPage.checked(["url":"about:blank"],before:start,after:start,clip:clip)) {
            XCTAssertEqual($0 as? PostFailure,.stillLoading)
        }
        for wrong in ["https://www.xiaoheihe.cn/app/bbs/link/7b35719116f7",
                      "https://example.org/app/bbs/link/65ea71f5262c","https://www.xiaoheihe.cn/login",
                      "https://www.xiaoheihe.cn:8443/app/bbs/link/65ea71f5262c"] {
            XCTAssertThrowsError(try RenderedPage.checked(fields,before:start,after:URL(string:wrong),clip:clip))
        }
        XCTAssertThrowsError(try RenderedPage.checked(["url":target.absoluteString],before:target,after:target,clip:clip))
    }

    @MainActor func testDelayedArticleAndImageReplaceIncompleteFirstSample() async throws {
        let first = page("<div class='hb-article'>上段</div>")
        let text = "<div class='hb-article'>上段和下段</div>"
        let full = page(text.replacingOccurrences(of:"</div>",with:"<img src='/asset.jpg'></div>"))
        var inputs = [page(""),first,page(text),full,full]
        var capture = PostCapture()
        capture.delay = .zero
        let result = try await capture.run(for:clip,read:{ inputs.removeFirst() },
                                           reload:{ XCTFail("不应重载可用页面"); return false },progress:{ _ in })
        XCTAssertEqual(result.html,full.html)
        XCTAssertEqual(capture.samples,5)
        XCTAssertEqual(capture.initialIssue,.empty)
    }

    @MainActor func testOneReloadAfterTerminationAndNeverRetryGate() async throws {
        var capture = PostCapture()
        capture.delay = .zero
        var reset = false
        let full = page("<div class='image-text__content'>已显示的图文</div>")
        let result = try await capture.run(for:clip,read:{
            if !reset { throw PostFailure.interrupted }
            return full
        },reload:{ reset = true; return true },progress:{ _ in })
        XCTAssertEqual(result.html,full.html)
        XCTAssertEqual(capture.reloads,1)

        for (html,code) in [("<div class='hb-empty_desc'>空状态</div>",PostFailure.gate),
                            ("<div>登录后查看全文</div>",.gate),
                            ("<div class='hb-article'>截断文字</div><button class='article-expand-button'>展开</button>",.collapsed),
                            ("<div id='root'></div>",.empty)] {
            var run = PostCapture()
            run.delay = .zero
            run.attempts = 2
            do {
                _ = try await run.run(for:clip,read:{ self.page(html) },reload:{ true },progress:{ _ in })
                XCTFail("空页和访问提示不能作为正文")
            } catch let error as PostFailure { XCTAssertEqual(error,code) }
            XCTAssertEqual(run.reloads,code == .empty ? 1 : 0)
        }
    }

    @MainActor func testSlowNavigationAndLastMomentArticle() async throws {
        let full = page("<div class='hb-article'>延迟到达的内容</div>")
        for misses in [1,2] {
            var capture = PostCapture()
            capture.attempts = 2
            capture.delay = .zero
            var calls = 0
            let result = try await capture.run(for:clip,read:{
                calls += 1
                if calls <= misses { throw PostFailure.stillLoading }
                return full
            },reload:{ false },progress:{ _ in })
            XCTAssertEqual(result.html,full.html)
            XCTAssertEqual(capture.reloads,0)
            XCTAssertEqual(capture.samples,misses + 2)
        }
    }

    func testMultipleBodyFragmentsStayInTheirOwnPost() async throws {
        let html = """
        <div class="hb-bbs-link__content">
        <div class="post__container"><div class="post__content">
          <div class="hb-article"><h2>上篇</h2><p>介绍</p></div>
          <div class="com-game-card">无关卡片</div>
          <div class="hb-article"><p>第二段</p><img src="/image.png"></div>
        </div></div></div><div class="post__content">另一篇</div>
        """
        let site = PageAdapter.forURL(target)
        let post = try await site.parse(html:html,url:target,original:clip.original,mode:.none,limit:0)
        XCTAssertTrue(post.markdown.contains("## 上篇"))
        XCTAssertTrue(post.markdown.contains("第二段"))
        XCTAssertFalse(post.markdown.contains("另一篇"))
        XCTAssertFalse(post.markdown.contains("无关卡片"))
        XCTAssertEqual(post.pictures.count,1)
    }

    @MainActor func testPlaceholdersAndSiblingSectionsSelectOnlyMatchingPost() async throws {
        let pending = page("<div class='hb-article'><p>开篇</p><span class='img-placeholder'></span></div>")
        let active = """
        <div class="hb-bbs-link__content" data-link-id="abcd"><div class="hb-article">无关</div></div>
        <div class="hb-bbs-link__content" data-link-id="65ea71f5262c">
        <div class="hb-article"><p>开篇</p><img src="/1.jpg"></div>
        <div>不属于正文</div>
        <div class="hb-article"><p>结尾</p><img src="/2.jpg"></div>
        </div>
        """
        let full = RenderedPage(url:target,html:active,selection:nil)
        var values = [pending,pending,pending,full,full]
        var capture = PostCapture()
        capture.delay = .zero
        let post = try await capture.run(for:clip,read:{ try XCTUnwrap(values.isEmpty ? nil : values.removeFirst()) },reload:{ false },progress:{ _ in })
        let signature = try await post.articleSignature(for:clip)
        XCTAssertTrue(signature.text.contains("开篇") && signature.text.contains("结尾"))
        XCTAssertFalse(signature.text.contains("无关") || signature.text.contains("不属于正文"))
        XCTAssertEqual(signature.images.compactMap { $0 }.map { URL(string:$0)?.lastPathComponent },["1.jpg","2.jpg"])
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at:root) }
        let store = Library(inbox:Inbox(root:root))
        _ = try await store.enqueuePage(post,for:clip)
        XCTAssertEqual(try store.inbox.list().first?.forceVersion,true)
    }
}
