import Foundation
import Intake
import XCTest
@testable import ClipCore

final class BreadthTests:XCTestCase {
    private func site(_ address:String) -> PlatformDefinition? { PlatformRegistry.match(URL(string:"https://" + address)) }

    func testRoutesAndPublicSampleInventory() throws {
        let all = PlatformRegistry.all
        XCTAssertEqual(all.map(\.number), Array(1...120))
        XCTAssertEqual(Set(all.map(\.id)).count, all.count)
        XCTAssertEqual(Set(all.map(\.name)).count, all.count)
        let base = URL(fileURLWithPath:#filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().appendingPathComponent("docs/platforms/samples")
        var checked = Set<Int>()
        for file in ["01-40","41-80","81-120"] {
            let input = try String(contentsOf:base.appendingPathComponent(file+".tsv"),encoding:.utf8)
            for row in input.split(whereSeparator:\.isNewline) {
                let fields = row.split(separator:"\t").map(String.init)
                let number = try XCTUnwrap(fields.first.flatMap(Int.init))
                XCTAssertEqual(fields.count,3)
                XCTAssertTrue(checked.insert(number).inserted)
                if fields[1] == "-" { XCTAssertTrue(all[number-1].shareOnly); continue }
                let address = try XCTUnwrap(Inbox.links("好文「"+fields[1]+"」，推荐").first)
                XCTAssertEqual(PlatformRegistry.match(URL(string:address))?.number,number,fields[1])
                XCTAssertFalse(fields[2].isEmpty)
            }
        }
        XCTAssertEqual(checked,Set(all.map(\.number)))
        for spec in all {
            if !spec.pathPattern.isEmpty { XCTAssertEqual(try NSRegularExpression(pattern:spec.pathPattern).numberOfCaptureGroups,1,spec.id) }
            for host in spec.domains + spec.shortcuts {
                XCTAssertEqual(site(host+"/example")?.id,spec.id,host)
                if !host.contains("/") { XCTAssertNil(site(host+".wrong.example/post"),host) }
            }
        }
        XCTAssertEqual(site("tv.sohu.com/v/a")?.name,"搜狐视频")
        XCTAssertEqual(site("www.sohu.com/a/a")?.name,"搜狐新闻")
        XCTAssertEqual(site("music.163.com/song?id=23")?.name,"网易云音乐")
        XCTAssertNil(site("google.com/maps-ad"))
        XCTAssertNil(site("fake.google.com/maps"))
        XCTAssertNil(site("b23.tv@evil.example"))
        XCTAssertNil(site("wrongbilibili.com/a"))
        XCTAssertNil(site("x.com:9001/jack/status/12"))
        XCTAssertEqual(Inbox.links("图文 (https://en.wikipedia.org/wiki/Swift_(programming_language))。"),["https://en.wikipedia.org/wiki/Swift_(programming_language)"])
    }

    func testIDsRedirectsAndAddressBoundaries() async throws {
        func key(_ address:String) -> String? {
            let url = URL(string:"https://" + address)!
            return PageAdapter.forURL(url).contentID(url)
        }
        XCTAssertEqual(key("www.bilibili.com/video/BV1ta4y1i7KA/?spm_id_from=x"),"video/BV1ta4y1i7KA")
        XCTAssertEqual(key("www.threads.net/@user/post/xy12"),key("www.threads.com/@user/post/xy12"))
        XCTAssertEqual(key("redd.it/abc"),key("reddit.com/r/topic/comments/abc/title"))
        XCTAssertNotEqual(key("music.163.com/song?id=12"),key("music.163.com/album?id=12"))
        XCTAssertNotEqual(key("book.douban.com/subject/123/"),key("movie.douban.com/subject/123/"))
        XCTAssertNotEqual(key("mastodon.social/@user/42"),key("fosstodon.org/@user/42"))
        XCTAssertNil(key("news.ycombinator.com/item?id=1&id=2"))
        XCTAssertNil(key("x.com/u/status/123abc"))
        XCTAssertNil(key("youtube.com/abcdefghijk"))
        let route = PublicWeb.Route(start:URL(string:"https://b23.tv/key")!,image:false)
        let ok = await route.accepts(URL(string:"https://www.bilibili.com/video/BV123")!)
        let replacement = await route.accepts(URL(string:"https://www.bilibili.com/video/BV124")!)
        let crossSite = await route.accepts(URL(string:"https://www.bilibili.com.other.com/video/BV123")!)
        XCTAssertTrue(ok)
        XCTAssertFalse(replacement || crossSite)
        for host in ["localhost","127.0.0.1","[::1]","192.168.0.1","metadata.internal","host.local","example.com:9999","user@github.com"] {
            XCTAssertFalse(PublicWeb.allowed(URL(string:"https://"+host)!))
        }
        for bytes:[UInt8] in [[127,0,0,1],[169,254,169,254],[10,2,3,4],[172,16,4,5],[100,68,0,1],[192,168,1,1],Array(repeating:0,count:16),[0,0,0,0,0,0,0,0,0,0,255,255,127,0,0,1]] {
            XCTAssertFalse(WebAccess.routable(bytes))
        }
        XCTAssertTrue(WebAccess.routable([93,184,216,34]))
    }

    func testShareOnlyAndUnavailableInput() async throws {
        struct NoWeb:WebClient {
            func get(_ url:URL,image:Bool) async throws -> Fetch {
                XCTFail("private link fetched")
                throw URLError(.badURL)
            }
        }
        let dir = fm.temporaryDirectory.at(UUID().uuidString)
        defer { try? fm.removeItem(at:dir) }
        let inbox = Inbox(root:dir), library = Library(inbox:inbox,web:NoWeb())
        for (id,address) in [("channels","channels.weixin.qq.com/test"),("qzone","user.qzone.qq.com/12"),("discord","discord.com/channels/123/456/7"),("telegram","t.me/c/123/444"),("snapchat","www.snapchat.com/add/xxx")] {
            let source = "https://" + address
            try inbox.enqueue("我的资料 " + source)
            let clip = try await library.prepare(inbox.list()[0])
            XCTAssertEqual(clip.platformID,id)
            XCTAssertEqual(clip.original,source)
            XCTAssertEqual(clip.bodyResult,.skipped)
            XCTAssertNotNil(clip.sharedText)
            try await library.save(clip)
        }
        try inbox.enqueue("【微信朋友圈】本人提供的说明")
        let manual = try await library.prepare(inbox.list()[0])
        XCTAssertEqual(manual.platformID,"moments")
        XCTAssertEqual(manual.provenance,"用户指定来源")
        let record = try await library.save(manual)
        let reopened = try BundleIO.check(library.saved(record.id))
        XCTAssertTrue(reopened.markdown.contains("本人提供"))
        XCTAssertEqual(reopened.category,"帖子")
    }

    func testExtractionBoundaries() async throws {
        func parse(_ host:String,_ html:String) async throws -> Clip {
            let url = URL(string:"https://"+host)!
            return try await PageAdapter.forURL(url).parse(html:html,url:url,original:url.absoluteString,mode:.visible,limit:10)
        }
        let post = try await parse("mp.weixin.qq.com/s/abc","<div id=activity-name>文章</div><a id=js_name>甲</a><div id=js_content>第一<img data-src='/a.png'><div class=advertisement>广告</div>第二<img data-src='/b.png'></div>")
        XCTAssertEqual(post.author,"甲")
        XCTAssertEqual(post.assets.compactMap(\.source),["https://mp.weixin.qq.com/a.png","https://mp.weixin.qq.com/b.png"])
        XCTAssertFalse(post.markdown.contains("广告"))
        let video = try await parse("www.bilibili.com/video/BV123","<title>测试短片</title><meta name=twitter:image content=/p.png><div id=v_desc>说明</div>")
        XCTAssertEqual(video.markdown,"说明")
        XCTAssertEqual(video.assets.first(where:{ $0.role == .video })?.source,video.original)
        XCTAssertTrue(video.assets.allSatisfy{ $0.path == nil })
        let gate = try await parse("www.bilibili.com/video/BV123","<title>验证码_哔哩哔哩</title><article>验证码提示</article>")
        XCTAssertEqual(gate.bodyResult,.failed)
        XCTAssertTrue(gate.markdown.isEmpty)
        let mix = try await parse("www.threads.net/@aa/post/12","<meta name=twitter:description content=分享><article>推荐一</article><article>推荐二</article>")
        XCTAssertEqual(mix.markdown,"分享")
        XCTAssertEqual(mix.bodyResult,.partial)
        let raw = Data("<meta charset=gbk>".utf8) + Data([0xd6,0xd0,0xce,0xc4])
        XCTAssertEqual(WebAccess.decode(raw),"<meta charset=gbk>中文")
    }
}
