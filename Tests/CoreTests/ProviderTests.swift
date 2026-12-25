import Foundation
import XCTest
@testable import ClipCore

final class ProviderTests: XCTestCase {
    private let testID = String(repeating:"a",count:64)

    private func capture(_ path:String,_ body:String) async throws -> Clip {
        let url = try XCTUnwrap(URL(string:"https://" + path))
        return try await PageAdapter.forURL(url).parse(html:body,url:url,original:url.absoluteString,mode:.none,limit:0)
    }

    func testAttractionBindsLocationAndPublicDisplayImages() async throws {
        let path = "www.tripadvisor.cn/Attraction_Review-g123-d456-Reviews-Sample.html"
        let first = "https://dimg04.c-ctrip.com/images/first.jpg"
        let second = "https://dimg04.c-ctrip.com/images/second.jpg"
        let html = """
        <link rel="canonical" href="https://\(path)">
        <meta name="description" content="猫途鹰为你提供附近景点推荐">
        <div data-automation="mainH1"><h1>公园</h1></div>
        <section data-automation="WebPresentation_PoiOverviewWeb">城市公园</section>
        <div>另一位游客说</div>
        <img alt="公园" src="\(second)"><img alt="公园" src="\(first)">
        <img alt="公园" src="https://other.test/photo.jpg">
        <script id="__NEXT_DATA__" type="application/json">
        {"props":{"pageProps":{"initialState":{"staticData":{
        "sightBasicInfo":{"name":"公园","ctripSightId":456,"geoId":"123","address":"城市公园路1号","description":"额外文字"},
        "tags":[{"displayName":"城市公园"},{"displayName":"无关地点"}],
        "images":[{"large":{"url":"\(first)"}},{"large":{"url":"\(second)"}},
        {"large":{"url":"\(first)"}},{"large":{"url":"https://other.test/photo.jpg"}}]}}}}}
        </script>
        """
        let result = try await capture(path,html)
        XCTAssertEqual(result.title,"公园")
        XCTAssertTrue(result.markdown.hasPrefix("地址 · 城市公园路1号\n\n分类 · 城市公园"))
        XCTAssertEqual(result.pictures.compactMap(\.source),[first,second])
        XCTAssertFalse(result.markdown.contains("游客") || result.markdown.contains("额外") || result.markdown.contains("无关"))
        XCTAssertEqual(result.bodyResult,.partial)
        for wrong in [("d456","d987"), ("\":456","\":457"), ("\"123\"","\"999\""), ("<h1>公园","<h1>其他")] {
            let failed = try await capture(path,html.replacingOccurrences(of:wrong.0,with:wrong.1))
            XCTAssertTrue(failed.markdown.isEmpty && failed.assets.isEmpty && failed.bodyResult == .failed)
        }
    }

    func testEventIsSeparateFromForumAndPrivateControls() async throws {
        let event = "nga.178.com/misc/event/202606example/index.html"
        let html = """
        <title>NGA</title><script>var __API = '202606example',__GAME_NAME = '测试'</script>
        <div class="main"><div class="cntBox"><ul class="know">
        <li>1.遵守NGA玩家社区规则</li><li>2.活动持续时间：<span>6 月</span></li>
        </ul><p>抽奖结果</p></div></div>
        """
        let item = try await capture(event,html)
        XCTAssertEqual(item.title,"测试 · NGA 活动规则")
        XCTAssertEqual(item.sourceID,"event/202606example")
        XCTAssertTrue(item.markdown.contains("6 月") && !item.markdown.contains("抽奖"))
        XCTAssertNil(item.publishedText)
        let wrong = try await capture(event,html.replacingOccurrences(of:"202606example",with:"202606other"))
        XCTAssertEqual(wrong.bodyResult,.failed)
        let dialog = try await capture(event,html.replacingOccurrences(of:"6 月",with:"兑换码"))
        XCTAssertTrue(dialog.markdown.isEmpty)
        let post = try await capture("nga.178.com/read.php?tid=234",html)
        XCTAssertEqual(post.sourceID,"234")
        XCTAssertFalse(post.markdown.contains("活动持续时间"))
    }

    func testLegacyArticleIdentitiesAndPlaceholder() async throws {
        func id(_ raw:String) throws -> String? {
            let url = try XCTUnwrap(URL(string:"https://" + raw))
            return PageAdapter.forURL(url).contentID(url)
        }
        XCTAssertNotEqual(try id("news.qq.com/a/20251201/001234.htm"),try id("news.qq.com/a/20251201/001235.htm"))
        XCTAssertEqual(try id("www.guancha.cn/test/2024_11_21_555555_1.shtml"),"555555")
        XCTAssertEqual(try id("y.qq.com/n/yqq/album/0123456789abcd.html"),"albumDetail/0123456789abcd")
        let slogan = "Trakt Web: Track Your Shows & Movies"
        let item = try await capture("app.trakt.tv/shows/example",
            "<title>\(slogan)</title><meta name='description' content='\(slogan)'>")
        XCTAssertEqual(item.bodyResult,.failed)
        XCTAssertTrue(item.markdown.isEmpty)
        let loaded = try await capture("app.trakt.tv/shows/example",
            "<title>\(slogan)</title><h1>Work title</h1><div id='overview' itemprop='description'>A real synopsis</div>")
        XCTAssertEqual(loaded.title,"Work title")
        XCTAssertEqual(loaded.markdown,"A real synopsis")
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
