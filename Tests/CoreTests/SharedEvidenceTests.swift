import Foundation
import Intake
import XCTest
@testable import ClipCore

final class SharedEvidenceTests:XCTestCase {
    private struct Offline:WebClient {
        func get(_ url:URL,image:Bool) async throws -> Fetch {
            XCTFail("Local input must not request a page or attachment")
            throw URLError(.notConnectedToInternet)
        }
    }

    func testTrailEmbedKeepsQueryAndDoesNotDecodePlainOrPrivateShares() {
        let src = "https://www.alltrails.com/widget/trail/canada/alberta/skyline-trail-jasper?u=m&amp;map=true"
        let plain = src.replacingOccurrences(of:"&amp;",with:"&")
        XCTAssertEqual(Inbox.links("<iframe src='\(src)'></iframe>"),[plain])
        XCTAssertEqual(Inbox.links("<iframe src=\"\(src)\"></iframe>"),[plain])
        XCTAssertEqual(Inbox.links(src),[src])
        XCTAssertTrue(Inbox.links("【微信朋友圈】<iframe src='\(src)'></iframe>").isEmpty)
    }

    func testKuaishouFailedRedirectKeepsShareLabelButNeverPromotesItToBody() async throws {
        struct Missing:WebClient {
            func get(_ url:URL,image:Bool) async throws -> Fetch {
                let html = "<div class=error-content>作品未找到</div>"
                return Fetch(data:Data(html.utf8),finalURL:URL(string:"https://v.m.chenzhongtech.com/fw/photo/3x1234567890abc")!,type:"text/html")
            }
        }
        let root = fm.temporaryDirectory.at(UUID().uuidString)
        defer { try? fm.removeItem(at:root) }
        let inbox = Inbox(root:root)
        let url = "https://v.kuaishou.com/example"
        let input = "\" 周末旅行 " + url + " 复制此消息，打开【快手】直接观看！"
        try inbox.enqueue(input)
        let receipt = try XCTUnwrap(inbox.list().first)
        let clip = try await Library(inbox:inbox,web:Missing()).prepare(receipt)
        XCTAssertEqual(clip.original,url)
        XCTAssertEqual(clip.sourceID,"3x1234567890abc")
        XCTAssertEqual(clip.title,"周末旅行")
        XCTAssertEqual(clip.provenance,"分享附文")
        XCTAssertEqual(clip.sharedText,input)
        XCTAssertTrue(clip.markdown.isEmpty && clip.assets.isEmpty)
        XCTAssertEqual(clip.bodyResult,.failed)
        XCTAssertTrue(clip.warnings.contains(where:{ $0.contains("作品未找到") }))
        var local = receipt
        local.sourceOnly = true
        let offline = try await Library(inbox:inbox,web:Offline()).prepare(local)
        XCTAssertEqual(offline.title,"周末旅行")
        XCTAssertEqual(offline.bodyResult,.skipped)
        local.text = input + " https://example.org/other"
        let multiple = try await Library(inbox:inbox,web:Offline()).prepare(local)
        XCTAssertNotEqual(multiple.title,"周末旅行")
    }

    func testExplicitExcerptAndOriginalSurviveReceiptRestartAndArchive() async throws {
        let root = fm.temporaryDirectory.at(UUID().uuidString)
        defer { try? fm.removeItem(at:root) }
        try root.mkdir()
        let url = "https://weibo.com/123/abc"
        let via = "https://example.org/reprint"
        let quote = "一段原话\nhttps://example.org/another\n![不要请求](https://example.org/test.png)"
        let file = root.at("校园截图.jpg")
        let bytes = Data([255,216,255,217])
        try bytes.write(to:file)
        let inbox = Inbox(root:root)
        let id = try inbox.enqueueExcerpt(source:url,title:"校园",text:quote,destination:"收藏",attachments:[file],via:via,screenshots:true)
        try fm.removeItem(at:file)
        let reopened = Inbox(root:root)
        let tasks = try reopened.list()
        XCTAssertEqual(tasks.map(\.id),[id])
        let lib = Library(inbox:reopened,web:Offline())
        let clip = try await lib.prepare(tasks[0])
        XCTAssertEqual(clip.platformID,"weibo")
        XCTAssertEqual(clip.sourceID,"abc")
        XCTAssertEqual(clip.bodyResult,.partial)
        XCTAssertEqual(clip.selection,quote)
        XCTAssertNil(clip.separateSelection)
        XCTAssertNil(clip.sharedText)
        XCTAssertEqual(clip.personal.collection,"收藏")
        XCTAssertEqual(clip.assets.map(\.role),[.screenshot])
        let saved = try await lib.save(clip)
        let zip = try await lib.export(saved,zipped:true)
        defer { try? fm.removeItem(at:zip.deletingLastPathComponent()) }
        let fresh = Library(inbox:Inbox(root:root.at("new")),web:Offline())
        let restored = try await fresh.restore(zip)
        XCTAssertEqual(restored.original,url)
        XCTAssertEqual(restored.excerptSource,via)
        XCTAssertEqual(restored.selection,quote)
        let folder = fresh.saved(restored.id)
        let md = try String(contentsOf:folder.at("article.md"),encoding:.utf8)
        XCTAssertTrue(md.contains("选文（非全文）") && md.contains(via))
        XCTAssertEqual(md.components(separatedBy:"一段原话").count,2)
        XCTAssertFalse(md.contains("![不要请求]"))
        XCTAssertEqual(try Data(contentsOf:folder.at(XCTUnwrap(restored.assets.first?.path))),bytes)
        XCTAssertThrowsError(try inbox.enqueueExcerpt(source:url,text:" ",via:via))
        XCTAssertThrowsError(try inbox.enqueueExcerpt(source:url,text:quote,via:"file:///secret"))
        XCTAssertThrowsError(try inbox.enqueueExcerpt(source:url,text:quote,attachments:[file]))
        XCTAssertTrue(try inbox.list().isEmpty)
    }

