import Foundation
import XCTest
import Intake
@testable import ClipCore

private actor PageServer: WebClient {
    var history: [String] = []
    let pages:[String:String]
    let goodPicture:String?
    let redirect:URL?
    init(_ pages:[String:String], goodPicture:String? = nil, redirect:URL? = nil) {
        self.pages = pages
        self.goodPicture = goodPicture
        self.redirect = redirect
    }
    func get(_ url:URL,image:Bool) async throws -> Fetch {
        let key = url.absoluteString
        history.append(key)
        if image, key == goodPicture {
            let png = Data(base64Encoded:"iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII=")!
            return Fetch(data:png,finalURL:url,type:"image/png")
        }
        guard let html = pages[key] else { throw URLError(.networkConnectionLost) }
        return Fetch(data:Data(html.utf8),finalURL:redirect ?? url,type:"text/html")
    }
}

final class CommentPageTests: XCTestCase {
    func testPublicRefetchCanReachNewReplyAfterAnEntireSavedFirstPage() async throws {
        let firstPage = first("?page=2")
        let server = PageServer([cool:firstPage,cool+"?page=2":second])
        let library = Library(inbox:inbox,web:server)
        let receipt = try inbox.start()
        receipt.input.link = cool
        receipt.input.html = firstPage
        try receipt.commit()
        let base = try await library.prepare(receipt.input,options:options)
        let job = try await library.enqueueRepair(base,kind:.comments)
        let input = try XCTUnwrap(inbox.list().first { $0.id == job })
        var limited = options
        limited.limit = 1
        let updated = try await library.prepare(input,options:limited)
        XCTAssertEqual(updated.comments.map(\.content),["原评论","回复","再次回复"])
        XCTAssertEqual(updated.commentRows.map(\.depth),[0,1,2])
        XCTAssertEqual(updated.coverage.limit,1)
        XCTAssertEqual(updated.coverage.requests,2)
        XCTAssertFalse(updated.canContinueComments)
        let calls = await server.history
        XCTAssertEqual(calls,[cool,cool+"?page=2"])
    }

    func testAlreadySavedThreadsDoNotSpendVisibleOrImportedReplyBudget() async throws {
        let server = PageServer([:])
        let library = Library(inbox:inbox,web:server)
        let receipt = try inbox.start()
        receipt.input.link = cool
        receipt.input.html = first("?page=2")
        try receipt.commit()
        let old = try await library.prepare(receipt.input,options:options)
        XCTAssertEqual(old.comments.map(\.id),["11","12"])
        var limited = options
        limited.limit = 1
        let pinned = """
        <div class="reply-list" data-feed-id="42">
          <div data-comment-id="11"><p class="reply-text">原楼再次展示</p></div>
          <a href="?page=2" rel="next">下一页</a>
        </div>
        """
        let url = try XCTUnwrap(URL(string:cool))
        let next = try XCTUnwrap(URL(string:cool + "?page=2"))
        var selected = VisibleReplies(old)
        try selected.append(RenderedPage(url:url,html:pinned,selection:nil),for:old,options:limited)
        XCTAssertEqual(selected.additions,0)
        XCTAssertNil(selected.budgetMessage(limited))
        XCTAssertEqual(selected.continuation(on:url,options:limited),next)
        try selected.append(RenderedPage(url:next,html:second,selection:nil),for:old,options:limited)
        XCTAssertEqual(selected.items.map(\.id),["11","12","13"])
        XCTAssertEqual(selected.additions,1)
        XCTAssertNotNil(selected.budgetMessage(limited))
        XCTAssertNil(selected.continuation(on:next,options:limited))
        let file = root.at("展开后.html")
        try Data(second.utf8).write(to:file)
        let job = try await library.enqueueReplyFiles([file],for:old,options:limited)
        let input = try XCTUnwrap(inbox.list().first { $0.id == job })
        let updated = try await Library(inbox:inbox,web:server).prepare(input,options:limited)
        XCTAssertEqual(updated.comments.map(\.content),["原评论","回复","再次回复"])
        XCTAssertEqual(updated.comments[1].likes,4)
        XCTAssertEqual(updated.commentRows.map(\.depth),[0,1,2])
        XCTAssertEqual(updated.coverage.fetched,3)
        let calls = await server.history
        XCTAssertTrue(calls.isEmpty)
    }

    func testResumeDoesNotRequeueAnOlderPageAcrossSinglePageBudgets() async throws {
        for address in [red,cool] {
            var clip = Clip()
            let url = try XCTUnwrap(URL(string:address))
            clip.platform = PageAdapter.forURL(url).name
            clip.sourceID = PageAdapter.forURL(url).contentID(url)
            clip.original = address
            clip.canonical = address
            let current = address + "?commentPage=3"
            clip.coverage.cursor = current
            let html = """
            <div class="comment-list">
              <div data-comment-id="37"><p class="comment-text">本页可读</p></div>
              <a rel="next" href="?commentPage=2">下一页</a>
            </div>
            """
            let server = PageServer([current:html])
            var limited = options
            limited.commentPageBudget = 1
            let batch = try await Library(inbox:inbox,web:server).resumeComments(clip,options:limited)
            XCTAssertEqual(batch.comments.map(\.id),["37"])
            XCTAssertNil(batch.coverage.cursor)
            let calls = await server.history
            XCTAssertEqual(calls,[current])
        }
    }

