import Foundation
import XCTest
import Intake
import ZIPFoundation
@testable import ClipCore

final class PipelineTests: XCTestCase {
    let base = FileManager.default.temporaryDirectory.at(UUID().uuidString)
    var inbox: Inbox { Inbox(root:base) }
    override func tearDownWithError() throws { if fm.fileExists(atPath:base.path) { try fm.removeItem(at:base) } }

    func testRealArticle() async throws {
        guard ProcessInfo.processInfo.environment["CLIPFLOW_LIVE"] == "1" else { throw XCTSkip("需显式启用外网") }
        let source = "https://www.w3.org/Provider/Style/URI.html"
        try inbox.enqueue(source)
        let input = try XCTUnwrap(inbox.list().first)
        let clip = try await Library(inbox:inbox).prepare(input)
        print("W3C",clip.title,clip.markdown.count,clip.summary,clip.warnings)
        XCTAssertTrue(clip.title.contains("Cool URIs"))
        XCTAssertGreaterThan(clip.markdown.count,5000)
        XCTAssertTrue(clip.assets.contains { $0.path != nil })
        try await roundTrip(clip)
    }

    func roundTrip(_ clip:Clip) async throws {
        let restarted = Library(inbox:Inbox(root:base))
        let ready = try await restarted.preview(clip.id)
        XCTAssertEqual(ready?.id,clip.id)
        try await restarted.save(clip)
        let after = Library(inbox:inbox)
        let stored = try await after.entries()
        XCTAssertEqual(stored.first?.markdown,clip.markdown)
        XCTAssertTrue(try inbox.list().isEmpty)
        for zip in [false,true] {
            let url = try await after.export(clip,zipped:zip)
            defer { try? fm.removeItem(at:url.deletingLastPathComponent()) }
            let other = Library(inbox:Inbox(root:base.at(UUID().uuidString)))
            let recovered = try await other.restore(url)
            XCTAssertEqual(recovered.markdown,clip.markdown)
            XCTAssertEqual(recovered.assets.map(\.id),clip.assets.map(\.id))
            XCTAssertEqual(recovered.comments.map(\.parent),clip.comments.map(\.parent))
            _ = try await other.restore(url)
            _ = try BundleIO.check(other.saved(clip.id))
        }
    }

    func testDocumentLaunchStagesBeforeRestoreAndSurvivesSourceRemoval() async throws {
        try base.mkdir()
        let doc = base.at("外部文档.md")
        let content = "# 断网阅读\n\n来自文件的正文。保留 https://example.org/quote 作为文字。"
        try Data(content.utf8).write(to:doc)
        let id = try await inbox.enqueueDocument(doc,destination:"本地资料")
        XCTAssertEqual(try String(contentsOf:doc,encoding:.utf8),content)
        try fm.removeItem(at:doc)
        let store = Library(inbox:inbox)
        let preview = try await store.processCommitted(id,options:Options())
        XCTAssertNil(preview.original)
        XCTAssertEqual(preview.title,"断网阅读")
        XCTAssertEqual(preview.personal.collection,"本地资料")
        let saved = try await store.save(preview)
        let zip = try await store.export(saved,zipped:true)
        defer { try? fm.removeItem(at:zip.deletingLastPathComponent()) }
        let destination = Inbox(root:base.at("空白资料区"))
        for invalid in [URL(string:"https://example.org/remote.zip")!,base.at("未知格式.exe")] {
            do { try await destination.enqueueDocument(invalid); XCTFail("unexpected document") }
            catch is Problem {}
        }
        let staged = try await destination.enqueueDocument(zip)
        try fm.removeItem(at:zip)
        let relaunched = Library(inbox:destination)
        let before = try await relaunched.readableEntries()
        XCTAssertTrue(before.clips.isEmpty)
        let queue = try await relaunched.captureQueue(summariesOnly:true)
        XCTAssertEqual(queue.inputs.map(\.id),[staged])
        XCTAssertTrue(queue.inputs[0].isSharedArchive)
        XCTAssertEqual(queue.inputs[0].fileNames?["0.zip"],zip.lastPathComponent)
        let report = try await relaunched.restoreSharedArchive(staged)
        XCTAssertEqual(report.added,1)
        let reopened = try await Library(inbox:destination).entries()
        XCTAssertEqual(reopened.first?.markdown,saved.markdown)
        XCTAssertTrue(try destination.list().isEmpty)
    }

