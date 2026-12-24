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
        let original = ["104629720", "7b35719116f7", "65ea71f5262c","981772cbd935","1c6072b69a17"]
        let additional = ["869072aeae04","7218728742c8","9ed3728e0ba2"]
        for id in original + additional {
            var source = Clip()
            source.original = "https://www.xiaoheihe.cn/bbs/post_share?link_id=" + id
            source.sourceID = id
            source.platform = "小黑盒"
            let browser = try await PostBrowser(clip:source,scriptURL:script)
            defer { browser.stop() }
            let received:UUID
            do {
                let loaded = try await browser.articleSnapshot()
                let metrics = browser.diagnostics
                print("HeyBox DOM",id,"bytes",loaded.html.utf8.count,"samples",metrics.samples,
                      "reloads",metrics.reloads,"initial",metrics.initialIssue?.rawValue ?? "-")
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
                received = try await library.enqueuePage(loaded,for:source)
            } catch let issue as PostFailure {
                let metrics = browser.diagnostics
                print("HeyBox DOM",id,"stopped",issue.rawValue,"samples",metrics.samples,
                      "reloads",metrics.reloads,"initial",metrics.initialIssue?.rawValue ?? "-","code",browser.navigationCode ?? 0)
                continue
            }
            let input = try XCTUnwrap(inbox.list().first(where:{ $0.id == received }))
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

    @MainActor func testPublicReplyPages() async throws {
        guard ProcessInfo.processInfo.environment["CLIPFLOW_WEBKIT_LIVE"] == "1" else {
            throw XCTSkip("公开评论页面复测未开启")
        }
        _ = NSApplication.shared
        let script = URL(fileURLWithPath:#filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().appendingPathComponent("Share/Preprocess.js")
        let links = ["https://www.coolapk.com/feed/75606989","https://www.coolapk.com/feed/60219117",
                     "https://www.coolapk.com/feed/65399983","https://xhslink.com/o/3XsMXiGpArk"]
        var inspected = 0, distinctCount = 0, nextEvidence = 0
        for (index,raw) in links.enumerated() {
            var clip = Clip()
            let url = try XCTUnwrap(URL(string:raw))
            let site = PageAdapter.forURL(url)
            clip.original = raw
            clip.platform = site.name
            clip.sourceID = site.contentID(url)
            let browser = try await PostBrowser(clip:clip,scriptURL:script)
            defer { browser.stop() }
            var unique = Set<String>(), sizes = [Int]()
            var hasNext = false, total = -1, identified = false
            var issue = "-"
            for step in 0..<3 {
                try await Task.sleep(for:.seconds(4))
                do {
                    let page = try await browser.snapshot()
                    let c = try await site.parse(html:page.html,url:page.url,original:raw,mode:.visible,limit:100)
                    if let id = c.sourceID {
                        if let expected = clip.sourceID, expected != id { throw PostFailure.wrongPost }
                        clip.sourceID = id
                    }
                    identified = identified || c.bodyResult == .saved
                    total = c.coverage.total ?? total
                    let slice = try site.commentSlice(page,source:c.canonical,links:true)
                    sizes.append(slice.items.count)
                    unique.formUnion(slice.items.map(\.id))
                    hasNext = hasNext || slice.next != nil
                    if step < 2 {
                        _ = try? await browser.view.evaluateJavaScript("window.scrollTo(0,document.body.scrollHeight)")
                    }
                } catch let failure as PostFailure {
                    issue = failure.rawValue
                    if !failure.retryable { break }
                } catch { issue = "unavailable"; break }
            }
            if !sizes.isEmpty { inspected += 1 }
            if !unique.isEmpty { distinctCount += 1 }
            if hasNext { nextEvidence += 1 }
            print("Public replies",index,"body",identified,"total",total,"screens",sizes,"distinct",unique.count,"next",hasNext,
                  "issue",issue,"code",browser.navigationCode ?? 0)
            // The ordinary URL import uses a separate transport. Keep evidence
            // from its page and continuation strictly separate from WebKit.
            do {
                let fetch = try await PublicWeb().get(url,image:false)
                guard let html = String(data:fetch.data,encoding:.utf8) else { continue }
                var options = Options()
                options.mode = .first
                options.pictures = false
                let temporary = FileManager.default.temporaryDirectory.at(UUID().uuidString)
                defer { try? FileManager.default.removeItem(at:temporary) }
                let library = Library(inbox:Inbox(root:temporary))
                let page = RenderedPage(url:fetch.finalURL,html:html,selection:nil)
                let saved = try await library.parsePage(page,original:raw,options:options,network:true)
                if let expected = clip.sourceID { XCTAssertTrue(saved.sourceID == expected) }
                print("Public HTTP",index,"body",saved.bodyResult.rawValue,"total",saved.coverage.total ?? -1,
                      "comments",saved.comments.count,"requests",saved.coverage.requests,"next",saved.canContinueComments)
            } catch {
                print("Public HTTP",index,"unavailable", (error as NSError).code)
            }
        }
        print("Public replies summary pages",inspected,"with comments",distinctCount,"with next links",nextEvidence)
        if distinctCount == 0 {
            throw XCTSkip("没有可核验的公开 WebKit 评论，本轮未能验证真实翻页。")
        }
    }
}
#endif
