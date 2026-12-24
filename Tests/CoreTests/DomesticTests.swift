import Foundation
import Intake
import XCTest
@testable import ClipCore

private struct PageResponse: WebClient {
    var url: URL
    var html: String
    func get(_ address: URL, image: Bool) async throws -> Fetch {
        guard !image else { throw URLError(.fileDoesNotExist) }
        return Fetch(data:Data(html.utf8),finalURL:url,type:"text/html")
    }
}

final class DomesticTests: XCTestCase {
    let base = FileManager.default.temporaryDirectory.at(UUID().uuidString)
    override func tearDownWithError() throws {
        if fm.fileExists(atPath:base.path) { try fm.removeItem(at:base) }
    }
    private func parse(_ address: String, _ html: String, mode: CommentMode = .visible, limit: Int = 15) async throws -> Clip {
        let url = try XCTUnwrap(URL(string:address))
        return try await PageAdapter.forURL(url).parse(html:html,url:url,original:address,mode:mode,limit:limit)
    }

    func testXHSNoteScopeAndReplies() async throws {
        let url = "https://www.xiaohongshu.com/explore/abc?needed=1"
        let html = """
        <div data-note-id="def"><h1>推荐</h1><div class="note-content">无关正文</div>
          <div data-comment-id="x"><span class="content">其他</span></div></div>
        <div id="noteContainer" data-note-id="abc">
          <div class="author-wrapper"><a href="/user/profile/xyz"><span class="username">作者</span></a></div>
          <div class="note-content"><div id="detail-title">游记</div><div id="detail-desc">第一段<br>第二段</div></div>
          <div class="bottom-container"><span class="date">编辑于 2026-02-18 19:03 上海</span></div>
          <div class="swiper-slide swiper-slide-duplicate"><img src="/duplicated.jpg"></div>
          <div class="swiper-slide"><img data-original="/a.jpg" src="/tiny.jpg"></div>
          <div class="swiper-slide"><img data-lazy-src="/b.jpg"></div>
          <div class="comments-container"><div class="total">共 31 条评论</div>
            <div class="comment-item" id="comment-1"><a class="name">甲</a><span class="content">原评论</span>
              <div class="comment-item" id="comment-2"><a class="name">乙</a><span class="content">回复</span></div></div>
            <div class="comment-item" id="comment-2"><span class="content">重复</span></div>
          </div>
        </div>
        """
        let c = try await parse(url,html)
        XCTAssertEqual(c.title,"游记")
        XCTAssertEqual(c.author,"作者")
        XCTAssertEqual(c.handle,"xyz")
        XCTAssertEqual(c.canonical,url)
        XCTAssertEqual(c.markdown,"第一段  \n第二段")
        XCTAssertNil(c.publishedText)
        XCTAssertEqual(c.modified,ISO8601DateFormatter().date(from:"2026-02-18T11:03:00Z"))
        XCTAssertEqual(c.assets.compactMap { $0.source.flatMap { URL(string:$0)?.path } },["/a.jpg","/b.jpg"])
        XCTAssertEqual(c.comments.map(\.id),["1","2"])
        XCTAssertEqual(c.comments.last?.parent,"1")
        XCTAssertEqual(c.comments.map(\.content),["原评论","回复"])
        XCTAssertEqual(c.coverage.total,31)
        let limited = try await parse(url,html,mode:.first,limit:1)
        XCTAssertEqual(limited.comments.map(\.id),["1"])
        XCTAssertEqual(limited.coverage.stop,"达到条数上限")
    }

    func testCoolapkArticleAndDates() async throws {
        let html = """
        <div class="feed-detail" data-feed-id="330">
          <a class="feed-user-name" href="/u/123">小李</a>
          <span class="feed-time">2026年2月9日 11:12</span>
          <h1 class="feed-title">工具笔记</h1>
          <div class="feed-message"><p>第一段</p><blockquote>摘录</blockquote></div>
          <div class="feed-pics"><img data-src="/image.png"></div>
          <div class="reply-item" data-id="11"><span class="reply-author">甲</span><p class="reply-message">回答</p></div>
        </div>
        <div class="image-list"><img src="/other.jpg"></div>
        """
        let url = "https://www.coolapk.com/feed/330?s=test"
        let c = try await parse(url,html)
        XCTAssertEqual(c.title,"工具笔记")
        XCTAssertEqual(c.author,"小李")
        XCTAssertEqual(c.handle,"123")
        XCTAssertEqual(c.published,ISO8601DateFormatter().date(from:"2026-02-09T03:12:00Z"))
        XCTAssertEqual(c.comments.first?.content,"回答")
        XCTAssertTrue(c.markdown.contains("> 摘录"))
        XCTAssertFalse(c.markdown.contains("回答"))
        XCTAssertEqual(c.assets.count,1)
        let recent = try await parse(url,html.replacingOccurrences(of:"2026年2月9日 11:12",with:"昨天 11:12"),mode:.none)
        XCTAssertEqual(recent.publishedText,"昨天 11:12")
        XCTAssertNil(recent.published)
        XCTAssertTrue(recent.comments.isEmpty)
        XCTAssertNil(PageAdapter.localTime("2026-02-31 11:00"))
    }

