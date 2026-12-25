import Foundation
import XCTest
import Intake
@testable import ClipCore

private actor RecoveryWeb: WebClient {
    var visited: [String] = []
    let html: String?
    let fail: Bool
    init(_ html: String? = nil, fail: Bool = false) { self.html = html; self.fail = fail }
    func get(_ url: URL, image: Bool) async throws -> Fetch {
        visited.append(url.path)
        if fail { throw URLError(.notConnectedToInternet) }
        if image {
            let data = Data(base64Encoded:"iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII=")!
            return Fetch(data:data,finalURL:url,type:"image/png")
        }
        guard let html else { throw URLError(.unsupportedURL) }
        return Fetch(data:Data(html.utf8),finalURL:url,type:"text/html")
    }
}

final class RecoveryTests: XCTestCase {
    let root = FileManager.default.temporaryDirectory.at(UUID().uuidString)
    var inbox: Inbox { Inbox(root:root) }
    override func tearDownWithError() throws {
        if fm.fileExists(atPath:root.path) { try fm.removeItem(at:root) }
    }
    let original = "https://www.coolapk.com/feed/42?s=private"
    func testCoSelectedMarkdownBindsOnlyUnambiguousPicturesThroughRestore() async throws {
        let web = RecoveryWeb(fail:true)
        let store = Library(inbox:inbox,web:web)
        let receipt = try inbox.start()
        let source = root.at("原件")
        try source.mkdir()
        let doc = source.at("文档.markdown")
        let image = source.at("夏 日.png")
        let body = """
        # 旅行手记
        ![海边](./assets/夏%20日.png "傍晚")
        [配套字幕](<assets/字幕 文件.srt>)
        [未选择](assets/不存在.pdf)
        ```
        ![代码里的示例](assets/示例.png)
        ```
        ![不能越界](../夏%20日.png)
        ![重名](重名.png)
        ![不能按暂存名猜测](assets/1.png)
        ![仅链接](https://example.org/no-download.png)
        \u{60}![示例](夏%20日.png)\u{60}
        """
        let png = try XCTUnwrap(Data(base64Encoded:"iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII="))
        try Data(body.utf8).write(to:doc)
        try png.write(to:image)
        try receipt.copy(doc)
        try receipt.copy(image)
        for _ in 0..<2 {
            try receipt.accept(receipt.nextCopy().copy(image,suggestedName:"重名.png"))
        }
        let subtitle = source.at("字幕 文件.srt")
        let subtitleBytes = Data("1\n00:00:01,000 --> 00:00:04,000\n旅行手记".utf8)
        try subtitleBytes.write(to:subtitle)
        try receipt.copy(subtitle)
        let id = try receipt.commit()
        try fm.removeItem(at:source)
        let preview = try await store.processCommitted(id,options:Options())
        XCTAssertEqual(preview.title,"旅行手记")
        XCTAssertEqual(preview.unloadedImages,4)
        XCTAssertEqual(preview.bodyResult,.partial)
        XCTAssertEqual(ReadingDocument(preview.markdown).blocks.compactMap(\.imagePath),["assets/1.png"])
        XCTAssertTrue(preview.markdown.contains("\u{60}![示例](夏%20日.png)\u{60}"))
        let saved = try await store.save(preview)
        let zip = try await store.export(saved,zipped:true)
        defer { try? fm.removeItem(at:zip.deletingLastPathComponent()) }
        let restored = Library(inbox:Inbox(root:root.at("independent")),web:web)
        let copy = try await restored.restore(zip)
        let folder = restored.saved(copy.id)
        let exported = try String(contentsOf:folder.at("article.md"),encoding:.utf8)
        XCTAssertTrue(exported.contains("![海边](assets/1.png)"))
        XCTAssertTrue(exported.contains("[配套字幕](assets/4.srt)"))
        XCTAssertEqual(try Data(contentsOf:folder.at("assets/4.srt")),subtitleBytes)
        XCTAssertTrue(exported.contains("〔附件未匹配 · 未选择〕"))
        XCTAssertTrue(exported.contains("![代码里的示例](assets/示例.png)"))
        XCTAssertTrue(exported.contains("[远程图片 · 仅链接](https://example.org/no-download.png)"))
        XCTAssertFalse(exported.contains("![仅链接]"))
        XCTAssertEqual(try Data(contentsOf:folder.at("assets/1.png")),png)
        XCTAssertEqual(try String(contentsOf:folder.at("assets/0.md"),encoding:.utf8),body)
        let requests = await web.visited
        XCTAssertTrue(requests.isEmpty)
    }

