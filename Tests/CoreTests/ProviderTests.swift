import Foundation
import XCTest
@testable import ClipCore

final class ProviderTests: XCTestCase {
    private let testID = String(repeating:"a",count:64)

    private func capture(_ path:String,_ body:String) async throws -> Clip {
        let url = try XCTUnwrap(URL(string:"https://" + path))
        return try await PageAdapter.forURL(url).parse(html:body,url:url,original:url.absoluteString,mode:.none,limit:0)
    }

    func testMobileMissingArticleDoesNotCaptureNextRecommendation() async throws {
        let body = """
        <title>腾讯新闻</title><meta property="og:description" content="A different story">
        <div class="not-found_notFoundText__Xp3rO">页面不存在</div><article>Every ten minutes</article>
        """
        let clip = try await capture("view.inews.qq.com/a/20250914A06FGC00",body)
        XCTAssertTrue(clip.markdown.isEmpty && clip.bodyResult == .failed)
        XCTAssertTrue(clip.warnings.contains { $0.contains("页面不存在") })
    }

    func testSameDocumentGraphBindsWorkBeforeRecommendations() async throws {
        for (path,kind) in [
            ("www.xiaoheihe.cn/app/bbs/link/123456","DiscussionForumPosting"),
            ("dribbble.com/shots/5566","VisualArtwork"), ("codepen.io/kai/pen/aBC","SoftwareSourceCode"),
            ("www.yelp.com/biz/market","Restaurant"), ("www.ebay.com/itm/123456789123","Product"),
            ("trakt.tv/movies/seaside-2021","Movie")
        ] {
            let markup = """
            <script type="application/ld+json">{"@graph":[
              {"@type":"\(kind)","description":"Unrelated recommendation"},
              {"@type":"ItemPage","url":"https://\(path)","mainEntity":{"@id":"#selected"}},
              {"@type":"\(kind)","@id":"#selected","name":"Seaside","description":"A broad sea view by the coast."}
            ]}</script>
            """
            let result = try await capture(path,markup)
            XCTAssertTrue(result.markdown.contains("broad sea view"),path)
            XCTAssertFalse(result.markdown.contains("Unrelated"),path)
            let duplicate = markup.replacingOccurrences(of:"\"description\":\"Unrelated",with:"\"@id\":\"#selected\",\"description\":\"Unrelated")
            let mismatch = try await capture(path,duplicate)
            XCTAssertTrue(mismatch.markdown.isEmpty,path)
        }
    }

    func testOnlyExplicitLinkedAcceptedAnswerOnTheSamePage() async throws {
        let question = "zhidao.baidu.com/question/789.html"
        let html = """
        <script type="application/ld+json">{"@graph":[
        {"@type":"QAPage","@id":"https://\(question)#page","mainEntity":{"@id":"#question"}},
        {"@type":"Answer","text":"Not selected"},
        {"@type":"Question","@id":"#question","acceptedAnswer":{"@id":"#answer"}},
        {"@type":"Answer","@id":"#answer","text":"Correct answer.","author":{"@id":"#writer"}},
        {"@type":"Person","@id":"#writer","name":"Lin"}
        ]}</script>
        """
        let item = try await capture(question,html)
        XCTAssertEqual(item.markdown,"采纳回答 · Lin\n\nCorrect answer.")
        for other in [html.replacingOccurrences(of:"789.html",with:"790.html"),
                      html.replacingOccurrences(of:"#answer",with:"https://other.test/#answer"),
                      html.replacingOccurrences(of:"\"text\":\"Correct",with:"\"isAccessibleForFree\":false,\"text\":\"Correct")] {
            let invalid = try await capture(question,other)
            XCTAssertTrue(invalid.markdown.isEmpty)
        }
    }

    func testOnlyExplicitTraktDetailsCanFormARequest() throws {
        let source = try XCTUnwrap(URL(string:"https://trakt.tv/movies/a-film-2021"))
        let lookup = try XCTUnwrap(TraktLookup(source:source,clientID:testID))
        let request = lookup.request
        XCTAssertEqual(request.url?.absoluteString,"https://api.trakt.tv/movies/a-film-2021?extended=full")
        XCTAssertEqual(request.httpMethod,"GET")
        XCTAssertEqual(request.value(forHTTPHeaderField:"trakt-api-key"),testID)
        XCTAssertEqual(request.value(forHTTPHeaderField:"trakt-api-version"),"2")
        XCTAssertNil(request.value(forHTTPHeaderField:"Authorization"))
        XCTAssertNil(TraktLookup(source:source,clientID:"$(CLIPFLOW_TRAKT_CLIENT_ID)"))
        XCTAssertNil(TraktLookup(source:source,clientID:testID + "\r\n"))
        for hostPath in ["trakt.tv.evil.test/movies/a","forums.trakt.tv/movies/a",
                         "user@trakt.tv/movies/a","trakt.tv/movies/a?private=1","trakt.tv/movies/a#info",
                         "trakt.tv/movies/a%2Fb","trakt.tv/shows/a/seasons/1","trakt.tv/users/me",
                         "trakt.tv:443/movies/a","trakt.tv/movies/..","trakt.tv/movies/a/comments"] {
            let url = try XCTUnwrap(URL(string:"https://" + hostPath))
            XCTAssertNil(TraktLookup(source:url,clientID:testID),hostPath)
        }
    }

    func testTraktOverviewMustBelongToSelectedWork() throws {
        func query(_ work:String) throws -> TraktLookup {
            let source = try XCTUnwrap(URL(string:"https://app.trakt.tv/shows/" + work + "/"))
            return try XCTUnwrap(TraktLookup(source:source,clientID:testID))
        }
        let data = Data(#"{"title":"Series","year":2021,"overview":"A brief summary.","ids":{"trakt":24,"slug":"series-2021"}}"#.utf8)
        let lookup = try query("series-2021")
        XCTAssertEqual(try lookup.summary(data).overview,"A brief summary.")
        XCTAssertEqual(try query("24").summary(data).year,2021)
        XCTAssertThrowsError(try query("25").summary(data))
        XCTAssertThrowsError(try query("different").summary(data))
        XCTAssertThrowsError(try lookup.summary(Data(#"{"title":"No text","overview":"  ","ids":{"trakt":24,"slug":"series-2021"}}"#.utf8)))
        XCTAssertThrowsError(try lookup.summary(Data(#"{"error":"unauthorized"}"#.utf8)))
    }
}
