import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
import XCTest
@testable import ClipCore

final class RotationTests: XCTestCase {
    private func parse(_ address:String,_ html:String) async throws -> Clip {
        let source = try XCTUnwrap(URL(string:"https://" + address))
        return try await PageAdapter.forURL(source).parse(html:html,url:source,original:source.absoluteString,mode:.none,limit:0)
    }

    func testLofterEditorialSelectionDoesNotAdoptFirstArtistOrRecommendations() async throws {
        let html = """
        <title>Editorial title | LOFTER（乐乎）</title><meta name=author content=netease>
        <div class=g-mn><div class="g-boxv2 g-template2">
        <div class=m-hd><p class=intro>Editorial introduction</p></div>
        <div class=m-bd><div class=m-item><h2>Profile</h2>
        <div class=blog><div class=author><img src="/avatar.jpg"><span class=name>Guest</span></div>
        <img src="/painting.jpg"><a class=linkto href="https://maker.lofter.com/post/a_1"></a>
        <a class=linkto href="https://ad.example.org/post/a_1">Promotion</a></div>
        </div></div><div class=m-ft>Bottom share controls</div></div></div>
        <div class=g-boxv2>Another collection</div>
        """
        let entry = try await parse("www.lofter.com/selection?id=100&type=2",html)
        XCTAssertEqual(entry.sourceID,"selection/100")
        XCTAssertEqual(entry.title,"Editorial title")
        XCTAssertNil(entry.author)
        XCTAssertEqual(entry.bodyResult,.partial)
        XCTAssertTrue(entry.markdown.contains("Editorial introduction"))
        XCTAssertTrue(entry.markdown.contains("https://maker.lofter.com/post/a_1"))
        XCTAssertEqual(entry.pictures.compactMap(\.source),["https://www.lofter.com/painting.jpg"])
        for excluded in ["Promotion","Bottom share controls","Another collection"] {
            XCTAssertFalse(entry.markdown.contains(excluded))
        }
        let ambiguous = try await parse("www.lofter.com/selection?id=100&id=101",html)
        XCTAssertNil(ambiguous.sourceID)
        XCTAssertFalse(ambiguous.markdown.contains("Editorial introduction"))
        let shell = try await parse("www.lofter.com/selection?id=102","<title>Collection</title><meta name=description content=LOFTER品质生活内容专题>")
        XCTAssertTrue(shell.markdown.isEmpty)
    }

    func testPublicFailuresAreActionableWithoutLeakingResponseData() throws {
        let url = try XCTUnwrap(URL(string:"https://example.org/post?token=private"))
        for (status,hint) in [(302,"跳转"),(403,"阅读权限"),(404,"检查链接"),(429,"稍后"),(503,"服务")] {
            let response = try XCTUnwrap(HTTPURLResponse(url:url,statusCode:status,httpVersion:nil,
                                                        headerFields:["Location":"https://example.org/private"]))
            XCTAssertThrowsError(try PublicWeb.requireSuccess(response)) { error in
                XCTAssertTrue(error.localizedDescription.contains(hint))
                XCTAssertFalse(error.localizedDescription.contains("private"))
            }
        }
    }

    func testWeiboArticleRequiresPublicScopeAndStableIdentity() async throws {
        let address = "weibo.com/ttarticle/p/show?id=230940001"
        let flags = ["isPay","isSinglePayNew","isMask","isVClub","isLogin"]
            .map { "$CONFIG['\($0)'] = '0';" }.joined(separator:"\n")
        let visible = """
        <div class="WB_artical"><div class=main_editor>
        <div class=title node-type=articleTitle>Sky survey</div>
        <div class=authorinfo><span class=author1><a href="/u/123">Observatory</a></span>
        <span class=time bjtimestamp=1748692800>2025-05-31</span></div>
        <div node-type=contentBody><p>The telescope</p><div style="display:none">Ad</div></div>
        </div><article>Suggested work</article></div>
        """
        let raw = "<head><script>\(flags)</script></head>" +
            visible.replacingOccurrences(of:"node-type=contentBody",with:"node-type=contentBody style='visibility: hidden'") +
            "<a action-type=maskFollow action-data='refer_flag=2309400003_230940001'>Follow</a>"
        for input in [visible,raw] {
            let result = try await parse(address,input)
            XCTAssertEqual(result.markdown,"The telescope")
            XCTAssertEqual(result.sourceID,"article/230940001")
            XCTAssertEqual(result.author,"Observatory")
            XCTAssertEqual(result.publishedText,"2025-05-31")
            XCTAssertEqual(result.sourceKind,"文章")
            XCTAssertEqual(result.bodyResult,.partial)
        }
        for input in [raw.replacingOccurrences(of:"isMask'] = '0",with:"isMask'] = '1"),
                      raw.replacingOccurrences(of:"isPay'] = '0",with:"isPay'] = '1"),
                      raw.replacingOccurrences(of:"230940001",with:"230940002"),
                      raw.replacingOccurrences(of:flags,with:""),visible + visible] {
            let locked = try await parse(address,input)
            XCTAssertTrue(locked.markdown.isEmpty && locked.assets.isEmpty)
            XCTAssertEqual(locked.bodyResult,.failed)
        }
        let ambiguous = try await parse(address + "&id=6",raw)
        XCTAssertNil(ambiguous.sourceID)
        XCTAssertTrue(ambiguous.markdown.isEmpty)
    }