    func testBrowserNextLinkIsBoundToTheSelectedPageAndNeverFrozen() throws {
        for address in [red,cool] {
            let start = try XCTUnwrap(URL(string:address + "?session=test-only"))
            let next = try XCTUnwrap(URL(string:address + "?commentPage=2"))
            var clip = Clip()
            clip.platform = PageAdapter.forURL(start).name
            clip.sourceID = PageAdapter.forURL(start).contentID(start)
            clip.original = address
            clip.canonical = address
            var selection = VisibleReplies(clip)
            let html = """
            <div class="comment-list"><div data-comment-id="1"><p class="comment-text">原评论</p></div>
            <a rel="next" href="?commentPage=2#comments">下一页</a></div>
            """
            try selection.append(RenderedPage(url:start,html:html,selection:nil),for:clip,options:options)
            XCTAssertEqual(selection.continuation(on:start,options:options),next)
            XCTAssertNil(selection.continuation(on:next,options:options))
            var limited = options
            limited.commentPageBudget = 1
            XCTAssertNil(selection.continuation(on:start,options:limited))
            let data = try JSONEncoder().encode(selection)
            XCTAssertFalse(String(decoding:data,as:UTF8.self).contains("test-only"))
            let stored = try JSONDecoder().decode(VisibleReplies.self,from:data)
            XCTAssertNil(stored.continuation(on:start,options:options))
            XCTAssertEqual(stored.count,1)
            let repeated = html.replacingOccurrences(of:"id=\"1\"",with:"id=\"2\"")
            try selection.append(RenderedPage(url:next,html:repeated,selection:nil),for:clip,options:options)
            XCTAssertEqual(selection.count,2)
            XCTAssertNil(selection.continuation(on:next,options:options))
        }
    }

    func testPinnedBrowserPageCanAdvanceOnceWithoutInflatingCount() throws {
        for address in [red,cool] {
            let start = try XCTUnwrap(URL(string:address))
            let two = try XCTUnwrap(URL(string:address + "?replyPage=2"))
            let three = try XCTUnwrap(URL(string:address + "?replyPage=3"))
            var clip = Clip()
            clip.platform = PageAdapter.forURL(start).name
            clip.sourceID = PageAdapter.forURL(start).contentID(start)
            clip.original = address
            clip.canonical = address
            var batch = VisibleReplies(clip)
            var opt = options
            opt.commentPageBudget = 4
            func page(_ url:URL, _ comment:String, _ next:String) -> RenderedPage {
                let markup = """
                <div class="comment-list"><div data-comment-id="\(comment)"><p class="comment-text">置顶</p></div>
                  <a rel="next" href="\(next)">下一页</a></div>
                """
                return RenderedPage(url:url,html:markup,selection:nil)
            }
            try batch.append(page(start,"21","?replyPage=2"),for:clip,options:opt)
            let pinned = page(two,"21","?replyPage=3")
            try batch.append(pinned,for:clip,options:opt)
            XCTAssertThrowsError(try batch.append(pinned,for:clip,options:opt))
            XCTAssertEqual(batch.continuation(on:two,options:opt),three)
            XCTAssertEqual(batch.count,1)
            try batch.append(page(three,"22","?replyPage=2"),for:clip,options:opt)
            XCTAssertEqual(batch.pages,3)
            XCTAssertEqual(batch.count,2)
            XCTAssertNotEqual(batch.hasMore,true)
            XCTAssertNil(batch.continuation(on:three,options:opt))
        }
    }

    func testDocumentNextRequiresSamePostCommentParameterAndSectionAnchor() throws {
        for address in [red,cool] {
            let url = try XCTUnwrap(URL(string:address))
            let site = PageAdapter.forURL(url)
            func page(_ next:String, extra:String = "") throws -> URL? {
                let html = """
                <head><link rel="next" href="\(next)"></head>
                <body><div class="comment-list">\(extra)</div></body>
                """
                return try site.commentSlice(RenderedPage(url:url,html:html,selection:nil),source:address,links:true).next
            }
            XCTAssertEqual(try page("?commentPage=2#comments")?.absoluteString,address+"?commentPage=2")
            XCTAssertNil(try page("?page=2"))
            XCTAssertNil(try page("?commentPage=2#reply-99"))
            XCTAssertNil(try page("?commentPage=2&session=private"))
            XCTAssertNil(try page("?commentPage=2",extra:"<a rel='next' href='?replyPage=3'>下一页</a>"))
            XCTAssertEqual(try page("?page=2",extra:"<a rel='next' href='?page=2#reply-list'>下一页</a>")?.absoluteString,
                           address+"?page=2")
        }
    }

    let cool = "https://www.coolapk.com/feed/42"
    let red = "https://www.xiaohongshu.com/explore/abc"
    let root = FileManager.default.temporaryDirectory.at(UUID().uuidString)
    var inbox: Inbox { Inbox(root:root) }
    override func tearDownWithError() throws {
        if fm.fileExists(atPath:root.path) { try fm.removeItem(at:root) }
    }
    var options: Options {
        var opt = Options()
        opt.mode = .first
        opt.pictures = false
        return opt
    }
    func first(_ next:String) -> String {
        """
        <div id="feed-detail">
        <div class="feed-message">正文</div>
        <div class="feed-status"><div class="feed-reply"><a>126</a></div></div>
        <div class="feed-hot-reply">
          <div class="hot-reply-item"><div class="username-item"><p>作者</p><p>昨天<span>机型</span></p></div>
             <a class="reply-time" href="/feed/42?replyId=11">昨天</a>
             <p class="hot-reply-message">原评论</p>
             <div class="sub-reply-item" data-reply-id="12"><p class="reply-text">回复</p></div>
          </div>
          <div class="hot-reply-item"><p class="reply-text">无可靠标识</p></div>
          <a rel="next" href="\(next)">下一页</a>
        </div></div>
        """
    }
    let second = """
    <div data-feed-id="42"><div class="reply-list">
      <div class="reply-item" data-reply-id="12" data-likes="4"><p class="reply-message">重复</p></div>
      <div class="reply-item" data-reply-id="13" data-parent-id="11" data-reply-to="12">
        <p class="reply-message"><span class="reply-quote">原评论</span>再次回复</p></div>
      <a class="next" href="?page=2">重复</a>
    </div></div>
    """

