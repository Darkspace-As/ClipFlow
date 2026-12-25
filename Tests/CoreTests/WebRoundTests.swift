import Foundation
import XCTest
import Intake
@testable import ClipCore

final class WebRoundTests: XCTestCase {
    func parse(_ html: String, _ address: String) async throws -> Clip {
        let url = try XCTUnwrap(URL(string: address))
        return try await PageAdapter.forURL(url).parse(html:html,url:url,original:address,mode:.none,limit:0)
    }

    func testSingleMapPanelWithoutViewportOrNearbyBusiness() async throws {
        let link = "https://www.google.com/maps/search/?api=1&query=10,20&query_place_id=Place001"
        let head = """
        <meta property="og:title" content="Google Maps">
        <meta property="og:image" content="https://maps.google.com/maps/api/staticmap?key=private">
        """
        let panel = """
        <div role="main" aria-label="体育馆"><h1>体育馆</h1>
        <div role="region" aria-label="体育馆简介">城市体育场</div>
        <button aria-label="地址: 体育路 10 号"><div>体育路 10 号</div></button>
        <div role="region" aria-label="附近">隔壁便利店</div></div>
        """
        let place = try await parse(head + panel,link)
        XCTAssertEqual(place.title,"体育馆")
        XCTAssertEqual(place.bodyResult,.partial)
        XCTAssertTrue(place.markdown.contains("体育路 10 号") && place.markdown.contains("城市体育场"))
        XCTAssertTrue(place.markdown.contains("Place001"))
        XCTAssertFalse(place.markdown.contains("便利店"))
        XCTAssertTrue(place.assets.isEmpty)
        for other in [panel + panel, panel.replacingOccurrences(of:"<h1>体育馆",with:"<h1>餐厅"),
                      panel.replacingOccurrences(of:"<div>体育路 10 号",with:"<div>停车场")] {
            let rejected = try await parse(head + other,link)
            XCTAssertTrue(rejected.markdown.isEmpty)
        }
    }

    func testTencentWorkNotPlayerOrRecommendation() async throws {
        let url = "https://v.qq.com/x/page/work123.html"
        let html = """
        <link rel="canonical" href="\(url)">
        <meta name="author" content="Tencent VFE Team">
        <div class="video-detail-intro-old"><div id="mvp_pc_introduction"><span class="title">公开课</span></div>
        <div class="detail-info-txt">100次播放 · 2020年2月22日上传</div></div>
        <div id="mvp_pc_sv_mixed_feeds_sv_detail_play_list">
          <div class="video-item"><div class="corner-wrap"><span class="text">53:37</span></div>
          <div class="video-item-right-main selected">公开课</div></div>
        </div>
        <div>错误码 70011103</div>
        <div class="video-item"><div class="video-item-right-main selected">推荐视频</div></div>
        """
        let work = try await parse(html,url)
        XCTAssertEqual(work.title,"公开课")
        XCTAssertEqual(work.uploadedText,"2020年2月22日")
        XCTAssertNil(work.publishedText)
        XCTAssertNil(work.author)
        XCTAssertEqual(work.markdown,"上传日期 · 2020年2月22日\n\n时长 · 53:37")
        XCTAssertEqual(work.bodyResult,.partial)
        XCTAssertEqual(work.assets.first(where: { $0.role == .video })?.source,url)
        let wrong = try await parse(html.replacingOccurrences(of:"work123",with:"work456"),url)
        XCTAssertTrue(wrong.markdown.isEmpty)
        let other = try await parse(html.replacingOccurrences(of:"selected\">公开课",with:"selected\">其他课"),url)
        XCTAssertFalse(other.markdown.contains("53:37"))
    }

    func testVisibleProductSectionsStayBoundToListing() async throws {
        let link = "https://www.etsy.com/listing/123/demo"
        let html = """
        <h1>Original</h1><h2>Item details</h2><h3>Highlights</h3>
        <div>Made by <a>Artist</a></div><p>Materials: Porcelain</p>
        <p>Deep blue glazed cup, handmade in the studio.</p>
        <button>Learn more about this item</button><h2>Shipping and return policies</h2>
        <section>Another seller's red cup</section>
        """
        let listing = try await parse(html,link)
        XCTAssertEqual(listing.author,"Artist")
        XCTAssertEqual(listing.bodyResult,.partial)
        XCTAssertTrue(listing.markdown.contains("Deep blue"))
        XCTAssertFalse(listing.markdown.contains("red cup"))
        for variant in [html+html, "<div>This item is unavailable</div>"+html,
                        "<link rel=canonical href='https://www.etsy.com/listing/456/wrong'>"+html] {
            let invalid = try await parse(variant,link)
            XCTAssertFalse(invalid.markdown.contains("Deep blue"))
        }
        let wrong = try await parse("""
        <p>eBay item number:77</p><p>Item specifics</p><div>Brand</div><div>Other company</div>
        <div>Type</div><div>Wrong item</div><h2>Item description from the seller</h2>
        ""","https://www.ebay.com/itm/88")
        XCTAssertTrue(wrong.markdown.isEmpty)
    }

