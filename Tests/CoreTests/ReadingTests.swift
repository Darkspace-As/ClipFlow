import Foundation
import XCTest
import Intake
import ZIPFoundation
@testable import ClipCore

final class ReadingTests: XCTestCase {
    func testOutlineSkipsCodeAndCopyKeepsWholeText() throws {
        let tail = String(repeating: "完整", count: 240)
        let source = """
        # 首节
        [站点](https://example.org/post?id=1)
        ![图](assets/0.png)
        ~~~swift
        # 非标题

        [代码](x)
        ~~~
        ### 末节
        \(tail)
        """
        let doc = ReadingDocument(source)
        XCTAssertEqual(doc.matching("").map(\.text), ["首节", "末节"])
        XCTAssertEqual(doc.matching("非标题").first?.code, true)
        XCTAssertEqual(doc.blocks.compactMap(\.imagePath), ["assets/0.png"])
        XCTAssertTrue(doc.plain(links: true).contains("站点 (https://example.org/post?id=1)"))
        XCTAssertFalse(doc.plain(links: false).contains("https://"))
        XCTAssertTrue(doc.plain(links: false).contains("[代码](x)"))
        XCTAssertTrue(doc.plain(links: false).hasSuffix(tail))
        XCTAssertEqual(doc.progress(at: -1), 0)
        XCTAssertEqual(doc.progress(at: doc.blocks.last?.id), 1)
        XCTAssertEqual(ReadingDocument("").progress(at: 0), 0)
        let mixed = ReadingDocument("开头![一](assets/0.png)![二](assets/1.jpg)结尾\n\n`![示例](assets/2.jpg)`")
        XCTAssertEqual(mixed.blocks.compactMap(\.imagePath),["assets/0.png","assets/1.jpg"])
        XCTAssertEqual(mixed.blocks[3].text,"结尾")
    }

    func testMixedMediaLayoutDoesNotRepeatInlineOrDecorativeImages() async throws {
        let article = try await ReadingDocument.layout("一段说明\n\n![插图](assets/0.png)")
        let assets = [Role.image,.screenshot,.icon,.video,.comment,.image].enumerated().map { offset,role in
            Asset(role:role,order:offset,path:offset == 5 ? nil : "assets/\(offset)." + (role == .video ? "mp4" : "png"),
                  result:offset == 5 ? .remote : .saved)
        }
        XCTAssertEqual(article.extraMedia(in:assets).map(\.role),[.screenshot,.video])
    }

    func testEditorMergesUnrelatedChangesAndRejectsStaleEditsAtomically() throws {
        var clip = Clip()
        clip.title = "原题"
        clip.markdown = "原文"
        var edits = ReadingEdits(clip)
        edits.body += "\n\n修订"
        edits.highlights = "选句"
        edits.notes = "笔记"
        var current = clip.personal
        current.starred = true
        current.tags = "后来新增"
        let now = Date(timeIntervalSince1970: 42)
        try edits.apply(to: &current, original: clip, now: now)
        XCTAssertEqual(current.starred, true)
        XCTAssertEqual(current.tags, "后来新增")
        XCTAssertEqual(current.bodySnapshot, clip.id)
        XCTAssertEqual(current.editedAt, now)
        let saved = current
        var stale = ReadingEdits(clip)
        stale.folder = "另一个文件夹"
        stale.highlights = "错误覆盖"
        XCTAssertThrowsError(try stale.apply(to: &current, original: clip))
        XCTAssertEqual(current, saved)
        clip.personal = saved
        var second = clip
        second.id = UUID()
        second.markdown = "另一快照"
        XCTAssertEqual(second.displayBody, "另一快照")
        XCTAssertEqual(Clip.preferred([second, clip])?.displayBody, "原文\n\n修订")
        var competing = ReadingEdits(second)
        competing.body = "改写"
        XCTAssertThrowsError(try competing.apply(to: &current, original: second))
        XCTAssertEqual(current, saved)
        var revert = ReadingEdits(clip)
        revert.body = clip.markdown
        try revert.apply(to: &current, original: clip)
        XCTAssertNil(current.bodySnapshot)
        XCTAssertNil(current.bodyOverride)
        XCTAssertEqual(current.notes, "笔记")
    }