    func testCoolapkDirectCommentPropertiesAndEncodedFooter() async throws {
        let html = """
        <div data-feed-id="42"><p class="feed-message">正文</p>
        <div class="reply-list">
          <div itemprop="comment"><link itemprop="url" href="/feed/42#reply-11">
            <span itemprop="author"><a itemprop="url" href="/u/example">原作者</a></span>
            <meta itemprop="datePublished" content="2025-01-03">
            <p itemprop="text">原评</p>
            <div itemprop="comment"><a itemprop="url" href="?replyId=12">评论链接</a>
              <p itemprop="text">子评</p></div>
          </div>
          <div itemprop="comment" itemid="?replyId=70" data-reply-id="71"><p itemprop="text">冲突</p></div>
          <div itemprop="comment"><link itemprop="url" href="/feed/43#reply-99"><p itemprop="text">其他帖</p></div>
        </div>
        <footer class="reply-pagination"><a href="?page=2">&#19979;一页</a></footer>
        </div>
        """
        let server = PageServer([cool:html,cool+"?page=2":second])
        _ = try inbox.enqueue(cool)
        let clip = try await Library(inbox:inbox,web:server).prepare(inbox.list()[0],options:options)
        let requests = await server.history
        XCTAssertEqual(requests,[cool,cool+"?page=2"])
        XCTAssertEqual(clip.comments.map(\.id),["11","12","13"])
        XCTAssertEqual(clip.comments.first?.time,"2025-01-03")
        XCTAssertEqual(clip.comments.first?.author,"原作者")
        XCTAssertEqual(clip.commentRows.map(\.depth),[0,1,2])
    }

    func testCoolapkRepliesAndPublicPageCycle() async throws {
        let server = PageServer([cool:first("?page=2"),cool+"?page=2":second])
        let library = Library(inbox:inbox,web:server)
        _ = try inbox.enqueue(cool)
        let c = try await library.prepare(inbox.list()[0],options:options)
        XCTAssertEqual(c.markdown,"正文")
        XCTAssertNil(c.author)
        XCTAssertEqual(c.comments.map(\.content),["原评论","回复","再次回复"])
        XCTAssertEqual(c.comments.first?.author,"作者")
        XCTAssertEqual(c.comments.first?.time,"昨天")
        XCTAssertEqual(c.comments.dropFirst().first?.likes,4)
        XCTAssertEqual(c.commentRows.map(\.depth),[0,1,2])
        XCTAssertEqual(c.coverage.total,126)
        XCTAssertEqual(c.coverage.requests,2)
        XCTAssertEqual(c.coverage.stop,"分页链接重复")
        let calls = await server.history
        XCTAssertEqual(calls,[cool,cool+"?page=2"])
        let saved = try await library.save(c)
        let markdown = try String(contentsOf:library.saved(saved.id).at("comments.md"),encoding:.utf8)
        XCTAssertTrue(markdown.contains("实取 3 条"))
        XCTAssertTrue(markdown.contains("来源显示 126 条"))
        XCTAssertTrue(markdown.contains("#### 未知作者 · 13"))
        XCTAssertTrue(markdown.contains("回复 12"))
        XCTAssertTrue(markdown.contains("赞 4"))
        let zip = try await library.export(saved,zipped:true)
        defer { try? fm.removeItem(at:zip.deletingLastPathComponent()) }
        let restored = try await Library(inbox:Inbox(root:root.at("new"))).restore(zip)
        XCTAssertEqual(restored.comments.map(\.parent),[nil,"11","12"])
        XCTAssertEqual(restored.coverage.requests,2)
    }

    func testLimitsSourceAndFailureDoNotDropRows() async throws {
        _ = try inbox.enqueue(cool)
        let input = try inbox.list()[0]
        for (next,mode,maxPages,requests) in [
            ("?page=2",CommentMode.visible,3,1), ("?page=2",.none,3,1),
            ("?page=2",.first,1,1), ("?page=2",.authorized,3,2),
            ("?cursor=secret",.first,3,1),("/feed/43?page=2",.first,3,1),
            ("?page=2&action=delete",.first,3,1), ("//example.org/feed/42?page=2",.first,3,1)
        ] {
            var settings = options
            settings.mode = mode
            settings.commentPageBudget = maxPages
            let server = PageServer([cool:first(next)])
            let library = Library(inbox:inbox,web:server)
            let result = try await library.prepare(input,options:settings)
            let calls = await server.history
            XCTAssertEqual(calls.count,requests)
            XCTAssertEqual(result.comments.count,mode == .none ? 0 : 2)
            if requests == 2 { XCTAssertTrue(result.coverage.stop.contains("失败")) }
            if maxPages == 1 { XCTAssertEqual(result.coverage.stop,"达到页数上限") }
        }
        var supplied = input
        supplied.html = first("?page=2")
        let offline = PageServer([:])
        let c = try await Library(inbox:inbox,web:offline).prepare(supplied,options:options)
        let calls = await offline.history
        XCTAssertTrue(calls.isEmpty)
        XCTAssertEqual(c.comments.count,2)
    }

