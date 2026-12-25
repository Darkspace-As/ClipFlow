import Foundation
import XCTest
@testable import ClipCore

final class RedNoteTests: XCTestCase {
    func testSiblingThreadRequiresExplicitNoteIDAndDropsNestedRecommendations() async throws {
        let html = """
        <div class="note-container" data-note-id="\(id)">
            <p id="detail-desc">正文</p>
            <div class="comments-container" data-note-id="wrong">
                <div class="total">共 900 条评论</div>
                <div data-comment-id="x"><p class="comment-text">其他笔记的回复</p></div>
                <a rel="next" href="?commentPage=8">下一页</a>
            </div>
        </div>
        <div class="comments-container">
            <div data-comment-id="z"><p class="comment-text">其他栏</p></div>
        </div>
        <div class="comments-container" data-note-id="\(id)">
            <div class="total">共 34 条评论</div>
            <div class="comment-item" id="comment-p"><p class="content">当前笔记</p></div>
            <div class="comment-item" id="comment-r" data-target-comment-id="p"><p class="content">子楼</p></div>
        </div>
        <div class="comment-pagination" data-note-id="\(id)"><a rel="next" href="?commentPage=2">下一页</a></div>
        """
        let page = RenderedPage(url:url,html:html,selection:nil)
        let result = try PageAdapter.forURL(url).commentSlice(page,source:url.absoluteString,links:true)
        XCTAssertEqual(result.items.map(\.content),["当前笔记","子楼"])
        XCTAssertEqual(result.items.last?.parent,"p")
        XCTAssertEqual(result.total,34)
        XCTAssertEqual(result.next?.query,"commentPage=2")
        let parsed = try await parse(html,.visible)
        XCTAssertEqual(parsed.markdown,"正文")
        XCTAssertEqual(parsed.comments.map(\.id),["p","r"])
        XCTAssertEqual(parsed.coverage.total,34)
    }

    func testMobileRootCounterAndRepeatedChildrenDoNotClaimCompleteness() async throws {
        for (rootCount,childCount) in [(2,1),(1,2)] {
            let html = """
            <script>window.__SETUP_SERVER_STATE__={"LAUNCHER_SSR_STORE_PAGE_DATA":{
              "noteData":{"noteId":"\(id)","desc":"正文"},
              "commentData":{"hasMore":false,"commentCountL1":\(rootCount),"comments":[
                {"noteId":"\(id)","id":"1","content":"评论","status":0,"subCommentCount":\(childCount),"subComments":[
                  {"noteId":"\(id)","id":"2","content":"回复","status":0},
                  {"noteId":"\(id)","id":"2","content":"重复","status":0}]},
                {"noteId":"\(id)","id":"3","content":"不可用","status":4}
              ]}}};</script>
            """
            let result = try await parse(html)
            XCTAssertEqual(result.comments.map(\.content),["评论","回复"])
            XCTAssertNil(result.coverage.total)
            XCTAssertTrue(result.coverage.stop.contains("还有更多"))
            XCTAssertNil(result.coverage.cursor)
        }
    }

    func testPartialThreadDoesNotExposeOpaquePagination() async throws {
        let fixture = desktop
            .replacingOccurrences(of:"\"hasMore\":true",with:"\"hasMore\":false,\"cursor\":\"private\"")
            .replacingOccurrences(of:"\"subComments\":[",with:"\"user\":{\"nickName\":\"甲\"},\"subCommentCount\":26,\"likeCount\":-1,\"subComments\":[")
        let clip = try await parse(fixture)
        XCTAssertEqual(clip.comments.count,2)
        XCTAssertEqual(clip.comments.first?.author,"甲")
        XCTAssertEqual(clip.comments.first?.replies,26)
        XCTAssertNil(clip.comments.first?.likes)
        XCTAssertTrue(clip.coverage.stop.contains("还有更多"))
        XCTAssertNil(clip.coverage.cursor)
        XCTAssertFalse(clip.canContinueComments)
    }

    let id = "652edd72a295ae0001f6b7d2"
    var url: URL { URL(string: "https://www.xiaohongshu.com/explore/" + id)! }
    var desktop: String {
        """
        <script>window.__INITIAL_STATE__ = {"note":{"currentNoteId":"\(id)","noteDetailMap":{
          "else":{"note":{"desc":"推荐内容"}},
          "\(id)":{"note":{"noteId":"\(id)","title":"笔记","desc":"undefined 字面量","extra":undefined,
            "time":1700000000000,"user":{"nickname":"作者"},"interactInfo":{"commentCount":"42"},
            "imageList":[{"infoList":[{"imageScene":"H5_PRV","url":"https://example.org/t.jpg"},
              {"imageScene":"H5_DTL","url":"https://example.org/d.jpg"}]},{"urlDefault":"https://example.org/b.jpg"}]},
          "comments":{"hasMore":true,"list":[
            {"noteId":"\(id)","id":"1","content":"评论","status":0,"subComments":[
              {"noteId":"\(id)","id":"2","content":"回复","status":0}]},
            {"noteId":"\(id)","id":"3","content":"已删除","status":1},
            {"noteId":"else","id":"4","content":"其他笔记","status":0}]}}
        }}};</script>
        """
    }

    private func parse(_ html:String, _ mode:CommentMode = .first) async throws -> Clip {
        try await PageAdapter.forURL(url).parse(html:html,url:url,original:url.absoluteString,mode:mode,limit:50)
    }

    func testExactNoteOnlyAndScopedComments() async throws {
        let c = try await parse(desktop)
        XCTAssertEqual(c.markdown, "undefined 字面量")
        XCTAssertEqual(c.title, "笔记")
        XCTAssertEqual(c.author, "作者")
        XCTAssertEqual(c.published?.timeIntervalSince1970, 1700000000)
        XCTAssertEqual(c.assets.filter { $0.role == .image }.map(\.source), ["https://example.org/d.jpg","https://example.org/b.jpg"])
        XCTAssertEqual(c.comments.map(\.id), ["1","2"])
        XCTAssertEqual(c.comments.last?.parent,"1")
        XCTAssertEqual(c.coverage.total,42)
        XCTAssertNil(c.coverage.cursor)
        let visible = try await parse(desktop,.visible)
        XCTAssertTrue(visible.comments.isEmpty)
    }

    func testRejectMisroutedOrGatedStateAndExecutableSuffix() async throws {
        for value in [
            desktop.replacingOccurrences(of:"currentNoteId\":\"\(id)",with:"currentNoteId\":\"other"),
            desktop.replacingOccurrences(of:"noteId\":\"\(id)",with:"noteId\":\"other"),
            desktop.replacingOccurrences(of:";</script>",with:";alert(1)</script>"),
            desktop + "<p>登录后查看全文</p>"
        ] {
            let c = try await parse(value)
            XCTAssertEqual(c.bodyResult,.failed)
            XCTAssertTrue(c.markdown.isEmpty && c.comments.isEmpty && c.assets.isEmpty)
        }
    }
}