    func testCoolapkMobileHeaderAndStatusAreNotComments() async throws {
        let html = """
        <title>【标题... 来自 作者 - 酷安</title>
        <div id="feed-detail">
          <div class="common-userinfo-group">
            <div class="avatar-item"><img src="http://example.org/avatar.jpg"></div>
            <div class="username-item"><p>作者</p><p>1个星期前&nbsp;<span>设备型号</span></p></div>
          </div>
          <div class="feed-message"><p>【完整标题】<br>测试内容</p></div>
          <div class="message-image-group"><img class="message-image" src="//image.coolapk.com/test.m.jpg"></div>
          <div class="feed-status"><div class="feed-reply"><a>142</a></div></div>
          <div class="feed-hot-reply"><p>打开应用</p></div>
        </div>
        """
        let c = try await parse("https://www.coolapk.com/feed/123",html,mode:.first)
        XCTAssertEqual(c.title,"完整标题")
        XCTAssertEqual(c.author,"作者")
        XCTAssertEqual(c.publishedText,"1个星期前")
        XCTAssertNil(c.published)
        XCTAssertEqual(c.assets.map(\.role),[.image,.avatar])
        XCTAssertEqual(c.assets.first?.source,"https://image.coolapk.com/test.m.jpg")
        XCTAssertEqual(c.coverage.total,142)
        XCTAssertTrue(c.comments.isEmpty)
        XCTAssertFalse(c.markdown.contains("设备型号"))
        XCTAssertFalse(c.markdown.contains("打开应用"))
    }

    func testHeyBoxHTMLImportAndArchive() async throws {
        let url = "https://www.xiaoheihe.cn/bbs/post_share?link_id=7b35719116f7"
        let html = """
        <head><link rel="canonical" href="\(url)"></head>
        <div id="post-static"><article>
          <h1>独立游戏</h1><div class="post-author"><a href="/user/user1"><span class="name">作者甲</span></a></div>
          <div class="post-time">2026-01-04 14:05</div>
          <div class="article-content"><h2>设计</h2><p>内容</p><img src="/cover.jpg"></div>
          <div class="comment-item" data-id="a"><p class="content">提问</p></div>
          <div class="comment-item" data-id="b" data-parent-id="a"><p class="content">答案</p></div>
        </article></div><script>document.write('不执行')</script>
        """
        let inbox = Inbox(root:base)
        let receipt = try inbox.start()
        let f = base.at("分享.html")
        try Data(html.utf8).write(to:f)
        try receipt.copy(f)
        try receipt.commit()
        var options = Options()
        options.mode = .visible
        options.pictures = false
        let library = Library(inbox:inbox)
        let c = try await library.prepare(receipt.input,options:options)
        XCTAssertEqual(c.original,url)
        XCTAssertEqual(c.sourceID,"7b35719116f7")
        XCTAssertEqual(c.platform,"小黑盒")
        XCTAssertEqual(c.provenance,"用户导入 HTML")
        XCTAssertEqual(c.author,"作者甲")
        XCTAssertEqual(c.title,"独立游戏")
        XCTAssertEqual(c.assets.map(\.role),[.image,.document])
        XCTAssertTrue(c.markdown.contains("## 设计"))
        XCTAssertFalse(c.markdown.contains("不执行"))
        let saved = try await library.save(c)
        let zip = try await library.export(saved,zipped:true)
        defer { try? fm.removeItem(at:zip.deletingLastPathComponent()) }
        let restored = try await Library(inbox:Inbox(root:base.at("new"))).restore(zip)
        XCTAssertEqual(restored.comments.last?.parent,"a")
        XCTAssertEqual(restored.assets.map(\.id),saved.assets.map(\.id))
    }

