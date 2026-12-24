import Foundation
import XCTest
import Intake
@testable import ClipCore

/// Curated synthetic fixtures. No live comment retrieval is implied.
final class CoolapkTests: XCTestCase {
    private let page = URL(string:"https://www.coolapk.com/feed/42")!
    private let root = FileManager.default.temporaryDirectory.at(UUID().uuidString)
    private var adapter: PageAdapter { PageAdapter.forURL(page) }

    override func tearDownWithError() throws {
        if fm.fileExists(atPath:root.path) { try fm.removeItem(at:root) }
    }

    private func article(_ count: String) -> String {
        """
        <div id="feed-detail" data-feed-id="42"><div class="feed-message">保存正文</div>
            <div class="feed-status"><div class="feed-reply"><a>\(count)</a></div></div>
            <div class="feed-hot-reply"><div class="hot-reply-footer">
                <a class="app-open" href="javascript:;">打开酷安App，查看全部评论</a>
            </div></div>
        </div>
        """
    }

    func testAppPromptHasNoInventedRowsOrContinuation() async throws {
        let html = article("1,234")
        let clip = try await adapter.parse(html:html,url:page,original:page.absoluteString,mode:.first,limit:50)
        XCTAssertEqual(clip.coverage.total,1234)
        XCTAssertTrue(clip.coverage.stop.contains("酷安"))
        XCTAssertTrue(clip.comments.isEmpty)
        XCTAssertFalse(clip.canContinueComments)
        XCTAssertEqual(clip.markdown,"保存正文")
        let slice = try adapter.commentSlice(RenderedPage(url:page,html:article("1.2万"),selection:nil),
                                             source:page.absoluteString,links:true)
        XCTAssertNil(slice.total)
        XCTAssertNil(slice.next)
    }

    func testExplicitSiblingListAndCommentPermalinksBoundToSamePost() async throws {
        let html = article("73") + """
        <div class="feed-replies" data-feed-id="42">
          <article itemprop="comment" itemid="#reply-17">
            <span itemprop="author">甲</span><time datetime="2026-03-03">当天</time>
            <p itemprop="text">主层</p>
            <div class="sub-reply-item" data-reply-id="18"><p class="reply-message">一层</p></div>
          </article>
          <article itemprop="comment" itemid="?replyId=19" data-root-reply-id="17">
            <p itemprop="text"><a itemprop="parentItem" href="/feed/42#reply_18">引用</a>二层</p>
          </article>
          <article itemprop="comment" itemid="/feed/43#reply-20"><p itemprop="text">其他动态</p></article>
          <div class="reply-item" id="8"><p class="reply-text">没有可靠评论编号</p></div>
          <div data-feed-id="57"><div data-reply-id="21"><p class="reply-message">无关</p></div></div>
        </div>
        <div class="feed-replies" data-feed-id="43"><div class="reply-item" data-id="31">
          <p class="reply-message">另一份评论区</p></div></div>
        """
        let result = try await adapter.parse(html:html,url:page,original:page.absoluteString,mode:.visible,limit:50)
        XCTAssertEqual(result.comments.map(\.id),["17","18","19"])
        XCTAssertEqual(result.comments.map(\.content),["主层","一层","二层"])
        XCTAssertEqual(result.comments.first?.author,"甲")
        XCTAssertEqual(result.comments.first?.time,"2026-03-03")
        XCTAssertEqual(result.comments.map(\.parent),[nil,"17","18"])
        XCTAssertTrue(result.comments.last?.directTarget == true)
        XCTAssertEqual(result.coverage.total,73)
        XCTAssertEqual(result.markdown,"保存正文")
        let skipped = try await adapter.parse(html:html,url:page,original:page.absoluteString,mode:.none,limit:50)
        XCTAssertTrue(skipped.comments.isEmpty)
        XCTAssertEqual(skipped.markdown,"保存正文")
    }

    func testOnlyUnambiguousEnabledNavigationCanContinue() throws {
        let body = """
        <div data-feed-id="42" class="reply-list">
          <p class="reply-content"><a rel="next" href="?page=8">下一页</a></p>
          <div class="disabled"><a href="?page=9">更多评论</a></div>
          <a href="?page=3" aria-disabled="true">下一页</a>
          <a href="?page=6" class="disabled">下一页</a>
          <a href="?page=4" onclick="return false">下一页</a>
          <a href="?replyPage=2" aria-label="下一页回复"><span>→</span></a>
        """
        func read(_ suffix: String) throws -> URL? {
            let input = RenderedPage(url:page,html:body + suffix + "</div>",selection:nil)
            return try adapter.commentSlice(input,source:page.absoluteString,links:true).next
        }
        XCTAssertEqual(try read("")?.absoluteString,page.absoluteString + "?replyPage=2")
        XCTAssertNil(try read("<a href='?page=5'>更多评论</a>"))
    }

    func testRepeatedVisibleReplyCanFillCountersAndMissingAuthor() throws {
        var clip = Clip()
        clip.original = page.absoluteString
        clip.canonical = page.absoluteString
        clip.sourceID = "42"
        clip.platform = "酷安"
        var batch = VisibleReplies(clip)
        var options = Options()
        options.mode = .visible
        func snapshot(_ attributes: String, _ author: String) -> RenderedPage {
            RenderedPage(url:page,html:"""
              <div class="reply-list" data-feed-id="42" data-comment-count="12">
              <div class="reply-item" data-id="25" \(attributes)>\(author)
              <p class="reply-text">评论</p></div></div>
              """,selection:nil)
        }
        try batch.append(snapshot("",""),for:clip,options:options)
        let updated = snapshot("data-likes='3'","<span class='reply-author'>乙</span>")
        try batch.append(updated,for:clip,options:options)
        XCTAssertEqual(batch.count,1)
        XCTAssertEqual(batch.items.first?.author,"乙")
        XCTAssertEqual(batch.items.first?.likes,3)
        XCTAssertEqual(batch.displayed,12)
        XCTAssertThrowsError(try batch.append(updated,for:clip,options:options))
    }
}