    func testOfflineMediaPreservesSourceLinksNotesAndFileIntegrity() async throws {
        let web = RecoveryWeb()
        let store = Library(inbox:inbox,web:web)
        let receipt = try inbox.start()
        receipt.input.link = "https://example.org/story"
        receipt.input.html = """
        <article><p>开场</p><a href="/a(1).png"><img alt="风景[一]" src="/a(1).png"></a>
        <p><a href="/a(1).png">网站上的图</a></p><pre>![代码](https://example.org/a(1).png)</pre></article>
        """
        try receipt.commit()
        let preview = try await store.processReceipt(receipt.input,options:Options())
        let clip = try await store.save(preview)
        let path = try XCTUnwrap(clip.pictures.first?.path)
        XCTAssertEqual(ReadingDocument(clip.markdown).blocks.compactMap(\.imagePath),[path])
        XCTAssertTrue(clip.markdown.contains("[网站上的图](https://example.org/a(1).png)"))
        XCTAssertTrue(clip.markdown.contains("![代码](https://example.org/a(1).png)"))
        try await store.updatePersonal(clip.item) { $0.notes = "更新后笔记" }
        let zip = try await store.export(clip,zipped:true)
        defer { try? fm.removeItem(at:zip.deletingLastPathComponent()) }
        let offline = RecoveryWeb(fail:true)
        let restored = Library(inbox:Inbox(root:root.at("independent")),web:offline)
        let copy = try await restored.restore(zip)
        XCTAssertEqual(copy.personal.notes,"更新后笔记")
        let report = try await restored.verifyOffline(copy.id)
        XCTAssertTrue(report.hasBody)
        XCTAssertEqual(report.files,1)
        XCTAssertEqual(report.unavailable,0)
        let file = restored.saved(copy.id).at(path)
        var data = try Data(contentsOf:file)
        XCTAssertEqual(report.bytes,Int64(data.count))
        data[data.startIndex] ^= 1
        try data.write(to:file)
        do { _ = try await restored.verifyOffline(copy.id); XCTFail("undetected same-size damage") } catch is Problem {}
        let requests = await offline.visited
        XCTAssertTrue(requests.isEmpty)
    }

    func testUnavailablePicturesExportAsLinksWithoutChangingSourceMarkdown() throws {
        var clip = Clip()
        let url = "https://example.org/img(2).png"
        let inline = "![第二张](\(url))"
        clip.assets = [Asset(role:.image,order:0,source:url,result:.skipped)]
        clip.markdown = inline + "\n\n[原图](\(url))\n\n``\(inline)``"
        let exported = try BundleIO.article(clip)
        XCTAssertTrue(exported.contains("[远程图片 · 第二张](\(url))"))
        XCTAssertTrue(exported.contains("[原图](\(url))"))
        XCTAssertTrue(exported.contains("``\(inline)``"))
        XCTAssertEqual(exported.components(separatedBy:inline).count,2)
        XCTAssertTrue(clip.markdown.hasPrefix(inline))
    }

