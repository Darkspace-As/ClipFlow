#if os(macOS)
import AppKit
import XCTest
import WebKit
import Intake
@testable import ClipCore

/// Opt-in, fixed public pages only. Do not print page text, URLs or account data.
final class RenderedPageTests: XCTestCase {
    @MainActor func testPublicHeyBox() async throws {
        guard ProcessInfo.processInfo.environment["CLIPFLOW_WEBKIT_LIVE"] == "1" else {
            throw XCTSkip("仅在明确启用小黑盒公开页面测试时联网")
        }
        _ = NSApplication.shared
        let script = URL(fileURLWithPath:#filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().appendingPathComponent("Share/Preprocess.js")
        let directory = FileManager.default.temporaryDirectory.at(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at:directory) }
        let inbox = Inbox(root:directory)
        let library = Library(inbox:inbox)
        var verified = 0
        for id in ["104629720", "7b35719116f7", "65ea71f5262c"] {
            var source = Clip()
            source.original = "https://www.xiaoheihe.cn/bbs/post_share?link_id=" + id
            source.sourceID = id
            source.platform = "小黑盒"
            let browser = try await PostBrowser(clip:source,scriptURL:script)
            defer { browser.view.stopLoading() }
            var received: UUID?
            var length = 0, article = false, unavailable = false
            for _ in 0..<10 {
                try await Task.sleep(for:.seconds(2))
                if browser.view.isLoading { continue }
                guard let page = try? await browser.snapshot() else { continue }
                length = page.html.utf8.count
                article = page.html.contains("bbs-link-article-content") || page.html.contains("hb-article")
                unavailable = page.html.contains("post-unavailable")
                if unavailable { break }
                guard article else { continue }
                received = try? await library.enqueuePage(page,for:source)
                if received != nil { break }
            }
            print("HeyBox DOM bytes",length,"article",article,"unavailable",unavailable)
            guard let received, let input = try inbox.list().first(where:{ $0.id == received }) else { continue }
            var options = Options()
            options.pictures = false
            options.mode = .visible
            let c = try await library.prepare(input,options:options)
            XCTAssertEqual(c.sourceID,id)
            XCTAssertFalse(c.markdown.isEmpty)
            let saved = try await library.save(c)
            let zip = try await library.export(saved,zipped:true)
            defer { try? FileManager.default.removeItem(at:zip.deletingLastPathComponent()) }
            let other = Library(inbox:Inbox(root:directory.at(UUID().uuidString)))
            let restored = try await other.restore(zip)
            XCTAssertTrue(restored.markdown == c.markdown && restored.sourceID == id)
            print("HeyBox ZIP",c.bodyResult.rawValue,"chars",c.markdown.count,"author",c.author != nil,
                  "time",c.publishedText != nil,"pictures",c.pictures.count,"comments",c.comments.count)
            verified += 1
        }
        if verified == 0 { throw XCTSkip("公开页面未提供可核实的小黑盒正文，仍待授权页面验收") }
    }
}
#endif