    func testVisibleThreadFallbackStopsAtShareAndHonorsExistingPost() async throws {
        let link = "https://www.reddit.com/r/swift/comments/xyz/example/"
        let text = """
        <div>r/swift</div><div>5y ago</div><span>u/reader</span><h1>Design notes</h1>
        <p>A long enough original paragraph about making charts accessible.</p>
        <div>Share</div><div>Sort by:</div><p>Someone else's reply</p>
        """
        let clip = try await parse(text,link)
        XCTAssertEqual(clip.author,"u/reader")
        XCTAssertFalse(clip.markdown.contains("reply"))
        XCTAssertTrue(clip.markdown.contains("accessible"))
        let outside = try await parse(text.replacingOccurrences(of:"r/swift",with:"r/unrelated"),link)
        XCTAssertTrue(outside.markdown.isEmpty)
        let existing = try await parse(text+"<shreddit-post id=t3_xyz><div slot=text-body>Preferred post</div></shreddit-post>",link)
        XCTAssertEqual(existing.markdown,"Preferred post")
    }

    func testFilingBindingAndIncompleteResponses() async throws {
        let request = URL(string:"https://stockn.xueqiu.com/SZ300496/20220823277750.pdf")!
        XCTAssertTrue(PublicFiling.accepts(request))
        for raw in ["https://example.org/SZ300496/20220823277750.pdf",
                    "http://stockn.xueqiu.com/SZ300496/20220823277750.pdf",
                    request.absoluteString + "?token=example"] {
            XCTAssertFalse(PublicFiling.accepts(URL(string:raw)!))
        }
        struct Broken: WebClient {
            let redirect: Bool
            func get(_ url: URL, image: Bool) async throws -> Fetch {
                let data = Data((redirect ? "%PDF-1.4\n%%EOF" : "%PDF-1.4\ntruncated").utf8)
                let target = redirect ? URL(string:"https://stockn.xueqiu.com/SZ300496/20220823277751.pdf")! : url
                return Fetch(data:data,finalURL:target,type:"application/pdf")
            }
        }
        let root = fm.temporaryDirectory.at(UUID().uuidString)
        defer { try? fm.removeItem(at:root) }
        let box = Inbox(root:root)
        try box.enqueue(request.absoluteString)
        for redirect in [false,true] {
            let lib = Library(inbox:box,web:Broken(redirect:redirect))
            let draft = try await lib.prepare(box.list()[0])
            XCTAssertEqual(draft.original,request.absoluteString)
            XCTAssertEqual(draft.bodyResult,.failed)
            XCTAssertTrue(draft.assets.isEmpty)
        }
    }

    func testRestrictedSiteFixturesFailClosedAndDoNotImportRecommendations() async throws {
        let fixtures = [
            ("bbs.nga.cn/read.php?tid=42","<p id=postcontent1 class=postcontent>Unrelated</p>"),
            ("www.chiphell.com/forum.php?mod=viewthread&tid=42&page=2","<div class=t_f>Unrelated</div>"),
            ("user.lofter.com/post/42_ab","<title>LOFTER（乐乎）</title><article>Unrelated</article>"),
            ("www.imdb.com/title/tt1234567/","<div id=challenge-container></div><div data-testid=plot>Unrelated</div>"),
            ("demo.fandom.com/wiki/Topic","<div class=noarticletext></div><div class=mw-parser-output>Unrelated</div>"),
            ("www.tripadvisor.com/Attraction_Review-g1-d2-Reviews-X.html","<div class=entry>Unrelated</div>"),
            ("www.etsy.com/listing/123/demo","<div data-buy-box-listing-unavailable></div><div class=listing-description>Unrelated</div>"),
            ("y.qq.com/n/ryqq/albumDetail/a1","<h1 class=data__name>Name</h1><div class=songlist__info>Unrelated</div>")
        ]
        for (page, html) in fixtures {
            let result = try await parse(html,"https://" + page)
            XCTAssertFalse(result.markdown.contains("Unrelated"),page)
        }
        let nga = try await parse("""
            <h2 id=postsubject0>Topic</h2><span id=postauthor0>Maker</span>
            <div class=postcontent id=postcontent1>Reply</div><div id=postcontent0>First post</div>
            ""","https://bbs.nga.cn/read.php?tid=42")
        XCTAssertEqual(nga.author,"Maker")
        XCTAssertEqual(nga.markdown,"First post")
        let chiphell = try await parse("""
            <h1 id=thread_subject>Desktop</h1><div id=postlist><div id=post_9><div class=t_f>Review</div></div>
            <div id=post_10><div class=t_f>Reply</div></div></div>
            ""","https://www.chiphell.com/forum.php?mod=viewthread&tid=123")
        XCTAssertEqual(chiphell.markdown,"Review")
        XCTAssertEqual(chiphell.sourceID,"123")
        let answer = try await parse("<div class=q-text><p class=qu-truncateLines--6>Partial</p></div>",
                                     "https://www.quora.com/Example")
        XCTAssertEqual(answer.bodyResult,.partial)
    }
}