    func testRepairRequiresExactBytesAndNeverOverwritesExistingFiles() async throws {
        let store = Library(inbox:inbox,web:RecoveryWeb())
        let receipt = try inbox.start()
        receipt.input.link = "https://example.org/gallery"
        receipt.input.html = "<article><p>两张图片</p><img src='/a.png'><img src='/b.png'></article>"
        try receipt.commit()
        let preview = try await store.processReceipt(receipt.input,options:Options())
        let clip = try await store.save(preview)
        let zip = try await store.export(clip,zipped:true)
        defer { try? fm.removeItem(at:zip.deletingLastPathComponent()) }
        let folder = store.saved(clip.id)
        let first = folder.at(try XCTUnwrap(clip.assets.first?.path))
        let last = folder.at(try XCTUnwrap(clip.assets.last?.path))
        XCTAssertNotEqual(first,last)
        let bytes = try Data(contentsOf:first)
        let article = try Data(contentsOf:folder.at("article.md"))
        let bad = root.at("wrong.zip")
        var wrong = clip
        wrong.assets[0].size = bytes.count + 1
        let clone = root.at("clone")
        try fm.copyItem(at:folder,to:clone)
        try (bytes + Data([0])).write(to:clone.at("assets").at(first.lastPathComponent))
        try BundleIO.write(wrong,files:clone,to:root.at("other"))
        try BundleIO.zip(root.at("other"),to:bad)

        try await store.updatePersonal(clip.item) { $0.notes = "保留新的笔记"; $0.starred = true }
        try fm.removeItem(at:first)
        let wrongID = try await inbox.enqueueDocument(bad)
        do { _ = try await store.repairFromSharedArchive(wrongID); XCTFail("mismatched bytes") } catch {}
        XCTAssertTrue(try inbox.load(wrongID).isSharedArchive)
        XCTAssertFalse(fm.fileExists(atPath:first.path))
        let intact = try Data(contentsOf:last)
        let damaged = Data(repeating:1,count:intact.count)
        try damaged.write(to:last)
        do { _ = try await store.restoreMissingAssets(clip.id,from:zip); XCTFail("overwrote damage") } catch {}
        XCTAssertEqual(try Data(contentsOf:last),damaged)
        XCTAssertFalse(fm.fileExists(atPath:first.path))
        try intact.write(to:last)
        let staged = try await inbox.enqueueDocument(zip)
        let count = try await Library(inbox:inbox).repairFromSharedArchive(staged)
        XCTAssertThrowsError(try inbox.load(staged))
        XCTAssertTrue(try inbox.load(wrongID).isSharedArchive)
        let again = try await store.restoreMissingAssets(clip.id,from:zip)
        XCTAssertEqual(count,1)
        XCTAssertEqual(again,0)
        let report = try await store.verifyOffline(clip.id)
        XCTAssertEqual(report.files,2)
        XCTAssertEqual(try Data(contentsOf:first),bytes)
        XCTAssertEqual(try Data(contentsOf:folder.at("article.md")),article)
        let row = try await store.entries().first
        XCTAssertEqual(row?.personal.notes,"保留新的笔记")
        XCTAssertTrue(row?.isStarred == true)
    }

    func testDirectImageUsesResponseTypeAndRespectsDownloadChoice() async throws {
        let web = RecoveryWeb()
        let store = Library(inbox:inbox,web:web)
        let address = "https://images.example.org/not-a-page.JPG?size=800"
        try inbox.enqueue(address)
        let input = try XCTUnwrap(inbox.list().first)
        var options = Options()
        options.pictures = false
        let link = try await store.processReceipt(input,options:options)
        XCTAssertEqual(link.assets.first?.result,.skipped)
        let before = await web.visited
        XCTAssertTrue(before.isEmpty)
        let preview = try await store.processReceipt(input,options:Options(),explicit:true)
        let saved = try await store.save(preview)
        XCTAssertEqual(saved.assets.first?.path,"assets/0.png")
        XCTAssertEqual(saved.original,address)
        let output = try await store.export(saved,zipped:false)
        defer { try? fm.removeItem(at:output.deletingLastPathComponent()) }
        XCTAssertTrue(try String(contentsOf:output.at("article.md"),encoding:.utf8).contains("](assets/0.png)"))
        let requests = await web.visited
        XCTAssertEqual(requests,["/not-a-page.JPG"])
    }