    func testSafariOnlySelectionAndUnusablePage() async throws {
        let root = fm.temporaryDirectory.at(UUID().uuidString)
        defer { try? fm.removeItem(at:root) }
        let inbox = Inbox(root:root)
        let library = Library(inbox:inbox,web:Offline())
        let address = "https://mp.weixin.qq.com/s/article"
        for html in [nil,"<title>未加载</title>","<div id=js_content>原文内容</div>"] as [String?] {
            let receipt = try inbox.start()
            receipt.input.link = address
            receipt.input.selection = "已选择段落"
            receipt.input.html = html
            let id = try receipt.commit()
            let c = try await library.prepare(inbox.list()[0])
            if html?.contains("js_content") == true {
                XCTAssertEqual(c.separateSelection,"已选择段落")
                XCTAssertEqual(c.markdown,"原文内容")
            } else {
                XCTAssertEqual(c.excerptOnly,true)
                XCTAssertEqual(c.markdown,"已选择段落")
                XCTAssertEqual(c.provenance,"页面选中文字")
            }
            try await library.discard(id)
        }
    }

    func testUserOpenedPageBoundToIdentityAndVisibleSelection() async throws {
        let root = fm.temporaryDirectory.at(UUID().uuidString)
        defer { try? fm.removeItem(at:root) }
        let inbox = Inbox(root:root)
        let library = Library(inbox:inbox,web:Offline())
        func source(_ url:String) -> Clip {
            var clip = Clip()
            clip.original = "https://" + url
            let link = URL(string:clip.original!)!
            let adapter = PageAdapter.forURL(link)
            clip.platform = adapter.name
            clip.sourceID = adapter.contentID(link)
            return clip
        }
        for path in ["www.kuaishou.com/short-video/abc","weibo.com/123/test","tieba.baidu.com/p/123","mp.weixin.qq.com/s/abc"] {
            XCTAssertTrue(RenderedPage.canOpen(source(path)),path)
        }
        for path in ["tieba.baidu.com/p/123?pn=2","mp.weixin.qq.com/mp/wappoc_appmsgcaptcha","www.reddit.com/login",
                     "discord.com/channels/1/2/3","user.qzone.qq.com/123","weibo.com.example.org/123/abc"] {
            XCTAssertFalse(RenderedPage.canOpen(source(path)),path)
        }
        let answer = source("zhidao.baidu.com/question/15/answer/28")
        XCTAssertTrue(RenderedPage.canOpen(answer))
        XCTAssertTrue(RenderedPage.matches(URL(string:"https://zhidao.baidu.com/question/15/answer/28.html")!,clip:answer))
        for path in ["zhidao.baidu.com/question/15.html","zhidao.baidu.com/question/15/answer/29",
                     "zhidao.baidu.com/question/15/answer/28#other","zhidao.baidu.com/user"] {
            XCTAssertFalse(RenderedPage.matches(URL(string:"https://" + path)!,clip:answer))
        }
        let trade = source("trade.guancha.cn/content/1332.html")
        XCTAssertEqual(trade.sourceID,"trade/1332")
        XCTAssertTrue(RenderedPage.canOpen(trade))
        XCTAssertFalse(RenderedPage.matches(URL(string:"https://trade.guancha.cn/content/1333.html")!,clip:trade))
        XCTAssertFalse(RenderedPage.canOpen(source("zhidao.baidu.com/daily/view?id=4076")))
        XCTAssertFalse(RenderedPage.canOpen(source("fake.guancha.cn/Tech/2026_01_01_1332.shtml")))
        var archived = source("tieba.baidu.com/p/123")
        archived.original = "http://tieba.baidu.com/p/123"
        XCTAssertTrue(RenderedPage.canOpen(archived))
        XCTAssertTrue(RenderedPage.matches(URL(string:"https://tieba.baidu.com/p/123")!,clip:archived))
        XCTAssertFalse(RenderedPage.matches(URL(string:archived.original!)!,clip:archived))
        let clip = source("www.reddit.com/r/swift/comments/post")
        let page = RenderedPage(url:URL(string:clip.original! + "/sample/")!,
            html:"<shreddit-post id=t3_post><div slot=text-body>原帖</div></shreddit-post>",selection:"选区")
        let selection = try RenderedPage.checked(["url":page.url.absoluteString,"selection":"选区"],
            before:page.url,after:page.url,clip:clip,selectionOnly:true)
        XCTAssertTrue(selection.html.isEmpty)
        XCTAssertThrowsError(try RenderedPage.checked(["url":page.url.absoluteString],
            before:page.url,after:page.url,clip:clip,selectionOnly:true))
        try await library.enqueuePage(page,for:clip)
        let full = try await library.prepare(inbox.list()[0])
        XCTAssertEqual(full.markdown,"原帖")
        XCTAssertEqual(full.sourceID,"post")
        let first = try await library.save(full)
        try await library.enqueueSelection(selection,for:first)
        let selected = try await library.prepare(inbox.list()[0])
        XCTAssertEqual(selected.markdown,"选区")
        XCTAssertEqual(selected.item,first.item)
        XCTAssertEqual(Clip.preferred([selected,first])?.id,first.id)
        do {
            _ = try await library.save(selected,duplicates:.touch)
            XCTFail("A different excerpt must not be discarded by duplicate handling")
        } catch is Problem {}
        for path in ["www.reddit.com/r/swift/comments/post2","www.reddit.com/r/other/comments/post",
                     "other.reddit.com/r/swift/comments/post","www.reddit.com/r/swift/comments/post/slug/reply"] {
            let wrong = RenderedPage(url:URL(string:"https://"+path)!,html:page.html,selection:"选区")
            XCTAssertThrowsError(try wrong.validate(for:clip))
        }
        let other = RenderedPage(url:page.url,html:"<link rel=canonical href='https://www.reddit.com/r/swift/comments/post2'>" + page.html,selection:nil)
        do {
            _ = try await library.enqueuePage(other,for:clip)
            XCTFail("Accepted another article's canonical")
        } catch PostFailure.wrongPost {}
    }