    func testRedNoteSiblingRepliesAcrossUserSelectedPagesAndRelaunch() async throws {
        let receipt = try inbox.start()
        receipt.input.link = red
        receipt.input.html = "<div id='detail-desc'>不覆盖正文</div>"
        try receipt.commit()
        let server = PageServer([:])
        let library = Library(inbox:inbox,web:server)
        let clip = try await library.prepare(receipt.input,options:options)
        var batch = VisibleReplies(clip)
        let a = RenderedPage(url:URL(string:red)!,html:"""
        <div class="parent-comment">
          <div class="comment-item" id="comment-p"><p class="content">主评论</p></div>
          <div class="reply-container">
            <div class="comment-item" id="comment-q"><p class="content">回复</p></div>
          </div>
        </div>
        """,selection:nil)
        let b = RenderedPage(url:a.url,html:"""
        <div class="comment-item" id="comment-q"><p class="content">重复</p></div>
        <div class="comment-item" id="comment-r" data-parent-id="p" data-target-comment-id="comment-q">
        <p class="content">回复第二层</p></div>
        """,selection:nil)
        try batch.append(a,for:clip,options:options)
        XCTAssertThrowsError(try batch.append(a,for:clip,options:options))
        let mismatch = RenderedPage(url:URL(string:red+"1")!,html:b.html,selection:nil)
        XCTAssertThrowsError(try batch.append(mismatch,for:clip,options:options))
        try batch.append(b,for:clip,options:options)
        XCTAssertEqual(batch.pages,2)
        let job = try await library.enqueueRepair(clip,kind:.comments,replies:batch)
        try await library.discard(clip.id)
        let input = try XCTUnwrap(inbox.list().first { $0.id == job })
        XCTAssertNil(input.html)
        let c = try await Library(inbox:inbox,web:server).prepare(input,options:options)
        XCTAssertEqual(c.markdown,clip.markdown)
        XCTAssertEqual(c.comments.map(\.content),["主评论","回复","回复第二层"])
        XCTAssertEqual(c.commentRows.map(\.depth),[0,1,2])
        XCTAssertEqual(c.coverage.mode,.visible)
        XCTAssertEqual(c.coverage.requests,0)
        let calls = await server.history
        XCTAssertTrue(calls.isEmpty)
    }

    func testExpiredSignatureRefetchKeepsIDsAndActualFile() async throws {
        let old = "https://image.coolapk.com/a.png?token=expired"
        let new = "https://image.coolapk.com/a.png?token=current"
        let r = try inbox.start()
        r.input.link = cool
        r.input.html = "<div class='feed-message'>原文<img src='\(old)'></div>"
        try r.commit()
        let page = "<div class='feed-message'>改变<img src='/other.jpg'><img src='\(new)'></div>"
        let server = PageServer([cool:page],goodPicture:new)
        let library = Library(inbox:inbox,web:server)
        let c = try await library.prepare(r.input)
        try await library.enqueueRepair(c,kind:.images)
        let task = try inbox.list()[0]
        let fixed = try await library.prepare(task)
        let calls = await server.history
        XCTAssertEqual(calls,[old,old,cool,new])
        XCTAssertEqual(fixed.pictures.map(\.id),c.pictures.map(\.id))
        XCTAssertEqual(fixed.pictures.first?.source,new)
        XCTAssertEqual(fixed.markdown,"原文![](assets/0.png)")
        let saved = try await library.save(fixed)
        XCTAssertEqual(try BundleIO.check(library.saved(saved.id)).pictures.first?.result,.saved)
    }

    func testExpiredResourceCannotMovePostsRolesOrRenditions() async throws {
        let key = String(repeating:"a",count:40)
        let old = "https://sns-webpic-qc.xhscdn.com/old/path/\(key)!h5_large"
        let new = "https://sns-webpic-qc.xhscdn.com/new/path/\(key)!h5_large"
        let r = try inbox.start()
        r.input.link = red
        r.input.html = "<div id='detail-desc'>文字<img src='\(old)'></div>"
        try r.commit()
        let server = PageServer([:],goodPicture:new)
        let library = Library(inbox:inbox,web:server)
        let c = try await library.prepare(r.input)
        var current = c
        current.assets[0].source = new
        XCTAssertEqual(c.replacementURLs(from:current).count,1)
        current.assets[0].role = .thumbnail
        XCTAssertTrue(c.replacementURLs(from:current).isEmpty)
        current.assets[0].role = .image
        current.assets[0].source = new + "_smaller"
        XCTAssertTrue(c.replacementURLs(from:current).isEmpty)
        current.assets[0].source = new
        current.assets.append(current.assets[0])
        XCTAssertTrue(c.replacementURLs(from:current).isEmpty)
        current.assets.removeLast()
        current.sourceID = "other"
        XCTAssertTrue(c.replacementURLs(from:current).isEmpty)
        let selected = RenderedPage(url:URL(string:red)!,html:r.input.html!.replacingOccurrences(of:old,with:new),selection:nil)
        try await library.enqueueRepair(c,kind:.images,page:selected)
        let result = try await library.prepare(inbox.list()[0])
        let calls = await server.history
        XCTAssertEqual(calls,[old,new])
        XCTAssertEqual(result.assets.first?.result,.saved)
    }