    func testPassiveVectorRejectsActiveContentAtDownloadAndRestore() throws {
        let start = "<svg xmlns='http://www.w3.org/2000/svg' viewBox='0 0 8 8'>"
        let shape = "<path d='M0 1 L5 4 Z' style='fill:#005599'/>"
        let svg = Data((start + shape + "</svg>").utf8)
        XCTAssertTrue(Library.isPicture(svg,"svg"))
        for item in ["<script/>","<foreignObject/>","<style/>","<image href='a.png'/>",
                     "<path onload='a()'/>","<path style='fill:url(https://example.org/o)'/>",
                     "<?xml-stylesheet href='a.css'?>","<use/>","<path d='&ref;'/>"] {
            XCTAssertFalse(Library.isPicture(Data((start + shape + item + "</svg>").utf8),"svg"))
        }
        let file = root.at("assets/0.svg")
        try file.deletingLastPathComponent().mkdir()
        try svg.write(to:file)
        var clip = Clip()
        clip.assets = [Asset(role:.image,order:0,path:"assets/0.svg",size:svg.count,type:"image/svg+xml",result:.saved)]
        try BundleIO.write(clip,files:root,to:root.at("valid"))
        let bad = Data((start + shape + "<script/></svg>").utf8)
        try bad.write(to:file)
        clip.assets[0].size = bad.count
        // An otherwise self-consistent manifest must not make active content valid.
        XCTAssertThrowsError(try BundleIO.write(clip,files:root,to:root.at("invalid")))
    }

    func testPictureRequestUsesOnlyMatchingOrigin() throws {
        let page = URL(string:original)!
        let image = URL(string:"http://image.coolapk.com/photo.jpg?size=2")!
        let request = PublicWeb.pictureRequest(image,page:page)
        XCTAssertEqual(request.url?.absoluteString,"https://image.coolapk.com/photo.jpg?size=2")
        XCTAssertEqual(request.value(forHTTPHeaderField:"Referer"),"https://www.coolapk.com/")
        XCTAssertNil(request.value(forHTTPHeaderField:"Cookie"))
        let foreign = URL(string:"https://image.coolapk.com.other.example/photo.jpg")!
        XCTAssertNil(PublicWeb.pictureRequest(foreign,page:page).value(forHTTPHeaderField:"Referer"))
        XCTAssertNil(PublicWeb.pictureRequest(image,page:URL(string:"https://example.org/feed/42")).value(forHTTPHeaderField:"Referer"))
        XCTAssertEqual(PublicWeb.pictureRequest(image,page:nil).url,image)
    }

    func testImageRepairSurvivesDeletionAndRelaunch() async throws {
        let r = try inbox.start()
        r.input.link = original
        r.input.html = "<div class='feed-message'>保留正文<img src='/broken.png'></div>"
        let f = root.at("截图.png")
        try Data([1,2,3]).write(to:f)
        try r.copy(f)
        try r.commit()
        let first = Library(inbox:inbox,web:RecoveryWeb(fail:true))
        var c = try await first.prepare(r.input)
        c.personal.notes = "我的笔记"
        c.correction = "我的补充"
        XCTAssertEqual(c.failedPictures.count,1)
        XCTAssertNotNil(c.assets[0].failure)
        let task = try await first.enqueueRepair(c,kind:.images)
        try await first.discard(c.id)
        let job = try XCTUnwrap(inbox.list().first)
        XCTAssertEqual(job.id,task)
        let web = RecoveryWeb()
        let second = Library(inbox:inbox,web:web)
        let result = try await second.prepare(job)
        let requested = await web.visited
        XCTAssertEqual(requested,["/broken.png"])
        XCTAssertEqual(result.personal.notes,c.personal.notes)
        XCTAssertEqual(result.correction,c.correction)
        XCTAssertEqual(result.item,c.item)
        XCTAssertEqual(result.assets.map(\.id),c.assets.map(\.id))
        XCTAssertEqual(result.assets.map(\.result),[.saved,.saved])
        XCTAssertTrue(result.markdown.contains("](assets/0.png)"))
        XCTAssertEqual(try Data(contentsOf:second.draft(task).at("assets/1.png")),Data([1,2,3]))
        XCTAssertNil(result.assets.first?.failure)
        let saved = try await second.save(result)
        let restored = try BundleIO.check(second.saved(saved.id))
        XCTAssertEqual(restored.assets.map(\.id),result.assets.map(\.id))
    }