    func testTiebaFloorScope() async throws {
        func floor(_ n:Int) -> String {
            """
            <div class=l_post><div class=d_post_content>Floor \(n)</div>
            <span class=tail-info>\(n)楼</span><span class=tail-info>2024-02-05 08:1\(n)</span></div>
            """
        }
        let first = try await parse("tieba.baidu.com/p/821","<title>Topic</title>" + floor(1) + floor(2))
        XCTAssertEqual(first.markdown,"Floor 1")
        XCTAssertEqual(first.publishedText,"2024-02-05 08:11")
        let reply = try await parse("tieba.baidu.com/p/821","<title>Topic</title>" + floor(2))
        XCTAssertFalse(reply.markdown.contains("Floor 2"))
        XCTAssertNil(reply.publishedText)
    }

    func testBylinesAreBoundToTheSharedWork() async throws {
        let social = "<meta property='og:title' content='Author (@maker) on Threads'><meta property='og:description' content='The original post'>"
        let owner = try await parse("www.threads.com/@maker/post/abc",social)
        XCTAssertEqual(owner.author,"Author")
        XCTAssertEqual(owner.handle,"@maker")
        let other = try await parse("www.threads.net/@other/post/abc",social)
        XCTAssertNil(other.author)
        let art = "<meta name='twitter:title' content='Blue by day'><meta name='twitter:description' content='Blue by day by Artist'>"
        let work = try await parse("www.pixiv.net/artworks/123",art)
        XCTAssertEqual(work.author,"Artist")
        let mismatched = try await parse("www.pixiv.net/artworks/124",art.replacingOccurrences(of:"day by",with:"night by"))
        XCTAssertNil(mismatched.author)
    }

    func testPublicWorkMetadataRejectsSiblingPostsAndActiveCode() async throws {
        func markup(_ record:String) -> String {
            "<title>Details</title><script type='application/ld+json'>" + record + "</script>"
        }
        for (address,other,kind) in [
            ("www.kuaishou.com/short-video/ab","/short-video/cd","VideoObject"),
            ("xueqiu.com/123/456","/123/457","SocialMediaPosting"),
            ("www.chiphell.com/thread-42-1-1.html","/thread-43-1-1.html","DiscussionForumPosting")
        ] {
            let page = markup("""
            [{"@type":"\(kind)","url":"\(other)","description":"Wrong work"},
             {"@type":"\(kind)","url":"https://\(address)","description":"Right work"}]
            """)
            let clip = try await parse(address,page)
            XCTAssertEqual(clip.markdown,"Right work")
        }
        let pen = try await parse("codepen.io/artist/pen/xyz",markup("""
            {"@type":"SoftwareSourceCode","programmingLanguage":{"name":"CSS"},"description":"Motion study",
            "text":"editor payload","codeSampleType":"example"}
            """) + "<article>Rendered demo</article>")
        XCTAssertTrue(pen.markdown.contains("Motion study"))
        XCTAssertTrue(pen.markdown.contains("CSS"))
        XCTAssertFalse(pen.markdown.contains("payload"))
        XCTAssertFalse(pen.markdown.contains("demo"))
        let album = try await parse("y.qq.com/n/ryqq/albumDetail/a1",markup("""
            {"@type":"MusicAlbum","byArtist":{"name":"Group"},"text":"Unrelated text"}
            """) + "<div class=mod_songlist>List</div>")
        XCTAssertEqual(album.author,"Group")
        XCTAssertEqual(album.markdown,"艺人 · Group")
        let itinerary = try await parse("www.alltrails.com/trail/us/state/day-hike",markup("""
            [{"@type":"Review","reviewBody":"Wrong review"},
            {"@type":"TouristTrip","itinerary":{"@type":"Place","name":"The Gorge"}}]
            """))
        XCTAssertEqual(itinerary.markdown,"路线地点 · The Gorge")
    }

    func testPodcastSummaryCannotComeFromAnotherEpisode() async throws {
        let html = """
        <meta property="og:title" content="The Moon"><meta property="og:description" content="Star Talk · Episode">
        <script type="application/ld+json">{"@type":"PodcastEpisode","url":"https://open.spotify.com/episode/xyz",
        "description":"Recommended episode","datePublished":"2020-01-01"}</script>
        <script type="application/ld+json">{"@type":"PodcastEpisode","url":"https://open.spotify.com/episode/abc",
        "description":"Lunar exploration and the night sky","datePublished":"2024-05-22"}</script>
        """
        let episode = try await parse("open.spotify.com/episode/abc",html)
        XCTAssertEqual(episode.markdown,"Lunar exploration and the night sky")
        XCTAssertEqual(episode.bodyResult,.partial)
        XCTAssertEqual(episode.publishedText,"2024-05-22")
        let artist = "<li><div class=title>创作者</div><div class=content>Studio</div></li>"
        let channel = try await parse("podcasts.apple.com/cn/podcast/test/id123","<title>Show</title><meta name=description content='Series overview'>"+artist)
        XCTAssertEqual(channel.author,"Studio")
    }
}
