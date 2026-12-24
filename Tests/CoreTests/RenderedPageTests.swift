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
        for id in ["104629720", "7b35719116f7", "65ea71f5262c","981772cbd935","1c6072b69a17"] {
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

                guard let page = try? await browser.snapshot() else { continue }
                length = page.html.utf8.count
                article = page.html.contains("bbs-link-article-content") || page.html.contains("hb-article") || page.html.contains("image-text__content")
                unavailable = page.html.contains("post-unavailable")
                if unavailable { break }
                guard article else { continue }
                // Exercise public lazy loading just as a reader scrolling through the post would.
                for step in 0...6 {
                    _ = try? await browser.view.evaluateJavaScript("window.scrollTo(0, document.body.scrollHeight * \(step) / 6)")
                    try await Task.sleep(for:.milliseconds(350))
                }
                guard let loaded = try? await browser.snapshot() else { continue }
                // Report only presence/shape of the fields needed for compatibility checks.
                let diagnostics = #"""
                (() => {
                  const list = q => Array.from(document.querySelectorAll(q))
                  const attrs = q => [...new Set(list(q).flatMap(n => n.getAttributeNames())
                      .filter(k => /^(id|datetime|title|data-(?:[a-z]+-)?(?:id|src|time|url))$/.test(k)))].join(",")
                  const date = document.querySelector(".link-section-user .link-data__time")
                  const fmt = (date?.innerText||"").trim().replace(/[0-9]/g,"#").replace(/[^#.:/ -]/g,"_").slice(0,24)
                  const inline = list(".hb-article img").filter(img => !img.closest(".com-game-card,.link-section-tags,.com-card-placeholder"))
                  const visible = inline.filter(img => img.getClientRects().length > 0)
                  return ["inline",inline.length,"visible",visible.length,"unique",new Set(visible.map(img=>img.currentSrc||img.src)).size,
                    "time",fmt,attrs(".link-data__time"),"commentAttrs",attrs(".link-comment__comment-item,.comment-children-item"),
                    "lazy",list(".img-placeholder").length,attrs(".img-placeholder"),"loaded",list(".hb-article img").length,
                    "gallery",list(".header-image__item-image img").length].join(" ")
                })()
                """#
                if let hints = try? await browser.view.evaluateJavaScript(diagnostics) as? String {
                    print("HeyBox fields",id,hints)
                }
                received = try? await library.enqueuePage(loaded,for:source)
                if received != nil { break }
            }
            print("HeyBox DOM",id,"bytes",length,"article",article,"unavailable",unavailable)
            guard let received, let input = try inbox.list().first(where:{ $0.id == received }) else { continue }
            var options = Options()
            options.pictures = true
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
            XCTAssertTrue(restored.author == c.author && restored.publishedText == c.publishedText)
            XCTAssertTrue(restored.modifiedText == c.modifiedText && restored.profile == c.profile)
            XCTAssertTrue(restored.comments.map(\.parent) == c.comments.map(\.parent))
            XCTAssertTrue(restored.comments.map(\.content) == c.comments.map(\.content))
            XCTAssertTrue(restored.assets.map(\.path) == c.assets.map(\.path))
            let checked = try BundleIO.check(other.saved(restored.id))
            for file in checked.pictures where file.result == .saved {
                let path = try XCTUnwrap(file.path)
                let data = try Data(contentsOf:other.saved(restored.id).at(path))
                XCTAssertTrue(Library.isPicture(data,(path as NSString).pathExtension))
            }
            let savedRoles = c.pictures.filter { $0.result == .saved }.map { $0.role.rawValue }
            let missing = c.failedPictures.map { $0.role.rawValue }
            print("HeyBox ZIP",id,c.bodyResult.rawValue,"chars",c.markdown.count,"author",c.author != nil,
                  "profile",c.profile != nil,"time",c.publishedText != nil,"parsed",c.published != nil,
                  "edit",c.modifiedText != nil,"pictures",c.pictures.count,"saved",savedRoles,"failed",missing,
                  "comments",c.comments.count,"replies",c.comments.filter { $0.parent != nil }.count,
                  "displayed",c.coverage.total ?? -1)
            verified += 1
        }
        if verified == 0 { throw XCTSkip("公开页面未提供可核实的小黑盒正文，仍待授权页面验收") }
    }
}
#endif
