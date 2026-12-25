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
}
