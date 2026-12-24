import Foundation
import XCTest
@testable import ClipCore

final class RedNoteTests: XCTestCase {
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