    func testLoadedHeyBoxGalleryAndArticleAreBoundToThePost() async throws {
        let url = URL(string:"https://www.xiaoheihe.cn/app/bbs/link/981772cbd935")!
        let site = PageAdapter.forURL(url)
        let header = """
        <div class="link-section-user"><a class="link-user__user-wrapper" href="/app/user/profile/123">
          <img class="hb-avatar__image" src="//imgheybox1.max-c.com/u.png">
          <span class="link-user__username">发帖人</span><span class="link-data__time">03-19</span>
          <span class="link-data__ip">地点</span></a></div>
        <div class="link-section-title"><h1 class="section-title__content">标题</h1></div>
        """
        let gallery = """
        <div class="image-text__container">
          <div class="header-image__item-image"><img src="//imgheybox1.max-c.com/2.jpg"></div>
          <div class="header-image__item-image"><img src="//imgheybox1.max-c.com/1.jpg"></div>
          \(header)
          <div class="image-text__content"><p>实测图文</p><div class="com-game-card">
            <time datetime="2023-04-01"></time>推荐商品<img src="/game.jpg"></div></div>
        </div>
        """
        let article = """
        <div class="post__container">
          <div class="post__header-image"><img class="post_header-image-item" src="/cover.jpg"></div>
          \(header)
          <div class="post__content"><div class="hb-article"><h2>长文</h2><img data-src="/a.png"></div></div>
        </div>
        """
        func read(_ content:String) async throws -> Clip {
            try await site.parse(html:"""
            <div class="hb-bbs-link__content">\(content)
              <div class="link-comment"><div class="comment__comment-header">评论（3）</div>
                <div class="link-comment__comment-item" data-comment-id="7">
                  <div class="info-box__username">他人</div><p class="comment-item__content">评论</p>
                  <div class="comment-children-item" data-id="8"><span class="children-item__comment-content">回复</span></div>
                </div>
              </div>
            </div><div class="image-text__content">另一篇</div>
            """,url:url,original:url.absoluteString,mode:.visible,limit:10)
        }
        let c = try await read(gallery)
        XCTAssertEqual(c.title,"标题")
        XCTAssertEqual(c.author,"发帖人")
        XCTAssertEqual(c.handle,"123")
        XCTAssertEqual(c.publishedText,"03-19")
        XCTAssertNil(c.published)
        XCTAssertEqual(c.markdown,"实测图文")
        XCTAssertEqual(c.pictures.map(\.role),[.image,.image,.avatar])
        XCTAssertEqual(c.pictures.first?.source,"https://imgheybox1.max-c.com/2.jpg")
        XCTAssertEqual(c.comments.map(\.content),["评论","回复"])
        XCTAssertEqual(c.comments.last?.parent,"7")
        XCTAssertEqual(c.coverage.total,3)
        let long = try await read(article.replacingOccurrences(of:"class=\"link-data__time\"",with:"class=\"link-data__time\" data-published-at=\"2026-03-19 15:10\""))
        XCTAssertEqual(long.pictures.map(\.role),[.cover,.image,.avatar])
        XCTAssertTrue(long.markdown.contains("## 长文"))
        XCTAssertNotNil(long.published)
        XCTAssertEqual(long.publishedText,"03-19")
        let edited = try await read(gallery.replacingOccurrences(of:"03-19",with:"编辑于 03-19"))
        XCTAssertNil(edited.publishedText)
        XCTAssertNil(edited.published)
        XCTAssertEqual(edited.modifiedText,"编辑于 03-19")
        XCTAssertTrue(try BundleIO.article(edited).contains("编辑于 03-19"))
        let photo = URL(string:"http://imgheybox1.max-c.com/2.jpg?auth_key=test")!
        let request = PublicWeb.pictureRequest(photo,page:url)
        XCTAssertEqual(request.url?.scheme,"https")
        XCTAssertEqual(request.value(forHTTPHeaderField:"Referer"),"https://www.xiaoheihe.cn/")
    }

    func testResumePublishedRedNotePaginationWithoutReplayingOldBudget() async throws {
        let html = """
        <div class='note-container'><p id='detail-desc'>正文</p>
          <div class='comments-container'>
            <div id='comment-p' class='comment-item'><p class='content'>原楼</p></div>
            <a rel='next' href='?commentPage=2'>更多</a>
          </div></div>
        """
        let next = red + "?commentPage=2"
        let follow = """
        <div data-note-id='abc' class='comments-container'>
            <div id='comment-p' class='comment-item'><p class='content'>重复</p></div>
            <div id='comment-q' class='comment-item' data-target-comment-id='p'><p class='content'>回复</p></div>
            <div id='comment-r' class='comment-item' data-target-comment-id='q'><p class='content'>第二层</p></div>
        </div>
        """
        _ = try inbox.enqueue(red)
        let server = PageServer([red:html,next:follow])
        let library = Library(inbox:inbox,web:server)
        var limited = options
        limited.commentPageBudget = 1
        let c = try await library.prepare(inbox.list()[0],options:limited)
        let saved = try await library.save(c)
        XCTAssertEqual(saved.coverage.cursor,next)
        var tampered = saved
        tampered.coverage.cursor = red + "?commentPage=2&other=1"
        XCTAssertFalse(tampered.canContinueComments)
        tampered.coverage.cursor = "https://example.org/explore/abc?commentPage=2"
        XCTAssertFalse(tampered.canContinueComments)
        try await library.enqueueRepair(saved,kind:.moreComments)
        limited.limit = 1
        let resumed = try await Library(inbox:inbox,web:server).prepare(inbox.list()[0],options:limited)
        XCTAssertEqual(resumed.comments.map(\.id),["p","q"])
        XCTAssertTrue(resumed.canContinueComments)
        try await library.enqueueRepair(resumed,kind:.moreComments)
        let last = try await library.prepare(inbox.list()[0],options:limited)
        XCTAssertEqual(last.comments.map(\.content),["原楼","回复","第二层"])
        XCTAssertEqual(last.commentRows.map(\.depth),[0,1,2])
        XCTAssertFalse(last.canContinueComments)
        XCTAssertEqual(last.coverage.fetched,3)
        let requests = await server.history
        XCTAssertEqual(requests,[red,next,next])
    }