    func testQueueSummaryReloadsOriginalSafariPayload() async throws {
        let delivery = try inbox.start()
        delivery.input.link = "https://example.org/saved"
        delivery.input.text = String(repeating:"分享文字",count:2048)
        delivery.input.html = "<html><head><title>收件完整性</title></head><body><article><p>" +
            String(repeating:"断网后仍能查看本次分享的网页。",count:256) + "原文末尾标记</p></article></body></html>"
        delivery.input.selection = "页面选区"
        try delivery.commit()
        let store = Library(inbox:inbox)
        let snapshot = try await store.captureQueue(summariesOnly:true)
        let row = try XCTUnwrap(snapshot.inputs.first)
        XCTAssertNil(row.html)
        XCTAssertNil(row.selection)
        XCTAssertEqual(row.text.count,240)
        let parsed = try await store.processCommitted(row.id,options:Options())
        XCTAssertTrue(parsed.markdown.contains("原文末尾标记"))
        XCTAssertEqual(parsed.selection,delivery.input.selection)
        XCTAssertEqual(try inbox.load(row.id).text,delivery.input.text)
        try await roundTrip(parsed)
    }

    func testActiveInboxOnlySeesNewPublishedReceipts() async throws {
        let first = try inbox.enqueue("第一条")
        let delivery = try inbox.start()
        delivery.input.link = "https://example.org/one"
        delivery.input.extensionBuild = "2"
        let store = Library(inbox:inbox)
        let staging = try await store.captureQueue(excluding:[first])
        XCTAssertTrue(staging.inputs.isEmpty)
        try delivery.commit(additionalLinks:["https://example.org/two"])
        let delta = try await store.captureQueue(excluding:[first])
        XCTAssertEqual(delta.inputs.map(\.extensionBuild),["2","2"])
        let next = try await store.captureQueue(excluding:Set(delta.inputs.map(\.id) + [first]))
        XCTAssertTrue(next.inputs.isEmpty)
        XCTAssertEqual(try inbox.list().count,3)
    }

    func testBatchPublicationAndRecovery() async throws {
        let receipt = try inbox.start()
        receipt.input.link = "https://example.org/first"
        receipt.input.sourceOnly = true
        receipt.input.destination = "稍后读"
        XCTAssertThrowsError(try receipt.commit(additionalLinks:["file:///tmp/demo"]))
        XCTAssertTrue(try inbox.list().isEmpty)
        let id = try receipt.commit(additionalLinks:["https://example.org/second","https://example.org/second"])
        let batch = inbox.pending.at(".ready-" + id.uuidString)
        let damaged = inbox.pending.at(".ready-" + UUID().uuidString)
        try damaged.mkdir()
        try Data().write(to:damaged.at("not-an-input"))
        // Simulate interruption after the first move and before the second.
        try fm.moveItem(at:batch.at(id.uuidString),to:inbox.folder(id))
        let restarted = Library(inbox:inbox)
        let state = try await restarted.captureQueue()
        XCTAssertEqual(state.inputs.compactMap(\.link),["https://example.org/first","https://example.org/second"])
        XCTAssertTrue(state.inputs.allSatisfy { $0.destination == "稍后读" && $0.sourceOnly == true })
        XCTAssertTrue(state.pendingDelivery)
        XCTAssertTrue(fm.fileExists(atPath:damaged.path))
        try fm.removeItem(at:damaged)
        XCTAssertEqual(try inbox.list().count,2)
        try "中断".persist(to:inbox.folder(id).at("interrupted.json"))
        let broken = try inbox.enqueue("受损收件")
        try Data().write(to:inbox.folder(broken).at("input.json"))
        let after = try await restarted.captureQueue()
        XCTAssertEqual(after.failures[id],"中断")
        XCTAssertEqual(after.unreadable,[broken])
        let ready = try await restarted.processReceipt(state.inputs[0],options:Options())
        XCTAssertEqual(ready.localContentLabel,"仅链接")
        let preview = try await Library(inbox:inbox).captureQueue()
        XCTAssertNil(preview.failures[id])
        XCTAssertNotNil(preview.previews[id])
        try await restarted.save(ready)
        let bad = restarted.saved(UUID())
        try bad.mkdir()
        let readable = try await restarted.readableEntries()
        XCTAssertEqual(readable.clips.map(\.id),[id])
        XCTAssertEqual(readable.unreadable.count,1)
        do { _ = try await restarted.entries(); XCTFail("incomplete backup view") } catch {}
        XCTAssertTrue(fm.fileExists(atPath:bad.path))
    }

    func testShortcutBatchDoesNotPublishAValidPrefix() throws {
        let links = (1...501).map { "https://example.org/\($0)" }
        XCTAssertThrowsError(try inbox.enqueueShareText(links.joined(separator:"\n")))
        XCTAssertTrue(try inbox.list().isEmpty)
        try inbox.enqueueShareText([links[0],links[1],links[0]].joined(separator:" "))
        XCTAssertEqual(try inbox.list().compactMap(\.link),Array(links.prefix(2)))
    }

