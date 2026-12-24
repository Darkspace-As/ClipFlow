import Foundation
import Intake
import XCTest
@testable import ClipCore

private struct Offline:WebClient {
    func get(_ url:URL,image:Bool) async throws -> Fetch { throw URLError(.notConnectedToInternet) }
}

final class SourceTests:XCTestCase {
    let base = fm.temporaryDirectory.at(UUID().uuidString)
    override func tearDownWithError() throws {
        if fm.fileExists(atPath:base.path) { try fm.removeItem(at:base) }
    }
    func testLinkShapes() throws {
        let shapes = [
            ("www.xiaohongshu.com/discovery/item/601a87f50000000001000a07","小红书","601a87f50000000001000a07"),
            ("www.coolapk.com/feed/75305814?s=fixture","酷安","75305814"),
            ("api.xiaoheihe.cn/maxnews/app/share/detail/2587132","小黑盒","2587132"),
            ("api.xiaoheihe.cn/v3/bbs/app/api/web/share?link_id=123","小黑盒","123"),
            ("www.douyin.com/video/7718001160468619766","抖音","7718001160468619766"),
            ("youtube.com/watch?v=jNQXAC9IVRw","YouTube","jNQXAC9IVRw"),
            ("youtu.be/jNQXAC9IVRw","YouTube","jNQXAC9IVRw"),
            ("twitter.com/jack/status/20","X","20"),
            ("instagram.com/reel/abc_123/","Instagram","abc_123"),
            ("facebook.com/fixture/posts/123","Facebook","123")
        ]
        for (address,name,id) in shapes {
            let link = try XCTUnwrap(URL(string:"https://"+address))
            let adapter = PageAdapter.forURL(link)
            XCTAssertEqual(adapter.name,name)
            XCTAssertEqual(adapter.contentID(link),id)
        }
        XCTAssertEqual(PageAdapter.forURL(URL(string:"https://notx.com/x/status/2")).name,"网页")
        XCTAssertEqual(Inbox.links("摘录 https://xhslink.com/a/test ， https://v.douyin.com/ABC/ 再读 https://xhslink.com/a/test").count,2)
    }

    func testStructuredMetadataAndRanges() async throws {
        let html = """
        <script type="application/ld+json">
        {"@type":"SocialMediaPosting","headline":"标题","articleBody":"内容","image":["/p.jpg","/q.jpg"],
        "author":{"name":"甲","url":"/profile","identifier":"person"},"datePublished":"2024-01-02T14:00:00Z",
        "commentCount":89,"comment":[{"identifier":"a","text":"内容1","comment":[{"@id":"b","text":"内容2"}]}]}
        </script>
        """
        let url = URL(string:"https://www.coolapk.com/feed/12")!
        let c = try await PageAdapter.forURL(url).parse(html:html,url:url,original:url.absoluteString,mode:.first,limit:20)
        XCTAssertEqual(c.comments.last?.parent,"a")
        XCTAssertEqual(c.coverage.total,89)
        XCTAssertEqual(c.author,"甲")
        XCTAssertEqual(c.profile,"https://www.coolapk.com/profile")
        XCTAssertEqual(c.markdown,"内容")
        XCTAssertNotNil(c.published)
        XCTAssertEqual(c.pictures.compactMap(\.source),["https://www.coolapk.com/p.jpg","https://www.coolapk.com/q.jpg"])
    }

    func testInterruptionKeepsOriginalAndAnnotations() async throws {
        let inbox = Inbox(root:base)
        let store = Library(inbox:inbox,web:Offline())
        let receipt = try inbox.start()
        receipt.input.link = "https://www.coolapk.com/feed/12?s=test"
        receipt.input.html = "<article>原件<img src='/expired.jpg'></article>"
        try receipt.commit()
        var first = try await store.prepare(receipt.input)
        XCTAssertEqual(first.assets.first?.result,.failed)
        first.personal.notes = "笔记"
        try await store.save(first)
        try inbox.enqueue(receipt.input.link!)
        let second = try await store.prepare(inbox.list()[0])
        XCTAssertEqual(second.bodyResult,.failed)
        XCTAssertEqual(first.item,second.item)
        XCTAssertEqual(second.personal.notes,"笔记")
        try await store.save(second)
        let all = try await store.entries()
        XCTAssertEqual(all.count,2)
        XCTAssertEqual(Clip.preferred(all)?.id,first.id)
        XCTAssertTrue(all.contains { $0.markdown.contains("原件") && $0.bodyResult == .saved })
        var a = Clip(), b = Clip()
        a.title = "同名"; b.title = a.title
        a.platform = "酷安"; b.platform = "小黑盒"
        a.sourceID = "12"; b.sourceID = "12"
        XCTAssertNotEqual(a.identity,b.identity)
    }

