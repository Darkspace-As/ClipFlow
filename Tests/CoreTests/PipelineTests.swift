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
