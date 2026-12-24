import XCTest
import Intake
@testable import ClipCore

final class RebuildTests:XCTestCase {
    let path = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    override func tearDown() { try? FileManager.default.removeItem(at:path) }
    private func preview(_ library:Library, sourceOnly:Bool = false, selected:String? = nil) async throws -> Clip {
        let receipt = try library.inbox.start()
        receipt.input.link = "https://example.org/manual"
        receipt.input.selection = selected
        receipt.input.sourceOnly = sourceOnly
        receipt.input.html = "<article><h1>原标题</h1><p>" + String(repeating:"完整内容",count:130) + "尾部校验</p></article>"
        try receipt.commit()
        let resumed = try XCTUnwrap(library.inbox.list().first(where:{ $0.id == receipt.input.id }))
        return try await library.prepare(resumed)
    }

    func testExistingSidecarDatesAndEditProtection() async throws {
        let library = Library(inbox:Inbox(root:path))
        var v1 = Clip()
        v1.captured = Date(timeIntervalSince1970:1_000_000)
        v1.markdown = "早期内容"
        v1.original = "https://example.org/manual"
        v1.platform = (try await preview(library)).platform
        v1.bodyResult = .saved
        let root = library.saved(v1.id)
        try BundleIO.write(v1,files:path,to:root)
        let manifestPath = root.at("manifest.json")
        var legacy = try manifestPath.read(Manifest.self)
        legacy.files.removeAll { $0.path == "personal.md" }
        legacy.version = 1
        try FileManager.default.removeItem(at:root.at("personal.md"))
        try Data("# 标题\n\n早期内容".utf8).write(to:root.at("article.md"))
        legacy.files = try legacy.files.map { try Record($0.path,in:root) }
        try legacy.persist(to:manifestPath)
        XCTAssertEqual(try BundleIO.check(root).markdown,v1.markdown)
        let meta = root.appendingPathComponent("metadata.json")
        let original = try Data(contentsOf:meta)
        let old = Data(#"{"notes":"个人笔记","highlights":"摘录","tags":"历史/摘录","collection":"书架/上层"}"#.utf8)
        let folder = path.appendingPathComponent("Personal")
        try FileManager.default.createDirectory(at:folder,withIntermediateDirectories:true)
        let file = folder.appendingPathComponent(v1.item.uuidString + ".json")
        try old.write(to:file)
        let rows = try await library.entries()
        let migrated = try XCTUnwrap(rows.first)
        XCTAssertEqual(migrated.firstSaved,v1.captured)
        XCTAssertNil(migrated.published)
        XCTAssertEqual(try Data(contentsOf:file),old)
        XCTAssertEqual(try Data(contentsOf:meta),original)
        let incoming = try await preview(library)
        try await library.updatePersonal(v1.item) {
            $0.titleOverride = "我改的标题"
            $0.bodyOverride = "批注重写的正文"
            $0.bodySnapshot = v1.id
            $0.starred = true
        }
        let second = try await library.save(incoming)
        XCTAssertEqual(v1.item,second.item)
        XCTAssertEqual(second.displayTitle,"我改的标题")
        XCTAssertTrue(second.displayBody.contains("尾部校验"))
        let after = try await library.entries()
        let first = try XCTUnwrap(Clip.catalog(after,folder:.folder("书架"),filters:[.starred,.tag("历史")],search:"个人 摘录").first)
        XCTAssertEqual(first.displayBody,"批注重写的正文")
        XCTAssertEqual(first.id,v1.id)
        XCTAssertEqual(first.firstSaved,v1.captured)
        do { try await library.deleteSnapshot(v1.id); XCTFail("删除了编辑所依赖的快照") } catch {}
        let export = try await library.export(first,zipped:false)
        defer { try? FileManager.default.removeItem(at:export.deletingLastPathComponent()) }
        let article = try String(contentsOf:export.appendingPathComponent("article.md"),encoding:.utf8)
        XCTAssertTrue(article.contains("批注重写的正文") && article.contains("早期内容") && article.contains("](personal.md)"))
        let personal = try String(contentsOf:export.at("personal.md"),encoding:.utf8)
        XCTAssertTrue(personal.contains("个人笔记") && personal.contains("摘录"))
        XCTAssertTrue(article.hasPrefix("---\ntitle: "))
        XCTAssertFalse(article.contains("published: "))
        XCTAssertEqual(try export.at("manifest.json").read(Manifest.self).version,2)
        try Data("edited".utf8).write(to:export.at("personal.md"))
        XCTAssertThrowsError(try BundleIO.check(export))
    }

    func testDuplicateChoicesSurviveRelaunchAndNoTruncation() async throws {
        let inbox = Inbox(root:path)
        let lib = Library(inbox:inbox)
        let first = try await preview(lib)
        let now = Date()
        let saved = try await lib.save(first,at:now)
        let retry = try await lib.save(first,at:now.addingTimeInterval(42))
        XCTAssertEqual(retry.lastSaved,now)
        XCTAssertEqual(first.cardText(200).count,200)
        let new = try await preview(lib,sourceOnly:true)
        XCTAssertNil(new.parsedAt)
        let later = now.addingTimeInterval(100)
        let kept = try await lib.save(new,duplicates:.touch,at:later)
        XCTAssertEqual(kept.id,saved.id)
        let duplicate = try await preview(lib)
        _ = try await lib.save(duplicate,duplicates:.ignore,at:later.addingTimeInterval(40))
        let protected = try await preview(lib,selected:"手选内容")
        do { _ = try await lib.save(protected,duplicates:.touch); XCTFail("选区未受保护") } catch {}
        XCTAssertEqual(try inbox.list().map(\.id),[protected.id])
        let loaded = try await Library(inbox:inbox).entries()
        XCTAssertEqual(loaded.count,1)
        XCTAssertEqual(loaded.first?.firstSaved,now)
        XCTAssertEqual(loaded.first?.lastSaved,later)
        let exported = try await lib.export(saved,zipped:false)
        defer { try? FileManager.default.removeItem(at:exported.deletingLastPathComponent()) }
        XCTAssertTrue(try String(contentsOf:exported.at("article.md"),encoding:.utf8).contains("尾部校验"))
    }

    func testManualRetryOfLinkOnlyReceipt() async throws {
        let lib = Library(inbox:Inbox(root:path))
        let initial = try await preview(lib,sourceOnly:true)
        XCTAssertEqual(initial.bodyResult,.skipped)
        let input = try XCTUnwrap(lib.inbox.list().first)
        let version = try await lib.prepare(input,explicit:true)
        XCTAssertTrue(version.markdown.contains("尾部校验"))
        XCTAssertEqual(initial.id,version.id)
    }

    func testConcurrentPreviewAndTrash() async throws {
        let library = Library(inbox:Inbox(root:path))
        let clip = try await preview(library)
        let first = try await library.save(clip)
        var updated = try await preview(library)
        updated.title = "预览中修改"
        try await library.updatePersonal(first.item) { $0.titleOverride = "资料库修改" }
        do { _ = try await library.save(updated); XCTFail("覆盖了同时发生的修改") } catch {}
        let pending = try await library.preview(updated.id)
        XCTAssertNotNil(pending)
        let entries = try await library.entries()
        XCTAssertEqual(entries.first?.displayTitle,"资料库修改")
        do { try await library.purgeTrash(first.item); XCTFail("误删正常资料") } catch {}
        try await library.updatePersonal(first.item) { $0.trashedAt = Date() }
        try await library.purgeTrash(first.item)
        let remaining = try await library.entries()
        XCTAssertTrue(remaining.isEmpty)
        XCTAssertEqual(try library.inbox.list().map(\.id),[updated.id])
    }

    func testContextPriorityAndAutomaticRecovery() throws {
        var config = ContextRules()
        config.entries = [.init([.capture],mode:.privacy),.init([.power,.cellular],mode:.economy)]
        XCTAssertEqual(config.resolve([.power]),.normal)
        XCTAssertEqual(config.resolve([.power,.cellular]),.economy)
        XCTAssertEqual(config.resolve([.capture,.power,.cellular]),.privacy)
        config.manual = .night
        let saved = try JSONDecoder().decode(ContextRules.self,from:JSONEncoder().encode(config))
        XCTAssertEqual(saved.resolve([.capture]),.night)
        config.manual = nil
        XCTAssertEqual(config.resolve([]),.normal)
    }

    func testScopeAndUntrustedInput() throws {
        var clip = Clip()
        clip.personal.archived = true
        XCTAssertTrue(Clip.catalog([clip]).isEmpty)
        XCTAssertEqual(Clip.catalog([clip],archived:true).count,1)
        clip.personal.hidden = true
        XCTAssertTrue(Clip.catalog([clip],archived:true,extra:[clip.item]).isEmpty)
        clip.personal.trashedAt = Date()
        XCTAssertTrue(Clip.catalog([clip],folder:.hidden).isEmpty)
        XCTAssertEqual(Clip.catalog([clip],folder:.trash).count,1)
        let input = "<a href='javascript:void(0)'>bad</a><a href='https://example.org/1'>a</a><a href='https://example.org/1'>b</a>"
        XCTAssertEqual(try LinkList.parse(input,bookmarks:true),["https://example.org/1"])
        let link = "clipflow://add?token=t&url=https%3A%2F%2Fexample.org"
        func parse(_ s:String,enabled:Bool = true,key:String = "t") -> CaptureRoute? {
            CaptureRoute.parse(URL(string:s)!,enabled:enabled,token:key)
        }
        XCTAssertEqual(parse(link),.add("https://example.org"))
        XCTAssertNil(parse(link + "&token=t"))
        XCTAssertNil(parse(link,enabled:false))
        XCTAssertNil(parse(link,key:"expired"))
        XCTAssertNil(parse("clipflow://add?token=t&url=http%3A%2F%2F127.0.0.1"))
    }
}