    func testShareCoordinatesDoNotUseViewportOrAmbiguousQuery() async throws {
        let root = fm.temporaryDirectory.at(UUID().uuidString)
        defer { try? fm.removeItem(at:root) }
        let inbox = Inbox(root:root)
        let path = "https://www.google.com/maps/search/?api=1&query_place_id=sample123&query="
        try inbox.enqueue(path+"47.5%2C-122.3")
        let clip = try await Library(inbox:inbox,web:Offline()).prepare(inbox.list()[0])
        XCTAssertTrue(clip.markdown.contains("经度 · -122.3"))
        XCTAssertEqual(clip.sourceID,"place/sample123")
        XCTAssertEqual(clip.provenance,"Google Maps 分享网址")
        for value in ["91,1","11,-181","1,2&query=1,2","1,2&query_place_id=another","@30,90,10z"] {
            XCTAssertNil(PageAdapter.sharedPin(URL(string:path + value)!))
        }
    }

    func testOwnerTextFilesStayOfflineAndPreserveOriginals() async throws {
        let root = fm.temporaryDirectory.at(UUID().uuidString)
        defer { try? fm.removeItem(at:root) }
        let text = Data("整理记录\n![图](assets/absent.jpg) <img src=https://example.org/x>".utf8)
        let post = Data("【Telegram】https://example.org/msg\n第二段".utf8)
        let inputs = [text,post,Data([0xff,0xfe,0x00])]
        for site in ProvidedSource.allCases {
            let base = root.at(site.rawValue)
            try base.mkdir()
            let inbox = Inbox(root:base)
            let files = ["一.TXT","二.md","bad.txt"].map { base.at($0) }
            for (file,bytes) in zip(files,inputs) { try bytes.write(to:file) }
            _ = try inbox.enqueueProvided(site,text:"",attachments:files)
            for file in files { try fm.removeItem(at:file) }
            let library = Library(inbox:inbox,web:Offline())
            let input = try XCTUnwrap(Inbox(root:base).list().first)
            let clip = try await library.prepare(input)
            XCTAssertEqual(clip.platform,site.rawValue)
            XCTAssertEqual(clip.title,"整理记录")
            XCTAssertNil(clip.original)
            XCTAssertNil(clip.parsedAt)
            XCTAssertEqual(clip.bodyResult,.partial)
            XCTAssertTrue(clip.warnings.contains { $0.contains("UTF-8") })
            XCTAssertTrue(clip.markdown.contains("第二段"))
            XCTAssertFalse(clip.markdown.contains("]("))
            XCTAssertFalse(clip.markdown.contains("<img"))
            let saved = try await library.save(clip)
            let archive = try await library.export(saved,zipped:true)
            defer { try? fm.removeItem(at:archive.deletingLastPathComponent()) }
            let dest = Library(inbox:Inbox(root:base.at("check")),web:Offline())
            let restored = try await dest.restore(archive)
            XCTAssertEqual(restored.provenance,clip.provenance)
            XCTAssertEqual(restored.assets.map(\.role),[.document,.document,.document])
            let documents = dest.saved(restored.id)
            for (asset,bytes) in zip(restored.assets,inputs) {
                XCTAssertEqual(try Data(contentsOf:documents.at(XCTUnwrap(asset.path))),bytes)
            }
            let rows = try await dest.entries()
            XCTAssertEqual(Clip.catalog(rows,folder:.platform(site.rawValue),search:"第二段").count,1)
        }
    }