    func testCoolapkIllustratedArticle() async throws {
        let url = URL(string:cool)!
        let html = """
        <div id='feed-detail'>
          <div class='message-cover'><img src='/cover.jpg'></div>
          <div class='message-title'><p>长图文</p></div>
          <div class='common-userinfo-group'><div class='username-item'><p>作者</p>
            <p>2024-11-03&nbsp;<span>设备</span></p></div></div>
          <div class='feed-article-message'><p>第一段<img class='feed-emoji' src='/emoji.png' alt='[笑]'></p>
            <div class='message-image-item'><img class='message-image' src='/1.jpg'></div>
            <p>第二段</p><div class='message-image-item'><img class='message-image' src='/2.jpg'></div></div>
          <div class='feed-status'><div class='feed-reply'><a>159</a></div></div>
          <div class='feed-hot-reply'><div class='hot-reply-footer'>去应用查看</div></div>
        </div>
        """
        let c = try await PageAdapter.forURL(url).parse(html:html,url:url,original:cool,mode:.first,limit:50)
        XCTAssertEqual(c.bodyResult,.saved)
        XCTAssertEqual(c.title,"长图文")
        XCTAssertEqual(c.author,"作者")
        XCTAssertEqual(c.publishedText,"2024-11-03")
        XCTAssertNil(c.published)
        XCTAssertEqual(c.pictures.map(\.role),[.cover,.image,.image])
        XCTAssertTrue(c.markdown.contains("第一段[笑]"))
        XCTAssertTrue(c.markdown.contains("第二段"))
        XCTAssertFalse(c.markdown.contains("去应用查看"))
        XCTAssertEqual(c.coverage.total,159)
        XCTAssertEqual(c.coverage.stop,"仅有评论计数，未取得原评论")
        XCTAssertTrue(c.comments.isEmpty)
    }

    func testVisibleDOMAndStructuredReplyTargetsBindImagesAfterLimit() async throws {
        let photo = "https://sns-na-i4.xhscdn.com/photo.jpg"
        let html = """
        <div class="note-view-container">
          <div id="detail-desc">某篇文章</div>
          <div class="parent-comment">
             <div class="comment-item" id="comment-p"><div class="content">主评论</div></div>
             <div class="reply-container"><div class="comment-item" id="comment-q"><div class="content">第一层</div></div>
             <div class="comment-item" id="comment-r"><div class="content">第二层</div></div></div>
          </div>
        </div>
        <script>window.__SETUP_SERVER_STATE__={"LAUNCHER_SSR_STORE_PAGE_DATA":{
        "noteData":{"noteId":"abc","desc":"某篇文章"},
        "commentData":{"hasMore":true,"commentCount":26,"cursor":"never-store","comments":[
        {"noteId":"abc","id":"p","content":"主评论","status":0,"subCommentCount":20,"subComments":[
          {"noteId":"abc","id":"q","content":"第一层","status":0},
          {"noteId":"abc","id":"r","content":"第二层","status":0,"targetComment":{"id":"q"},
           "pictures":[{"url":"\(photo)","originUrl":"https://example.com/other.jpg"}]}]},
        {"noteId":"abc","id":"hidden","content":"已删除","status":4,"pictures":[{"url":"https://sns-na-i4.xhscdn.com/hidden"}]}
        ]}}};</script>
        """
        let server = PageServer([red:html],goodPicture:photo)
        let store = Library(inbox:inbox,web:server)
        let receipt = try inbox.start()
        receipt.input.link = red
        try receipt.commit()
        var settings = options
        settings.pictures = true
        settings.limit = 2
        let limited = try await store.prepare(receipt.input,options:settings)
        XCTAssertEqual(limited.comments.map(\.id),["p","q"])
        XCTAssertTrue(limited.assets.isEmpty)
        let saved = try await store.save(limited)
        try await store.enqueueRepair(saved,kind:.comments)
        settings.limit = 50
        let expanded = try await store.prepare(inbox.list()[0],options:settings)
        XCTAssertEqual(expanded.comments.map(\.parent),[nil,"p","q"])
        XCTAssertEqual(expanded.commentRows.map(\.depth),[0,1,2])
        XCTAssertEqual(expanded.commentRows.map(\.capturedReplies),[2,1,0])
        XCTAssertEqual(expanded.comments.last?.assets,expanded.assets.map(\.id))
        XCTAssertEqual(expanded.assets.first?.role,.comment)
        XCTAssertEqual(expanded.assets.first?.result,.saved)
        XCTAssertFalse(expanded.canContinueComments)
        XCTAssertEqual(expanded.coverage.total,26)
        XCTAssertFalse(expanded.markdown.contains("assets/"))
        let requests = await server.history
        XCTAssertEqual(requests,[red,red,photo])
        let archived = try await store.save(expanded)
        let commentText = try String(contentsOf:store.saved(archived.id).at("comments.md"),encoding:.utf8)
        XCTAssertTrue(commentText.contains("![评论附件](assets/0.png)"))
        XCTAssertFalse(try String(contentsOf:store.saved(archived.id).at("article.md"),encoding:.utf8).contains("assets/0.png"))
        let zip = try await store.export(archived,zipped:true)
        defer { try? fm.removeItem(at:zip.deletingLastPathComponent()) }
        let restored = try await Library(inbox:Inbox(root:root.at("clean"))).restore(zip)
        XCTAssertEqual(restored.comments.last?.assets,archived.comments.last?.assets)
        XCTAssertTrue(restored.comments.last?.directTarget == true)
        XCTAssertTrue(try BundleIO.check(store.saved(saved.id)).assets.isEmpty)
    }