    private var note: String {
        """
        <script>window._ROUTER_DATA = {"loaderData":{"note_(id)/page":{"itemId":"123",
        "serverToken":"excluded","videoInfoRes":{"status_code":0,"item_list":[
        {"aweme_id":"999","desc":"推荐"},
        {"aweme_id":"123","desc":"图集说明","create_time":1774261681,
        "author":{"nickname":"作者","unique_id":"name","sec_uid":"fixture_123"},
        "video":{"cover":{"url_list":["https://cdn.example.org/cover.jpg"]},"play_addr":"excluded"},
        "music":{"title":"excluded"},"images":[{"url_list":["https://cdn.example.org/one.jpg","https://cdn.example.org/same.jpg"]},
        {"url_list":["https://cdn.example.org/two.jpg"]}],"statistics":{"comment_count":200}}]},
        "commentListData":{"status_code":{"StatusCode":0},"comments":[
        {"aweme_id":"123","cid":"c","text":"评论","user":{"nickname":"评论者"},"createTime":1774261700,"digg_count":4},
        {"aweme_id":"999","cid":"p","text":"推荐评论"},
        {"aweme_id":"123","cid":"c","text":"重复"},
        {"aweme_id":"123","cid":"d","reply_id":"c","text":"回答"}]}}}};</script>
        """
    }
    func testDouyinMobileShareAndCommentModes() async throws {
        let url = "https://www.iesdouyin.com/share/note/123/"
        let c = try await parse(url,note,mode:.first)
        XCTAssertEqual(c.author,"作者")
        XCTAssertEqual(c.sourceID,"123")
        XCTAssertEqual(c.handle,"name")
        XCTAssertEqual(c.published?.timeIntervalSince1970,1774261681)
        XCTAssertEqual(c.markdown,"图集说明")
        XCTAssertEqual(c.assets.map(\.role),[.image,.image,.cover])
        XCTAssertEqual(c.coverage.total,200)
        XCTAssertEqual(c.comments.map(\.id),["c","d"])
        XCTAssertEqual(c.comments.first?.likes,4)
        XCTAssertEqual(c.comments.last?.parent,"c")
        XCTAssertFalse(String(decoding:try JSONEncoder().encode(c),as:UTF8.self).contains("excluded"))
        for mode: CommentMode in [.none,.visible] {
            let other = try await parse(url,note,mode:mode)
            XCTAssertTrue(other.comments.isEmpty)
        }
        let wrong = try await parse(url.replacingOccurrences(of:"123",with:"321"),note)
        XCTAssertEqual(wrong.bodyResult,.failed)
        let code = try await parse(url,note.replacingOccurrences(of:";</script>",with:"; run()</script>"))
        XCTAssertEqual(code.bodyResult,.failed)
        let video = try await parse("https://www.iesdouyin.com/share/video/123/",note.replacingOccurrences(of:"note_(id)",with:"video_(id)"))
        XCTAssertEqual(video.assets.last?.role,.video)
        XCTAssertEqual(video.assets.last?.result,.remote)
        XCTAssertNil(video.assets.last?.path)
    }

    func testShortLinkIdentityAndFailures() async throws {
        let inbox = Inbox(root:base)
        let short = "https://v.douyin.com/test/"
        let full = "https://www.iesdouyin.com/share/note/123/"
        let final = URL(string:full+"?tracking=excluded")!
        let store = Library(inbox:inbox,web:PageResponse(url:final,html:note))
        try inbox.enqueue(short)
        var options = Options()
        options.pictures = false
        let c = try await store.prepare(inbox.list()[0],options:options)
        XCTAssertEqual(c.original,short)
        XCTAssertEqual(c.canonical,full)
        XCTAssertEqual(c.sourceID,"123")
        try await store.save(c)
        let desktop = URL(string:"https://www.douyin.com/note/123")!
        XCTAssertEqual(PageAdapter.pageRequest(desktop).absoluteString,full)
        let query = URL(string:"https://www.douyin.com/note/123?keep=1")!
        XCTAssertEqual(PageAdapter.pageRequest(query),query)
        try inbox.enqueue(desktop.absoluteString)
        let next = try await store.prepare(inbox.list()[0],options:options)
        XCTAssertEqual(next.item,c.item)
        let foreign = Library(inbox:inbox,web:PageResponse(url:URL(string:"https://example.org/")!,html:"<article>不相关内容</article>"))
        let failed = try await foreign.prepare(inbox.list()[0])
        XCTAssertEqual(failed.bodyResult,.failed)
        XCTAssertEqual(failed.sourceID,"123")
        XCTAssertTrue(failed.markdown.isEmpty)
    }