    func testCommentRepairAndInterruptedRetry() async throws {
        let receipt = try inbox.start()
        receipt.input.link = original
        receipt.input.html = """
        <div class='feed-message'>旧正文</div>
        <div class='reply-item' data-id='one'><span class='reply-content'>原评论</span></div>
        """
        try receipt.commit()
        var options = Options()
        options.mode = .visible
        let store = Library(inbox:inbox)
        let old = try await store.prepare(receipt.input,options:options)
        let saved = try await store.save(old)
        try await store.enqueueRepair(saved,kind:.comments)
        let input = try XCTUnwrap(inbox.list().first)
        let failure = try await Library(inbox:inbox,web:RecoveryWeb(fail:true)).prepare(input,options:options)
        XCTAssertEqual(failure.comments.map(\.id),["one"])
        XCTAssertTrue(failure.warnings.contains { $0.contains("评论补采失败") })
        let web = RecoveryWeb("""
        <div class='feed-message'>不要替换正文<img src='/unrelated.jpg'></div>
        <div class='reply-item' data-id='one' data-likes='3'><p class='reply-content'>修改后的评论</p></div>
        <div class='reply-item' data-reply-id='two' data-reply-to='one'><p class='reply-content'>新回复</p></div>
        <div class='reply-item' data-reply-id='two'><p class='reply-content'>重复</p></div>
        """)
        let next = Library(inbox:inbox,web:web)
        let repaired = try await next.prepare(input,options:options)
        XCTAssertEqual(repaired.markdown,"旧正文")
        XCTAssertEqual(repaired.comments.map(\.content),["原评论","新回复"])
        XCTAssertEqual(repaired.comments[0].likes,3)
        XCTAssertEqual(repaired.comments.last?.parent,"one")
        XCTAssertEqual(repaired.coverage.fetched,2)
        let requests = await web.visited
        XCTAssertEqual(requests,["/feed/42"])
        let update = try await next.save(repaired)
        XCTAssertEqual(update.item,saved.item)
        XCTAssertNotEqual(update.id,saved.id)
        XCTAssertEqual(try BundleIO.check(next.saved(saved.id)).comments.count,1)
        XCTAssertEqual(try BundleIO.check(next.saved(update.id)).comments.count,2)
    }