    func testManualHTMLPagesValidateSourceAndKeepThreadPicturesOffline() async throws {
        let server = PageServer([:])
        let store = Library(inbox:inbox,web:server)
        let receipt = try inbox.start()
        receipt.input.link = cool
        receipt.input.html = "<div id='feed-detail'><div class='feed-message'>保留原文</div></div>"
        try receipt.commit()
        let old = try await store.prepare(receipt.input,options:options)
        let one = root.at("第一页.html"), two = root.at("第二页.html")
        func write(_ file:URL,_ url:String,_ content:String) throws {
            let html = """
            <head><link rel="canonical" href="\(url)"></head><body>
            <script>document.write("不运行")</script>
            <div class="feed-hot-reply">\(content)<a href="?page=3">下一页</a></div>
            </body>
            """
            try Data(html.utf8).write(to:file)
        }
        try write(one,cool,"""
            <div class="hot-reply-item" id="reply-11"><p class="reply-message">主楼</p>
            <div class="reply-pics"><img src="//image.coolapk.com/reply.jpg"></div>
            <div class="sub-reply-item" data-reply-id="12"><div class="reply-text">子楼</div></div></div>
            """)
        let follow = """
            <div class="reply-item" data-reply-id="13" data-parent-id="11"><span class="reply-target" data-target-reply-id="12">引用作者</span>
              <div class="reply-text">楼中楼</div></div>
            """
        try write(two,cool+"7",follow)
        do {
            try await store.enqueueReplyFiles([one,two],for:old,options:options)
            XCTFail("不得接受其他帖子或部分提交")
        } catch {}
        XCTAssertEqual(try inbox.list().count,1)
        try write(two,cool+"?page=2",follow)
        let id = try await store.enqueueReplyFiles([one,two],for:old,options:options)
        try fm.removeItem(at:one)
        try fm.removeItem(at:two)
        let job = try XCTUnwrap(inbox.list().first(where:{ $0.id == id }))
        XCTAssertNil(job.html)
        let loaded = try await Library(inbox:inbox,web:server).prepare(job,options:options)
        XCTAssertEqual(loaded.markdown,"保留原文")
        XCTAssertEqual(loaded.comments.map(\.content),["主楼","子楼","楼中楼"])
        XCTAssertEqual(loaded.comments.map(\.parent),[nil,"11","12"])
        XCTAssertEqual(loaded.comments.first?.assets,loaded.assets.map(\.id))
        XCTAssertEqual(loaded.assets.first?.result,.skipped)
        XCTAssertNil(loaded.coverage.cursor)
        XCTAssertEqual(loaded.coverage.requests,0)
        XCTAssertTrue(loaded.coverage.scope.contains("HTML"))
        let calls = await server.history
        XCTAssertTrue(calls.isEmpty)
    }

    func testOnlyFollowNextLabelInsideCommentNavigation() async throws {
        let a = first("?page=2").replacingOccurrences(of:"rel=\"next\" ",with:"")
        let server = PageServer([cool:a,cool+"?page=2":second])
        _ = try inbox.enqueue(cool)
        let library = Library(inbox:inbox,web:server)
        let c = try await library.prepare(inbox.list()[0],options:options)
        XCTAssertEqual(c.comments.map(\.id),["11","12","13"])
        let calls = await server.history
        XCTAssertEqual(calls,[cool,cool+"?page=2"])
        let adversarial = "<div class='feed-hot-reply'><div class='hot-reply-item' data-id='11'><p class='reply-text'><a href='?page=3'>下一页</a></p></div></div>"
        let url = URL(string:cool)!
        let page = RenderedPage(url:url,html:adversarial,selection:nil)
        XCTAssertNil(try PageAdapter.forURL(url).commentSlice(page,source:cool,links:true).next)
    }

    func testImageOnlyRootAndNestedTargetCannotLeakAnotherHostsFile() async throws {
        let html = """
        <div id="feed-detail">
          <div class="feed-message">原文</div>
          <div class="feed-hot-reply">
            <div class="hot-reply-item" id="reply-14">
              <div class="reply-images"><img src="//image.coolapk.com/reply.jpg"></div>
              <div class="sub-reply-item" data-reply-id="15">
                <p class="reply-text">第一层</p>
              </div>
              <div class="sub-reply-item" data-reply-id="16" data-parent-id="14">
                <span class="reply-target" data-comment-id="15">引用</span>
                <p class="reply-text">第二层</p>
              </div>
            </div>
            <div class="hot-reply-item" id="reply-17">
              <div class="reply-images"><img src="https://image.coolapk.com.example.net/unrelated.jpg"></div>
            </div>
          </div>
        </div>
        """
        let server = PageServer([cool:html],goodPicture:"https://image.coolapk.com/reply.jpg")
        _ = try inbox.enqueue(cool)
        var settings = options
        settings.pictures = true
        let library = Library(inbox:inbox,web:server)
        let parsed = try await library.prepare(inbox.list()[0],options:settings)
        XCTAssertEqual(parsed.comments.map(\.content),["","第一层","第二层"])
        XCTAssertEqual(parsed.comments.map(\.parent),[nil,"14","15"])
        XCTAssertEqual(parsed.comments.first?.assets.count,1)
        XCTAssertTrue(parsed.comments.last?.directTarget == true)
        let requests = await server.history
        XCTAssertEqual(requests,[cool,"https://image.coolapk.com/reply.jpg"])
    }

    func testImportedNoteWithOnlyServerIdentityHonorsVisibilityAndDoesNotRequestCursor() async throws {
        let server = PageServer([red:"<div data-note-id='abc'><div id='detail-desc'>原文</div></div>"])
        let service = Library(inbox:inbox,web:server)
        try inbox.enqueue(red)
        let old = try await service.prepare(inbox.list()[0],options:options)
        let file = root.at("note.html")
        let html = """
        <script>window.__SETUP_SERVER_STATE__={"LAUNCHER_SSR_STORE_PAGE_DATA":{
        "noteData":{"noteId":"abc"},"commentData":{"hasMore":true,"commentCount":20,"cursor":"untrusted",
        "comments":[{"noteId":"abc","id":"1","content":"主楼","status":0,"subComments":[
        {"noteId":"abc","id":"2","content":"第一层","status":0},
        {"noteId":"abc","id":"3","content":"第二层","status":0,"targetComment":{"id":"2"}}]}]}}};</script>
        """
        var visible = options
        visible.mode = .visible
        for (source,settings) in [(html,visible),(html.replacingOccurrences(of:"abc",with:"other"),options),
                                  ("<meta property='og:url' content='https://www.coolapk.com/feed/42'>" + html,options)] {
            try Data(source.utf8).write(to:file)
            do {
                try await service.enqueueReplyFiles([file],for:old,options:settings)
                XCTFail("拒绝超出可见范围或身份冲突的输入")
            } catch {}
        }
        try Data(html.utf8).write(to:file)
        let id = try await service.enqueueReplyFiles([file],for:old,options:options)
        let job = try XCTUnwrap(inbox.list().first { $0.id == id })
        XCTAssertFalse(String(decoding:job.visibleReplies ?? Data(),as:UTF8.self).contains("untrusted"))
        try fm.removeItem(at:file)
        let next = try await Library(inbox:inbox,web:server).prepare(job,options:options)
        XCTAssertEqual(next.comments.map(\.parent),[nil,"1","2"])
        XCTAssertEqual(next.markdown,old.markdown)
        XCTAssertEqual(next.coverage.mode,.first)
        XCTAssertEqual(next.coverage.total,20)
        XCTAssertEqual(next.coverage.requests,0)
        XCTAssertNil(next.coverage.cursor)
        XCTAssertTrue(next.coverage.stop.contains("还有更多"))
        let history = await server.history
        XCTAssertEqual(history,[red])
    }

