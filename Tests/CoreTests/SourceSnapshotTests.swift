import Foundation
import XCTest
@testable import ClipCore

final class SourceSnapshotTests: XCTestCase {
    func page(_ address: String, _ html: String) async throws -> Clip {
        let url = try XCTUnwrap(URL(string:"https://" + address))
        return try await PageAdapter.forURL(url).parse(html:html,url:url,original:url.absoluteString,mode:.none,limit:0)
    }

    func testStandaloneFileSourceBinding() throws {
        let weibo = """
        <title>单条 - @作者的微博 - 微博</title>
        <article><header><a class=head-info_time_x href='https://weibo.com/123/x123'>Date</a></header>
        <div class=wbpro-feed-ogText>Post</div></article>
        """
        XCTAssertEqual(try PageAdapter.importedPostURL(weibo)?.absoluteString,"https://weibo.com/123/x123")
        XCTAssertNil(try PageAdapter.importedPostURL(weibo + "<article>Next</article>"))
        XCTAssertNil(try PageAdapter.importedPostURL(weibo.replacingOccurrences(of:"weibo.com",with:"weibo.com.example.org")))
        let forum = "<link rel=canonical href='//tieba.baidu.com/p/123'>"
        XCTAssertEqual(try PageAdapter.importedPostURL(forum)?.absoluteString,"https://tieba.baidu.com/p/123")
        let question = "<link rel=canonical href='https://www.quora.com/Which-question'>"
        XCTAssertThrowsError(try PageAdapter.importedPostURL(question + "<meta property='og:url' content='https://www.quora.com/Other-question'>"))
        XCTAssertNil(try PageAdapter.importedPostURL(question.replacingOccurrences(of:"Which-question",with:"profile/a")))
    }

    func testTopicAndSmileyAreNotProse() async throws {
        let post = try await page("tieba.baidu.com/p/123","""
            <h1>Example question</h1><div class="d_post_content"><img class="BDE_Smiley"
            src="https://example.org/face.png"><a href="/hottopic/1">#话题#</a></div>
            <div class="d_post_content">Somebody else's reply</div>
            """)
        XCTAssertEqual(post.bodyResult,.partial)
        XCTAssertFalse(post.markdown.contains("reply"))
        XCTAssertTrue(post.markdown.contains("话题"))
    }

    func testVisibleOriginalOnDesktopAndSnapshot() async throws {
        func card(_ id:String) -> String {
            """
            <article><header><a class="head_name_test">Author \(id)</a>
            <a class="head-info_time_test" href="/123/\(id)">25-7-3 19:28</a></header>
            <div class=wbpro-feed-content><div class=wbpro-feed-ogText>Post \(id)</div>
            <div class=picture><img class=woo-picture-img src="/orj360/\(id).jpg"></div></div>
            <footer>Suggested</footer></article>
            """
        }
        let result = try await page("weibo.com/123/TestA",card("TestB") + card("TestA"))
        XCTAssertEqual(result.author,"Author TestA")
        XCTAssertEqual(result.publishedText,"25-7-3 19:28")
        XCTAssertEqual(result.markdown,"Post TestA")
        XCTAssertEqual(result.assets.map(\.role),[.thumbnail])
        let wrong = try await page("weibo.com/123/TestA",card("Other"))
        XCTAssertEqual(wrong.bodyResult,.failed)

        let reddit = """
        <div class=Post id=t3_xyz><div data-test-id=post-content>20 votes
        <div data-click-id=text><div class=RichTextJSON-root><p>Actual text</p></div></div>share</div></div>
        """
        let a = try await page("www.reddit.com/r/swift/comments/xyz",reddit)
        XCTAssertEqual(a.markdown,"Actual text")
        let b = try await page("www.reddit.com/r/swift/comments/zzz",reddit)
        XCTAssertEqual(b.bodyResult,.failed)
    }

    func testWorksNotReviews() async throws {
        let reviews = """
        <div itemprop="author">A reviewer</div><meta itemprop="datePublished" content="2017-12-31">
        <script type="application/ld+json">{"@type":"Review","author":"Reviewer","reviewBody":"Opinion"}</script>
        """
        for (site,work) in [
            ("www.imdb.com/title/tt1234/", "<div class=plot_summary><p class=summary_text>Selected</p></div>"),
            ("www.ebay.com/itm/333", "<meta property='og:description' content=Selected>"),
            ("www.yelp.com/biz/demo","<div class=biz-page-header>Buttons</div><div class=map-box-address><address>Selected</address></div>"),
            ("trakt.tv/movies/demo-2020","<div id=summary-wrapper>Rate<div id=overview itemprop=description>Selected</div></div>")
        ] {
            let result = try await page(site,work + reviews)
            XCTAssertEqual(result.markdown,"Selected",site)
            XCTAssertNil(result.author,site)
            XCTAssertNil(result.publishedText,site)
        }
    }

    func testAnswersAndGalleriesUseBoundContent() async throws {
        let answer = """
        <div class=AnswerPagedList><div class=Answer>
        <div class=AnswerHeader><a class=user href=/profile/Ada>Ada</a>
        <a class=answer_permalink href=/One/answer/Ada>Written</a></div>
        <div class=ExpandedAnswer><span class=rendered_qtext>One answer</span></div>
        </div></div>
        """
        let a = try await page("www.quora.com/One",answer)
        XCTAssertEqual(a.author,"Ada")
        XCTAssertEqual(a.bodyResult,.partial)
        let b = try await page("www.quora.com/Two",answer)
        XCTAssertFalse(b.markdown.contains("One answer"))
        let shot = """
        <div class=shot-content><div class=shot-media-container data-shot-id=42></div>
        <div class=shot-page-container><p>Design notes</p></div>Recommended commissions</div>
        """
        let art = try await page("dribbble.com/shots/42-project",shot)
        XCTAssertEqual(art.markdown,"Design notes")
        let other = try await page("dribbble.com/shots/43-project",shot)
        XCTAssertEqual(other.bodyResult,.failed)
    }
}