    func testAttributedFilesAreOneReceiptWithoutAnyURLRequest() async throws {
        let root = fm.temporaryDirectory.at(UUID().uuidString)
        defer { try? fm.removeItem(at:root) }
        try root.mkdir()
        let inbox = Inbox(root:root)
        let library = Library(inbox:inbox,web:Offline())
        let picture = root.at("sample.jpg"), original = root.at("movie.mov")
        let words = "【Telegram】https://example.org/post\n![外部图](https://example.org/img)"
        for site in ProvidedSource.allCases {
            try Data([255,216,255,217]).write(to:picture)
            try Data("synthetic video fixture".utf8).write(to:original)
            let id = try inbox.enqueueProvided(site,title:"指定来源",text:words,attachments:[picture,original],
                screenshots:true,destination:"收藏")
            try fm.removeItem(at:picture)
            try fm.removeItem(at:original)
            let inputs = try Inbox(root:root).list()
            XCTAssertEqual(inputs.map(\.id),[id])
            let clip = try await library.prepare(inputs[0])
            XCTAssertNil(clip.original)
            XCTAssertEqual(clip.platform,site.rawValue)
            XCTAssertEqual(clip.title,"指定来源")
            XCTAssertEqual(clip.assets.map(\.role),[.screenshot,.video])
            XCTAssertEqual(clip.bodyResult,.partial)
            XCTAssertEqual(clip.personal.collection,"收藏")
            XCTAssertFalse(clip.markdown.contains("!["))
            let saved = try await library.save(clip)
            let file = try await library.export(saved,zipped:true)
            defer { try? fm.removeItem(at:file.deletingLastPathComponent()) }
            let copy = Library(inbox:Inbox(root:root.at("check")))
            let result = try await copy.restore(file)
            XCTAssertEqual(result.platform,site.rawValue)
            XCTAssertEqual(result.provenance,clip.provenance)
            XCTAssertEqual(result.markdown,clip.markdown)
            XCTAssertEqual(result.assets.map(\.size),clip.assets.map(\.size))
        }
        XCTAssertThrowsError(try inbox.enqueueProvided(.moments,text:" "))
        XCTAssertThrowsError(try inbox.enqueueProvided(.qzone,text:"original",attachments:[root.at("fake.html")]))
        try Data([255,216,255,217]).write(to:picture)
        _ = try inbox.enqueueProvided(.discord,text:"",attachments:[picture])
        let item = try await library.prepare(inbox.list()[0])
        XCTAssertEqual(item.bodyResult,.skipped)
        XCTAssertEqual(item.assets.first?.role,.image)
        XCTAssertEqual(item.platformID,"discord")
    }
}