    func testFileRequiresPostEvidenceIndependentOfBaseURL() throws {
        let base = URL(string:cool)!
        let site = PageAdapter.forURL(base)
        let row = "<p class='reply-item' data-reply-id='9'><span class='reply-text'>评论</span></p>"
        func ids(_ page:String) throws -> [String] {
            try site.commentSlice(RenderedPage(url:base,html:page,selection:nil),source:cool,links:false,fileMode:.visible).items.map(\.id)
        }
        XCTAssertThrowsError(try ids("<link rel='canonical' href='?page=2'>" + row))
        XCTAssertThrowsError(try ids("<div data-feed-id='55'>\(row)</div>"))
        XCTAssertThrowsError(try ids("<div class='feed-hot-reply'><div class='hot-reply-footer'>打开 App</div></div>"))
        XCTAssertEqual(try ids("<div data-feed-id='42'>\(row)</div>"),["9"])
    }

    func testRefreshingAReplyPictureRequiresTheOriginalOwnerAndScope() async throws {
        let old = "https://image.coolapk.com/photo.jpg?token=old"
        let new = "https://image.coolapk.com/photo.jpg?token=new"
        func page(_ url:String) -> String {
            """
            <div data-feed-id="42"><div class="feed-message">文章</div>
              <div class="reply-list"><div class="reply-item" data-id="11"><div class="reply-text">主楼</div>
              <div class="reply-images"><img src="\(url)"></div></div></div>
            </div>
            """
        }
        let server = PageServer([cool:page(new)],goodPicture:new)
        let store = Library(inbox:inbox,web:server)
        let receipt = try inbox.start()
        receipt.input.link = cool
        receipt.input.html = page(old)
        try receipt.commit()
        var opt = options
        opt.pictures = true
        let c = try await store.prepare(receipt.input,options:opt)
        let picture = try XCTUnwrap(c.failedPictures.first)
        var refresh = c
        refresh.assets[0].source = new
        XCTAssertEqual(c.replacementURLs(from:refresh)[picture.id],new)
        refresh.comments[0].id = "12"
        XCTAssertTrue(c.replacementURLs(from:refresh).isEmpty)
        let saved = try await store.save(c)
        let repair = try await store.enqueueRepair(saved,kind:.images)
        let task = try XCTUnwrap(inbox.list().first { $0.id == repair })
        let repaired = try await store.prepare(task,options:opt)
        XCTAssertEqual(repaired.assets.first?.source,new)
        XCTAssertEqual(repaired.assets.first?.id,picture.id)
        XCTAssertEqual(repaired.assets.first?.result,.saved)
        XCTAssertEqual(repaired.comments.first?.assets,[picture.id])
        XCTAssertEqual(repaired.markdown,saved.markdown)
        let next = try await store.enqueueRepair(saved,kind:.images)
        opt.mode = .none
        let limited = try await store.prepare(inbox.list().first { $0.id == next }!,options:opt)
        XCTAssertEqual(limited.assets.first?.source,old)
        XCTAssertEqual(limited.assets.first?.result,.failed)
    }

    func testNextPublicHTMLPageWithEmbeddedRepliesStopsAtOpaqueCursor() async throws {
        let head = """
        <div data-note-id="abc"><div id="detail-desc">文章</div>
         <div class="comments-container"><div id="comment-main" class="comment-item"><span class="content">主楼</span></div>
         <a rel="next" href="?commentPage=2">下一页</a></div></div>
        """
        let tail = """
        <script>window.__SETUP_SERVER_STATE__={"LAUNCHER_SSR_STORE_PAGE_DATA":{"noteData":{"noteId":"abc"},
        "commentData":{"hasMore":true,"cursor":"private","commentCount":42,"comments":[
        {"id":"main","status":0,"noteId":"abc","content":"重复","subComments":[
        {"id":"q","noteId":"abc","status":0,"content":"回复"},
        {"id":"r","noteId":"abc","status":0,"content":"嵌套","targetComment":{"id":"q"}}]}]}}};</script>
        """
        let server = PageServer([red:head,red+"?commentPage=2":tail])
        try inbox.enqueue(red)
        let library = Library(inbox:inbox,web:server)
        let clip = try await library.prepare(inbox.list()[0],options:options)
        XCTAssertEqual(clip.comments.map(\.content),["主楼","回复","嵌套"])
        XCTAssertEqual(clip.comments.map(\.parent),[nil,"main","q"])
        XCTAssertEqual(clip.coverage.total,42)
        XCTAssertTrue(clip.coverage.stop.contains("未提供公开翻页链接"))
        XCTAssertNil(clip.coverage.cursor)
        let actual = await server.history
        XCTAssertEqual(actual,[red,red+"?commentPage=2"])
    }
}