    func testOverlappingPreviewsAndVersionDeletion() async throws {
        let inbox = Inbox(root:base)
        let store = Library(inbox:inbox,web:Offline())
        let link = "https://example.org/post?required=1"
        func preview() async throws -> Clip {
            let r = try inbox.start()
            r.input.link = link
            r.input.html = "<article>内容</article>"
            try r.commit()
            return try await store.prepare(r.input)
        }
        var first = try await preview()
        var next = try await preview()
        try await store.save(first)
        first.personal.notes = "预览之后补写"
        first.personal.highlights = "重点"
        first.personal.tags = "标签 A"
        try await store.annotate(first)
        next.personal.collection = "阅读"
        let result = try await store.save(next)
        XCTAssertEqual(result.item,first.item)
        XCTAssertEqual(result.personal.notes,first.personal.notes)
        XCTAssertEqual(result.personal.highlights,"重点")
        XCTAssertEqual(result.personal.tags,"标签 A")
        XCTAssertEqual(result.personal.collection,"阅读")
        try await store.deleteSnapshot(first.id)
        let remaining = try await store.entries()
        XCTAssertEqual(remaining.map(\.id),[next.id])
        XCTAssertEqual(remaining.first?.personal.notes,"预览之后补写")
        try await store.deleteSnapshot(next.id)
        let empty = try await store.entries()
        XCTAssertTrue(empty.isEmpty)
        XCTAssertTrue(try fm.contentsOfDirectory(atPath:base.at("Personal").path).isEmpty)
    }

    func testSocialMainDoesNotCaptureRecommendations() async throws {
        let url = URL(string:"https://www.instagram.com/p/fixture/")!
        let html = """
        <meta property='og:title' content='Camera Club on Instagram: "Today we explored the beach."'>
        <meta property='og:description' content='56 likes, 1,115 comments - camera.club on October 6'>
        <main><div>Today we explored the beach.<time datetime='2026-10-06T12:00:00Z'></time></div>
          <div>Recommended post<time datetime='2026-11-10T10:00:00Z'></time><img src='/unrelated.jpg'></div></main>
        """
        let c = try await PageAdapter.forURL(url).parse(html:html,url:url,original:url.absoluteString,mode:.visible,limit:10)
        XCTAssertEqual(c.author,"Camera Club")
        XCTAssertEqual(c.handle,"camera.club")
        XCTAssertEqual(c.coverage.total,1115)
        XCTAssertEqual(c.coverage.fetched,0)
        XCTAssertEqual(c.markdown,"Today we explored the beach.")
        XCTAssertEqual(c.bodyResult,.partial)
        XCTAssertEqual(c.publishedText,"2026-10-06T12:00:00Z")
        XCTAssertTrue(c.assets.isEmpty)
    }
    func testVideoDescriptionIsNotAMovieOrPublishDate() async throws {
        let url = URL(string:"https://www.youtube.com/watch?v=jNQXAC9IVRw")!
        let html = """
        <meta property='og:title' content='Title'>
        <meta property='og:description' content='Description'>
        <meta property='og:image' content='https://example.org/thumb.jpg'>
        <meta property='og:video:url' content='https://example.org/watch'>
        <script type="application/ld+json">{"@type":"VideoObject","uploadDate":"2024-05-06"}</script>
        <main>Other videos<time datetime='2025-03-01'></time></main>
        """
        let c = try await PageAdapter.forURL(url).parse(html:html,url:url,original:url.absoluteString,mode:.none,limit:1)
        XCTAssertEqual(c.markdown,"Description")
        XCTAssertEqual(c.uploadedText,"2024-05-06")
        XCTAssertNil(c.publishedText)
        XCTAssertEqual(c.assets.map(\.role),[.thumbnail,.video])
        XCTAssertTrue(c.assets.allSatisfy { $0.path == nil && $0.result == .remote })
    }

    func testUnavailablePages() async throws {
        for text in ["<title>小红书 - 你访问的页面不见了</title><main>侧栏</main>","该功能正在维护中","<body></body><script>var x=1</script>"] {
            let clip = try await PageAdapter.web.parse(html:text,url:nil,original:nil,mode:.visible,limit:1)
            XCTAssertEqual(clip.bodyResult,.failed)
            XCTAssertTrue(clip.markdown.isEmpty)
        }
    }
}