    func testAppOnlyRedirectAndSupplement() async throws {
        let link = URL(string:"https://xhslink.com/o/fixture")!
        let route = PublicWeb.Route(start:link,image:false)
        let detail = await route.accepts(URL(string:"https://www.xiaohongshu.com/discovery/item/abc?private=test")!)
        let gate = await route.accepts(URL(string:"https://www.xiaohongshu.com/404")!)
        let changed = await route.accepts(URL(string:"https://www.xiaohongshu.com/explore/def")!)
        let foreign = await route.accepts(URL(string:"https://example.org/explore/abc")!)
        let id = await route.id
        XCTAssertTrue(detail && gate)
        XCTAssertFalse(changed || foreign)
        XCTAssertEqual(id,"abc")
        let inbox = Inbox(root:base)
        let store = Library(inbox:inbox)
        let pending = try inbox.enqueue(link.absoluteString)
        var failed = Clip()
        failed.id = pending
        failed.original = link.absoluteString
        failed.platform = "小红书"
        failed.sourceID = id
        let page = base.at("导出.html")
        let html = "<link rel='canonical' href='https://www.xiaohongshu.com/explore/abc'><div id='detail-desc'>合法补充</div>"
        try Data(html.replacingOccurrences(of:"abc",with:"def").utf8).write(to:page)
        do {
            try await store.supplement(failed,page:page)
            XCTFail("不能把其他帖子合并进来")
        } catch is Problem {}
        try Data(html.utf8).write(to:page)
        let other = try await store.supplement(failed,page:page)
        try fm.removeItem(at:page)
        let list = try inbox.list()
        XCTAssertEqual(list.count,2)
        let input = try XCTUnwrap(list.first { $0.id == other })
        var defaults = Options()
        defaults.sourceOnly = true
        let clip = try await Library(inbox:inbox).prepare(input,options:defaults)
        XCTAssertEqual(clip.identity,failed.identity)
        XCTAssertEqual(clip.original,link.absoluteString)
        XCTAssertEqual(clip.provenance,"用户补充 HTML")
        XCTAssertEqual(clip.markdown,"合法补充")
        _ = try await store.save(clip)
        try await store.updatePersonal(clip.item) { $0.notes = "私人笔记" }
        try Data(html.replacingOccurrences(of:"合法补充",with:"二次补采").utf8).write(to:page)
        let next = try await store.supplement(clip,page:page)
        let replacement = try XCTUnwrap(inbox.list().first { $0.id == next })
        let revised = try await store.prepare(replacement,options:defaults)
        let latest = try await store.save(revised,duplicates:.touch)
        XCTAssertEqual(latest.id,next)
        XCTAssertEqual(latest.markdown,"二次补采")
        XCTAssertEqual(latest.personal.notes,"私人笔记")
        XCTAssertEqual(try BundleIO.check(store.saved(clip.id)).markdown,"合法补充")
    }

    func testShareTextCannotMasqueradeAsBody() async throws {
        let inbox = Inbox(root:base)
        let text = "【旅行 - 作者 | 小红书 - 你的生活指南】 http://xhslink.com/o/test 复制后打开"
        try inbox.enqueue(text)
        let gated = PageResponse(url:URL(string:"https://www.xiaohongshu.com/404/test")!,html:"<article>当前内容仅支持在小红书 APP 内查看</article>")
        let c = try await Library(inbox:inbox,web:gated).prepare(inbox.list()[0])
        XCTAssertNil(c.sourceID)
        XCTAssertEqual(c.sharedText,text)
        XCTAssertEqual(c.author,"作者")
        XCTAssertEqual(c.title,"旅行")
        XCTAssertEqual(c.provenance,"分享附文")
        XCTAssertEqual(c.bodyResult,.failed)
        XCTAssertTrue(c.markdown.isEmpty)
        for (url,html) in [
            ("https://www.coolapk.com/feed/12","<h1>图文分享</h1>请用酷安手机APP扫码查看详情"),
            ("https://www.xiaoheihe.cn/app/bbs/link/2","<title>小黑盒</title><meta name='description' content='游戏社区'><div id='app'></div>"),
            ("https://www.douyin.com/video/42","<title>安全验证</title><article>其他</article>"),
            ("https://www.xiaohongshu.com/explore/abc","<div data-note-id='def'><div class='note-content'>别的笔记</div></div>")
        ] {
            let failure = try await parse(url,html)
            XCTAssertEqual(failure.bodyResult,.failed)
            XCTAssertTrue(failure.markdown.isEmpty)
        }
    }
}