    func testEditedBodySurvivesRestartAndOfflineArchive() async throws {
        let temp = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: temp) }
        let inbox = Inbox(root: temp.appending(path: "library"))
        try inbox.enqueue("收藏测试\n原文")
        let library = Library(inbox: inbox)
        let draft = try await library.prepare(XCTUnwrap(inbox.list().first))
        let saved = try await library.save(draft)
        var edits = ReadingEdits(saved)
        edits.author = "校对"
        edits.body = "![丢失](assets/0.jpg)"
        var previous = saved.personal
        XCTAssertThrowsError(try edits.apply(to: &previous, original: saved))
        edits.body = String(repeating: "归档正文", count: 150)
        edits.notes = "私人补充"
        let finished = edits
        try await library.updatePersonal(saved.item) { try finished.apply(to: &$0, original: saved) }
        let restarted = Library(inbox: inbox)
        let snapshots = try await restarted.entries()
        let offline = try XCTUnwrap(snapshots.first)
        XCTAssertEqual(offline.markdown, saved.markdown)
        XCTAssertEqual(offline.displayBody, edits.body)
        let zip = try await restarted.export(offline, zipped: true)
        defer { try? FileManager.default.removeItem(at: zip.deletingLastPathComponent()) }
        let restore = Library(inbox: Inbox(root: temp.appending(path: "independent")))
        let recovered = try await restore.restore(zip)
        XCTAssertEqual(recovered.displayBody, edits.body)
        XCTAssertEqual(recovered.markdown, saved.markdown)
        XCTAssertEqual(recovered.displayAuthor, "校对")
        XCTAssertEqual(recovered.personal.notes, "私人补充")
        let article = try String(contentsOf: restore.saved(recovered.id).appending(path: "article.md"), encoding: .utf8)
        XCTAssertTrue(article.contains(edits.body))
    }

    func testCardOverridesArePortableWithoutReorderingImagesOrChangingTheSource() async throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at:dir) }
        let library = Library(inbox:Inbox(root:dir))
        let bytes = Data(base64Encoded:"iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII=")!
        try dir.at("assets").mkdir()
        var clip = Clip()
        clip.title = "原帖"
        clip.bodyResult = .saved
        clip.markdown = "开头\n\n![前](assets/0.png)\n\n![后](assets/1.png)\n\n末段"
        for index in 0...1 {
            let path = "assets/\(index).png"
            try bytes.write(to:dir.at(path))
            clip.assets.append(Asset(role:.image,order:index,path:path,size:bytes.count,type:"png",result:.saved))
        }
        let ids = clip.assets.map(\.id)
        let oldPersonal = try JSONEncoder().encode(clip.personal)
        let legacy = try JSONDecoder().decode(Personal.self,from:oldPersonal)
        XCTAssertNil(legacy.coverAssetID)
        var draft = ReadingEdits(clip)
        draft.coverAssetID = ids[1]
        draft.cardDescription = String(repeating:"简介",count:120) + "可搜内容"
        var updated = legacy
        try draft.apply(to:&updated,original:clip)
        var stale = ReadingEdits(clip)
        stale.coverAssetID = ids[0]
        stale.notes = "不能部分写入"
        XCTAssertThrowsError(try stale.apply(to:&updated,original:clip))
        XCTAssertEqual(updated.notes,"")
        clip.personal = updated
        try BundleIO.write(clip,files:dir,to:library.saved(clip.id))
        XCTAssertTrue(clip.matches("可搜内容"))
        XCTAssertEqual(clip.cardText(200).count,200)
        XCTAssertEqual(clip.cardImages.map(\.id),ids.reversed())
        let zip = try await library.export(clip,zipped:true)
        defer { try? FileManager.default.removeItem(at:zip.deletingLastPathComponent()) }
        let target = Library(inbox:Inbox(root:dir.at("restored")))
        let restored = try await target.restore(zip)
        XCTAssertEqual(restored.displayBody,clip.markdown)
        XCTAssertEqual(restored.personal.cardDescription,draft.cardDescription)
        XCTAssertEqual(restored.chosenCover?.id,ids[1])
        XCTAssertEqual(restored.localImages.map(\.id),ids)
        let personal = try String(contentsOf:target.saved(restored.id).at("personal.md"),encoding:.utf8)
        XCTAssertTrue(personal.contains(draft.cardDescription))
        XCTAssertTrue(personal.contains("![封面](assets/1.png)"))
        var next = restored
        next.id = UUID()
        next.assets[1].id = UUID()
        XCTAssertNil(next.chosenCover)
        XCTAssertEqual(next.cardImages.first?.id,ids[0])
        var invalid = ReadingEdits(next)
        invalid.coverAssetID = UUID()
        XCTAssertThrowsError(try invalid.apply(to:&updated,original:next))
    }

    func testImageSequenceKeepsOrderAndRefusesOverwrite() throws {
        let files = FileManager.default
        let temp = files.temporaryDirectory.appending(path: UUID().uuidString)
        try files.createDirectory(at: temp, withIntermediateDirectories: false)
        defer { try? files.removeItem(at: temp) }
        let parts = ["b.png", "a.png"].map { temp.appending(path: $0) }
        for (i, file) in parts.enumerated() { try Data(repeating: 1, count: i + 1).write(to: file) }
        let output = temp.appending(path: "images.zip")
        try ReadingImageSequence.zip(parts, to: output)
        XCTAssertThrowsError(try ReadingImageSequence.zip(parts, to: output))
        let zip = try Archive(url: output, accessMode: .read)
        XCTAssertEqual(zip.map(\.path), ["0001.png", "0002.png"])
        XCTAssertEqual(zip.map(\.uncompressedSize), [1, 2])
    }
}
