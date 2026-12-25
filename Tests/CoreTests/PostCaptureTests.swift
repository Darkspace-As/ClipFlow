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
        var inputs = [page(""),first,first,page(text),full,full,full,full]
        var capture = PostCapture()
        capture.delay = .zero
        let result = try await capture.run(for:clip,read:{ try XCTUnwrap(inputs.isEmpty ? nil : inputs.removeFirst()) },
                                           reload:{ XCTFail("不应重载可用页面"); return false },progress:{ _ in })
        XCTAssertEqual(result.html,full.html)
        XCTAssertEqual(capture.samples,8)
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
        for misses in [3,4] {
            var capture = PostCapture()
            capture.attempts = 4
            capture.delay = .zero
            var calls = 0
            let result = try await capture.run(for:clip,read:{
                calls += 1
                if calls <= misses { throw PostFailure.stillLoading }
                return full
            },reload:{ false },progress:{ _ in })
            XCTAssertEqual(result.html,full.html)
            XCTAssertEqual(capture.reloads,0)
            XCTAssertEqual(capture.samples,misses + 4)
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
        var values = [pending,pending,pending,full,full,full,full]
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

    @MainActor func testBusySamePostThenCompleteWrapperAndSeparateFooter() async throws {
        let sections = """
        <div data-link-id="abcdef000001"><div class="hb-bbs-link__content"><div class="hb-article">别篇</div></div></div>
        <div data-link-id="65ea71f5262c"><div class="hb-bbs-link__content"><div class="hb-bbs-post">
        <div class="post__container"><div class="post__content" aria-busy="true">
        <p>导语</p><div class="hb-article"><p>中段</p></div>
        <figure><img data-original="/inline.png"><figcaption>图注</figcaption></figure><p>尾段</p>
        <div data-link-id="bcd"><div class="hb-article">异帖</div></div>
        </div><div class="post__content"><p>后记</p></div></div>
        </div><div class="link-comment"><div class="hb-empty_desc">暂无评论</div></div></div></div>
        """
        let pending = RenderedPage(url:target,html:sections,selection:nil)
        let final = RenderedPage(url:target,html:sections.replacingOccurrences(of:"aria-busy=\"true\"",with:""),selection:nil)
        var inputs = [pending,pending,final,final,final,final]
        var capture = PostCapture()
        capture.delay = .zero
        let result = try await capture.run(for:clip,read:{ try XCTUnwrap(inputs.isEmpty ? nil : inputs.removeFirst()) },
                                            reload:{ false },progress:{ _ in })
        XCTAssertEqual(capture.samples,6)
        let signature = try await result.articleSignature(for:clip)
        let body = signature.text
        var end = body.startIndex
        for expected in ["导语","中段","inline.png","图注","尾段","后记"] {
            let match = try XCTUnwrap(body.range(of:expected,range:end..<body.endIndex))
            end = match.upperBound
        }
        XCTAssertEqual(body.components(separatedBy:"中段").count,2)
        XCTAssertFalse(body.contains("异帖") || body.contains("别篇") || body.contains("暂无评论"))
        XCTAssertEqual(signature.images.count,1)
    }

    @MainActor func testTransientShorterCopyCannotReplaceALongerArticle() async throws {
        let first = page("<div class='hb-article'><p>第一段</p><p>第二段</p></div>")
        let shorter = page("<div class='hb-article'><p>第一段</p></div>")
        var samples = [first] + Array(repeating:shorter,count:5) + Array(repeating:first,count:4)
        var capture = PostCapture()
        capture.delay = .zero
        let result = try await capture.run(for:clip,read:{
            try XCTUnwrap(samples.isEmpty ? nil : samples.removeFirst())
        },reload:{ XCTFail("正文仍在变化，不应重载"); return false },progress:{ _ in })
        XCTAssertEqual(result.html,first.html)
        XCTAssertEqual(capture.samples,10)
    }

    @MainActor func testHungReadCancellationAndLateRepliesResumeOnlyOnce() async throws {
        let read = PageRead()
        var reply:PageRead.Reply?
        do {
            _ = try await read.read(timeout:.milliseconds(5)) { reply = $0 }
            XCTFail("没有回调时必须有界退出")
        } catch let issue as PostFailure { XCTAssertEqual(issue,.timedOut) }
        reply?(.success(["html":"迟到的结果"]))
        let pending = PageRead()
        let task = Task { @MainActor in
            try await pending.read(timeout:.seconds(20)) { callback in
                reply = callback
                withUnsafeCurrentTask { $0?.cancel() }
            }
        }
        do { _ = try await task.value; XCTFail("取消不应得到网页") } catch is CancellationError {}
        reply?(.failure(.navigation))
        let response = try await PageRead().read(timeout:.seconds(1)) { callback in
            callback(.success(["html":"新网页"]))
            callback(.failure(.navigation))
        }
        XCTAssertEqual(response["html"],"新网页")
    }

    func testPreprocessorPhasePrecedesSizeCheck() throws {
        for (phase,expected) in [("loading",PostFailure.stillLoading),("gate",.gate)] {
            let fields = ["url":target.absoluteString,"phase":phase]
            XCTAssertThrowsError(try RenderedPage.checked(fields,before:target,after:target,clip:clip)) {
                XCTAssertEqual($0 as? PostFailure,expected)
            }
        }
    }

    func testCommentOnlySignInDoesNotDiscardPublicTextOrReadBlockedRows() async throws {
        let body = "<div class='hb-article'>公开文章</div>"
        let thread = """
        <div class="link-comment">
          <div class="login-required">登录后查看评论</div>
          <div data-comment-id="11"><p class="comment-text">不可读</p></div>
        </div>
        """
        let site = PageAdapter.forURL(target)
        let visible = try await site.parse(html:page(body+thread).html,url:target,original:start.absoluteString,mode:.first,limit:10)
        XCTAssertEqual(visible.markdown,"公开文章")
        XCTAssertEqual(visible.bodyResult,.saved)
        XCTAssertTrue(visible.comments.isEmpty)
        XCTAssertTrue(visible.coverage.stop.contains("登录"))
        for blocked in ["<div class='login-required'>全文需要登录</div>" + body,
                        body + thread.replacingOccurrences(of:"login-required",with:"tcaptcha-transform")] {
            let denied = try await site.parse(html:page(blocked).html,url:target,original:start.absoluteString,mode:.visible,limit:10)
            XCTAssertEqual(denied.bodyResult,.failed)
            XCTAssertTrue(denied.comments.isEmpty)
        }
    }

    func testOversizedThreadOmissionIsVisibleWithoutDiscardingTheArticle() async throws {
        let html = """
        <body data-clipflow-omitted="comments">
          <div class="hb-bbs-link__content"><div class="post__content">正文末尾</div></div>
        </body>
        """
        let site = PageAdapter.forURL(target)
        for mode in [CommentMode.visible,.none] {
            let post = try await site.parse(html:html,url:target,original:start.absoluteString,mode:mode,limit:20)
            XCTAssertEqual(post.markdown,"正文末尾")
            XCTAssertEqual(post.bodyResult,.saved)
            XCTAssertTrue(post.warnings.contains { $0.contains("大小限制") })
            XCTAssertTrue(post.comments.isEmpty)
            XCTAssertEqual(post.coverage.stop.contains("评论区未随正文传入"),mode == .visible)
        }
    }

    @MainActor func testVisibleVerificationStopsBeforeContentAndNeverReloads() async throws {
        let gated = page("<div class='hb-article'>页面残留</div><div class='tcaptcha-transform'></div>")
        var capture = PostCapture()
        capture.delay = .zero
        do {
            _ = try await capture.run(for:clip,read:{ gated },reload:{ XCTFail("不能重试验证页面"); return false },progress:{ _ in })
            XCTFail("不能读取验证页面")
        } catch let issue as PostFailure { XCTAssertEqual(issue,.gate) }
        XCTAssertEqual(capture.samples,1)
    }
}