    func testMobileNoteAndReplyBoundaries() async throws {
        let url = URL(string:"https://www.xiaohongshu.com/discovery/item/abc?xsec_token=excluded")!
        let html = """
        <div class="note-view-container">
          <div class="author-container"><span class="author-username">作者</span></div>
          <div class="content-container"><h1 class="title">标题</h1><div class="author-desc-content">已加载段落</div></div>
          <div class="image-gallery-container"><img class="live-img" src="/one.jpg"></div>
        </div>
        <script>window.__SETUP_SERVER_STATE__={"LAUNCHER_SSR_STORE_PAGE_DATA":{
        "noteData":{"noteId":"abc","title":"完整标题","desc":"完整正文","user":{"userId":"xyz","nickName":"作者"},
        "time":1796640218000,"lastUpdateTime":1796640219000,"imageList":[{"url":"/one.jpg","stream":"excluded"},{"url":"/two.jpg"}]},
        "commentData":{"commentCount":148,"hasMore":true,"cursor":"excluded","comments":[
        {"id":"p","noteId":"abc","status":0,"user":{"nickname":"甲"},"content":"原评论","subCommentCount":4,"subComments":[
        {"id":"s","noteId":"abc","status":0,"content":"一楼"},
        {"id":"t","noteId":"abc","status":0,"content":"二楼","targetComment":{"id":"s"}}]},
        {"id":"unrelated","noteId":"def","status":0,"content":"别处"},
        {"id":"inactive","noteId":"abc","status":4,"content":"其他状态"}]}}};</script>
        """
        func read(_ source: String, mode: CommentMode, limit:Int = 10) async throws -> Clip {
            try await PageAdapter.forURL(url).parse(html:source,url:url,original:"https://xhslink.com/o/sample",mode:mode,limit:limit)
        }
        let c = try await read(html,mode:.first)
        XCTAssertEqual(c.markdown,"完整正文")
        XCTAssertEqual(c.comments.map(\.id),["p","s","t"])
        XCTAssertEqual(c.commentRows.map(\.depth),[0,1,2])
        XCTAssertEqual(c.comments.last?.parent,"s")
        XCTAssertEqual(c.coverage.total,148)
        XCTAssertEqual(c.published?.timeIntervalSince1970,1796640218)
        XCTAssertEqual(c.modified?.timeIntervalSince1970,1796640219)
        XCTAssertEqual(c.assets.map(\.role),[.image,.image])
        XCTAssertFalse(String(decoding:try JSONEncoder().encode(c),as:UTF8.self).contains("excluded"))
        let variants = html.replacingOccurrences(of:#""url":"/one.jpg","stream":"excluded""#,with:
            #""url":"/one.jpg","width":800,"infoList":[{"url":"https://images.example.org/high.jpg?size=1600","width":1600},{"url":"file:///bad.jpg","width":2000}]"#)
        let normal = try await read(variants,mode:.none)
        XCTAssertTrue(normal.assets.first?.source?.hasSuffix("/one.jpg") == true)
        var adapter = PageAdapter.forURL(url)
        adapter.largeRedImages = true
        let large = try await adapter.parse(html:variants,url:url,original:url.absoluteString,mode:.none,limit:10)
        XCTAssertEqual(large.assets.first?.source,"https://images.example.org/high.jpg?size=1600")
        XCTAssertEqual(large.assets.last?.source,normal.assets.last?.source)
        XCTAssertEqual(large.assets.map(\.role),[.image,.image])
        let limited = try await read(html,mode:.first,limit:2)
        XCTAssertEqual(limited.comments.count,2)
        let visible = try await read(html,mode:.visible)
        XCTAssertTrue(visible.comments.isEmpty)
        let dom = try await read(html.components(separatedBy:"<script>")[0],mode:.visible)
        XCTAssertEqual(dom.markdown,"已加载段落")
        XCTAssertEqual(dom.author,"作者")
        XCTAssertEqual(dom.pictures.count,1)
        let mismatch = try await read(html.replacingOccurrences(of:"\"noteId\":\"abc\"",with:"\"noteId\":\"xyz\""),mode:.first)
        XCTAssertEqual(mismatch.markdown,"已加载段落")
        XCTAssertTrue(mismatch.comments.isEmpty)
    }

    func testLoadedHeyBoxAndWrongDestination() async throws {
        let source = URL(string:"https://www.xiaoheihe.cn/bbs/post_share?link_id=123")!
        var old = Clip()
        old.platform = "小黑盒"
        old.original = "https://api.xiaoheihe.cn/v3/bbs/app/api/web/share?link_id=123"
        old.sourceID = "123"
        let html = """
        <div class="bbs-link">
          <div class="bbs-link-section-title-text">评测</div>
          <span class="bbs-link-section-author-name">作者</span>
          <div class="bbs-link-section-author-row2">2026-06-07 08:09</div>
          <div class="bbs-link-article-content"><div class="hb-article"><h2>章节</h2><p>正文</p></div></div>
        </div>
        <div class="section-comments"><div class="nav-title">评论（12）</div>
          <div class="comment-item" data-id="c">
            <div class="inner-section-2">主楼</div>
            <div class="inner-section-4"><div class="sub-comment-item" data-reply-id="d">
              <span class="sub-user">乙</span><span class="content">回复</span></div></div>
          </div>
        </div>
        <div class="related-recommend-card"><div class="hb-article">无关推荐</div></div>
        """
        let page = RenderedPage(url:source,html:html,selection:"选区")
        let library = Library(inbox:inbox)
        try await library.enqueuePage(page,for:old)
        var options = Options()
        options.mode = .visible
        let result = try await library.prepare(inbox.list()[0],options:options)
        XCTAssertEqual(result.title,"评测")
        XCTAssertEqual(result.author,"作者")
        XCTAssertEqual(result.selection,"选区")
        XCTAssertTrue(result.markdown.contains("## 章节"))
        XCTAssertFalse(result.markdown.contains("推荐"))
        XCTAssertEqual(result.comments.map(\.content),["主楼","回复"])
        XCTAssertEqual(result.comments.last?.parent,"c")
        XCTAssertEqual(result.coverage.total,12)
        XCTAssertEqual(result.provenance,"用户确认的已加载网页")
        old.sourceID = "456"
        XCTAssertThrowsError(try page.validate(for:old))
        let cycle = Comments.merging([],with:[Comment(id:"a",parent:"b",content:"1"),Comment(id:"b",parent:"a",content:"2")])
        XCTAssertTrue(cycle.detached)
        XCTAssertNil(cycle.items.last?.parent)
    }
}