    func testFileProviderTransfer() async throws {
        let receipt = try inbox.start()
        let plan = try receipt.nextCopy()
        let temp = base.at("provider")
        let data = Data("contents".utf8)
        try data.write(to:temp)
        let file = try await Task.detached {
            let attachment = try plan.copy(temp,fallback:"TXT")
            try FileManager.default.removeItem(at:temp)
            return attachment
        }.value
        XCTAssertFalse(fm.fileExists(atPath:temp.path))
        receipt.input.text = "附件"
        XCTAssertThrowsError(try receipt.commit())
        XCTAssertTrue(try inbox.list().isEmpty)
        let other = try inbox.start()
        XCTAssertThrowsError(try other.accept(file))
        try receipt.accept(file)
        XCTAssertThrowsError(try receipt.accept(file))
        let id = try receipt.commit()
        XCTAssertThrowsError(try receipt.nextCopy())
        XCTAssertEqual(try Data(contentsOf:inbox.folder(id).at("0.txt")),data)
        XCTAssertEqual(try inbox.list().first?.files,["0.txt"])
    }

    func testReceiptsAndImages() async throws {
        let png = Data(base64Encoded:"iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII=")!
        let receipt = try inbox.start()
        let file = base.at("🍎相同.png")
        try png.write(to:file)
        try receipt.copy(file)
        try receipt.copy(file)
        try fm.removeItem(at:file)
        XCTAssertTrue(try inbox.list().isEmpty)
        receipt.input.screenshots = true
        try receipt.commit()
        let input = try XCTUnwrap(inbox.list().first)
        let clip = try await Library(inbox:inbox).prepare(input) { _ in "测试识别" }
        XCTAssertEqual(clip.assets.map(\.order),[0,1])
        XCTAssertEqual(clip.assets.last?.role,.screenshot)
        XCTAssertTrue(clip.ocr.contains("测试识别"))
        try await roundTrip(clip)
    }
    func testDOM() async throws {
        let r = try inbox.start()
        r.input.link = "https://www.xiaohongshu.com/explore/abcd?foo=1"
        r.input.html = """
        <meta name='author' content='甲'><title>标题</title><div id='detail-desc'><h2>摘录</h2>
        <blockquote>引用</blockquote><pre>let x = 3</pre><ul><li>🍎</li></ul>
        <table><tr><th>标题</th></tr><tr><td>值</td></tr></table><script>alert(1)</script></div>
        <div data-comment-id='1'><span class='content'>第一条</span></div>
        <div data-comment-id='2' data-parent-id='1'><span class='content'>回复</span></div>
        """
        try r.commit()
        var options = Options()
        options.mode = .visible
        let clip = try await Library(inbox:inbox).prepare(r.input,options:options)
        XCTAssertNil(clip.published)
        XCTAssertEqual(clip.sourceID,"abcd")
        XCTAssertEqual(clip.author,"甲")
        XCTAssertEqual(clip.comments.last?.parent,"1")
        XCTAssertEqual(clip.results["comments"],.partial)
        XCTAssertFalse(clip.markdown.contains("alert"))
        for part in ["## 摘录","> 引用","~~~","- 🍎","| 值 |"] { XCTAssertTrue(clip.markdown.contains(part)) }
        try await roundTrip(clip)
    }

    func testValidation() throws {
        let a = base.at("a")
        var c = Clip()
        c.title = "归档"
        try BundleIO.write(c,files:base,to:a)
        try Data("tamper".utf8).write(to:a.at("article.md"))
        XCTAssertThrowsError(try BundleIO.check(a))
        let path = base.at("attack.zip")
        do {
            let archive = try Archive(url:path,accessMode:.create)
            try archive.addEntry(with:"../out.txt",fileURL:a.at("article.md"))
        }
        XCTAssertThrowsError(try BundleIO.unpack(path,to:base.at("unpacked")))
        XCTAssertFalse(fm.fileExists(atPath:base.at("out.txt").path))
        c.markdown = "`![代码](assets/mock.png)` [缺少的[原件]](assets/missing.pdf)"
        XCTAssertThrowsError(try BundleIO.validate(c))
        c.markdown = "`未配对符号 ![越界](assets/../1.png)"
        XCTAssertThrowsError(try BundleIO.validate(c))
        c.markdown = ""
        c.assets = [Asset(role:.image,order:0,path:"assets/../1.png",size:2,result:.saved)]
        XCTAssertThrowsError(try BundleIO.validate(c))
    }

    func testBudget() async {
        let (comments,log) = await Comments.collect(mode:.authorized,limit:10,budget:4) { _ in
            CommentPage(items:[Comment(id:"1",content:"A")],next:"same",total:120)
        }
        XCTAssertEqual(comments.count,1)
        XCTAssertEqual(log.requests,2)
        XCTAssertEqual(log.stop,"游标重复")
    }
}
