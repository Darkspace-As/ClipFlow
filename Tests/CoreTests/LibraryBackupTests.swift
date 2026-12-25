import Foundation
import XCTest
import Intake
import ZIPFoundation
@testable import ClipCore

final class LibraryBackupTests: XCTestCase {
    private let base = FileManager.default.temporaryDirectory.at(UUID().uuidString)
    private let photo = Data(base64Encoded:"iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII=")!
    private func library(_ name: String) -> Library { Library(inbox:Inbox(root:base.at(name))) }
    override func tearDownWithError() throws {
        if fm.fileExists(atPath:base.path) { try fm.removeItem(at:base) }
    }

    private func saveHistory(in library: Library) async throws -> (Clip, Clip) {
        try base.at("assets").mkdir()
        try photo.write(to:base.at("assets/0.png"))
        var first = Clip()
        first.original = "https://example.org/記事"
        first.title = "同一篇文章"
        first.markdown = String(repeating:"正文",count:220) + "\n\n![图](assets/0.png)"
        first.assets = [Asset(role:.image,order:0,path:"assets/0.png",size:photo.count,type:"png",result:.saved)]
        first.comments = [Comment(id:"1",content:"原评论"), Comment(id:"2",parent:"1",content:"跟帖")]
        first.coverage.fetched = first.comments.count
        first.bodyResult = .saved
        try BundleIO.write(first,files:base,to:library.saved(first.id))
        var next = first
        next.id = UUID()
        next.captured.addTimeInterval(10)
        next.markdown += "\n\n原文修订版"
        try BundleIO.write(next,files:base,to:library.saved(next.id))
        next.personal.tags = "旧文,未读"
        next.personal.collection = "工作资料"
        next.personal.highlights = "摘录"
        next.personal.notes = "手写批注"
        next.personal.bodyOverride = "我的编辑"
        next.personal.bodySnapshot = next.id
        next.personal.starred = true
        next.personal.trashedAt = Date(timeIntervalSince1970:1_800_000_000)
        try await library.annotate(next)
        return (first, next)
    }

    func testWholeLibraryRetainsExactHistoryAndCurrentEditsWithoutReplacingTarget() async throws {
        let source = library("source"), target = library("target")
        let (first, latest) = try await saveHistory(in:source)
        var rule = CaptureRule("图片校对")
        rule.addTags = "需核实"
        let book = RuleBook(rules:[rule])
        try book.persist(to:source.inbox.root.at("Rules.json"))
        for privatePath in ["RuleRun.json", "Outbox.json", "tokens.json"] {
            try Data("excluded".utf8).write(to:source.inbox.root.at(privatePath))
        }
        let zip = try await source.makeBackup()
        defer { try? fm.removeItem(at:zip.deletingLastPathComponent()) }
        let archive = try Archive(url:zip,accessMode:.read)
        XCTAssertEqual(Set(archive.map { $0.path.components(separatedBy:"/")[0] }),
                       ["Library", "Personal", "ClipFlowBackup.json", "Rules.json"])
        let report = try await target.restoreBackup(zip)
        XCTAssertEqual(report.added,2)
        XCTAssertFalse(fm.fileExists(atPath:target.inbox.root.at("Rules.json").path))
        let restarted = library("target")
        let items = try await restarted.entries()
        XCTAssertEqual(Set(items.map(\.id)),[first.id,latest.id])
        XCTAssertTrue(items.allSatisfy { $0.item == first.item && $0.isStarred && $0.isTrashed })
        let chosen = try XCTUnwrap(items.first(where:{ $0.id == latest.id }))
        XCTAssertEqual(chosen.displayBody,latest.personal.bodyOverride)
        XCTAssertEqual(chosen.personal.highlights,latest.personal.highlights)
        XCTAssertEqual(chosen.personal.tags,latest.personal.tags)
        XCTAssertEqual(chosen.personal.collection,latest.personal.collection)
        XCTAssertEqual(chosen.comments.last?.parent,"1")
        for item in items {
            let raw = try BundleIO.check(restarted.saved(item.id))
            XCTAssertNil(raw.personal.bodyOverride)
            XCTAssertEqual(try Data(contentsOf:restarted.saved(item.id).at("assets/0.png")),photo)
            XCTAssertEqual(try Record("manifest.json",in:restarted.saved(item.id)),
                           try Record("manifest.json",in:source.saved(item.id)))
        }
        try await restarted.updatePersonal(first.item) { $0.notes = "本机后续编辑" }
        let second = try await restarted.restoreBackup(zip,includeRules:true)
        XCTAssertEqual(second.added,0)
        XCTAssertEqual(second.existing,2)
        XCTAssertEqual(second.keptPersonal,1)
        XCTAssertEqual(second.disabledRules,1)
        let updated = try await restarted.entries()
        XCTAssertTrue(updated.allSatisfy { $0.personal.notes == "本机后续编辑" })
        let restoredBook = try target.inbox.root.at("Rules.json").read(RuleBook.self)
        XCTAssertNotEqual(restoredBook.revision,book.revision)
        XCTAssertEqual(restoredBook.rules.first?.enabled,false)
        let repeated = try await restarted.restoreBackup(zip,includeRules:true)
        XCTAssertEqual(repeated.disabledRules,0)
        XCTAssertEqual(try target.inbox.root.at("Rules.json").read(RuleBook.self),restoredBook)
    }

    func testTamperingAndConflictingSnapshotsCannotPartiallyPublish() async throws {
        let source = library("source"), target = library("target")
        let (original, latest) = try await saveHistory(in:source)
        var first = original
        let zip = try await source.makeBackup()
        defer { try? fm.removeItem(at:zip.deletingLastPathComponent()) }
        let input = try Archive(url:zip,accessMode:.read)
        let changed = base.at("changed.zip")
        do {
            let archive = try Archive(url:changed,accessMode:.create)
            let temp = base.at("entry")
            for entry in input {
                var data = Data()
                _ = try input.extract(entry) { data.append($0) }
                if entry.path.hasPrefix("Personal/") { data.append(32) } // Valid JSON, stale hash.
                try data.write(to:temp)
                try archive.addEntry(with:entry.path,fileURL:temp)
            }
        }
        do {
            _ = try await target.restoreBackup(changed)
            XCTFail("A modified sidecar must invalidate the whole backup.")
        } catch {}
        let empty = try await target.entries()
        XCTAssertTrue(empty.isEmpty)
        first.markdown = "另一个有效版本"
        try BundleIO.write(first,files:base,to:target.saved(first.id))
        do {
            _ = try await target.restoreBackup(zip)
            XCTFail("Matching IDs with different manifests must conflict.")
        } catch {}
        let remaining = try await target.entries()
        XCTAssertEqual(remaining.map(\.markdown),[first.markdown])
        XCTAssertFalse(fm.fileExists(atPath:target.saved(latest.id).path))
        XCTAssertFalse(fm.fileExists(atPath:BackupTransaction(root:target.inbox.root).stage.path))
    }

    func testAutomaticCopiesRotateOnlyAfterVerificationAndRestoreIndependently() async throws {
        let source = library("source"), target = library("target")
        let (_, latest) = try await saveHistory(in:source)
        let date = Date(timeIntervalSince1970:1_800_000_000)
        var calendar = Calendar(identifier:.gregorian)
        calendar.timeZone = try XCTUnwrap(TimeZone(secondsFromGMT:0))
        for day in 0...2 {
            let current = date.addingTimeInterval(Double(day * 86400))
            let made = try await source.automaticBackupIfDue(at:current,calendar:calendar)
            let duplicate = try await source.automaticBackupIfDue(at:current.addingTimeInterval(1),calendar:calendar)
            XCTAssertTrue(made)
            XCTAssertFalse(duplicate)
        }
        let original = try await source.automaticBackups()
        XCTAssertEqual(original.count,3)
        let dayFour = date.addingTimeInterval(3 * 86400)
        let file = source.saved(latest.id).at("assets/0.png")
        try Data("invalid".utf8).write(to:file)
        do {
            try await source.automaticBackupIfDue(at:dayFour,calendar:calendar)
            XCTFail("A broken snapshot cannot replace an older recovery point.")
        } catch {}
        let protected = try await source.automaticBackups()
        XCTAssertEqual(protected.map(\.id),original.map(\.id))
        try photo.write(to:file)
        try await source.automaticBackupIfDue(at:dayFour,calendar:calendar)
        let rotated = try await source.automaticBackups()
        XCTAssertEqual(rotated.dropFirst().map(\.id),original.prefix(2).map(\.id))
        let newest = try XCTUnwrap(rotated.first)
        try await source.verifyBackup(newest.url)
        let report = try await target.restoreBackup(newest.url)
        XCTAssertEqual(report.added,2)
        try await source.removeAutomaticBackup(newest.id)
        XCTAssertFalse(fm.fileExists(atPath:newest.url.path))
        XCTAssertEqual(try Data(contentsOf:file),photo)
        XCTAssertEqual(try Data(contentsOf:target.saved(latest.id).at("assets/0.png")),photo)
    }

    func testRestartRollsBackOnlyMatchingPendingAdditions() async throws {
        let target = library("target")
        let (first, next) = try await saveHistory(in:target)
        let transaction = BackupTransaction(root:target.inbox.root)
        try transaction.stage.mkdir()
        var installed = try Record("manifest.json",in:target.saved(first.id))
        installed.path = "Library/" + first.id.uuidString
        let path = "Personal/" + first.item.uuidString + ".json"
        let sidecar = try Record(path,in:target.inbox.root)
        try [installed, sidecar].persist(to:transaction.journal)
        // A different writer changed a file before recovery. Retain that edit.
        var edited = next
        edited.personal.notes = "恢复前的修改"
        try edited.personal.persist(to:target.inbox.root.at(path))
        let rows = try await library("target").entries()
        XCTAssertEqual(rows.map(\.id),[next.id])
        XCTAssertEqual(rows.first?.personal.notes,edited.personal.notes)
        XCTAssertFalse(fm.fileExists(atPath:transaction.stage.path))
    }

    func testBatchRestoresInOneTransactionAndRetainsLocalNotes() async throws {
        let source = library("two"), target = library("fresh")
        let (_, latest) = try await saveHistory(in:source)
        try await source.updatePersonal(latest.item) { $0.trashedAt = nil }
        var text = Clip()
        text.title = "另一篇"
        text.markdown = "断网全文"
        try BundleIO.write(text,files:base,to:source.saved(text.id))
        try fm.removeItem(at:source.saved(text.id).at("assets"))
        _ = try BundleIO.check(source.saved(text.id))
        let zip = try await source.batchExport([latest,text],organized:true)
        defer { try? fm.removeItem(at:zip.deletingLastPathComponent()) }
        let broken = base.at("broken.zip")
        try fm.copyItem(at:zip,to:broken)
        do {
            let archive = try Archive(url:broken,accessMode:.update)
            let asset = try XCTUnwrap(archive.first { $0.path.hasSuffix("/assets/0.png") })
            try archive.remove(asset)
        }
        let bad = try target.inbox.start()
        try bad.copy(broken)
        let badID = try bad.commit()
        try fm.removeItem(at:broken)
        do { _ = try await target.restoreSharedArchive(badID); XCTFail("partial publication") } catch {}
        let empty = try await target.entries()
        XCTAssertTrue(empty.isEmpty)
        let receipt = try target.inbox.start()
        receipt.input.extensionBuild = "2 · fixture"
        let temporary = base.at("provided.tmp")
        try fm.copyItem(at:zip,to:temporary)
        try receipt.copy(temporary,fallback:"zip")
        XCTAssertThrowsError(try receipt.nextCopy())
        let shared = try receipt.commit()
        try fm.removeItem(at:temporary)
        let restart = library("fresh")
        let pending = try await restart.captureQueue()
        XCTAssertEqual(Set(pending.inputs.filter(\.isSharedArchive).map(\.id)),[badID,shared])
        XCTAssertEqual(pending.inputs.first { $0.id == shared }?.extensionBuild,"2 · fixture")
        XCTAssertNil(pending.inputs.first { $0.id == badID }?.extensionBuild)
        let report = try await restart.restoreSharedArchive(shared)
        XCTAssertEqual(try target.inbox.list().map(\.id),[badID])
        XCTAssertEqual(report.added,2)
        try await target.updatePersonal(latest.item) { $0.notes = "本机新笔记" }
        let again = try await library("fresh").restoreExport(zip)
        XCTAssertEqual(again.existing,2)
        let rows = try await target.entries()
        XCTAssertEqual(rows.first { $0.id == latest.id }?.personal.notes,"本机新笔记")
        XCTAssertEqual(rows.first { $0.id == latest.id }?.comments.last?.parent,"1")
        XCTAssertEqual(try Data(contentsOf:target.saved(latest.id).at("assets/0.png")),photo)
    }

    func testOrganizedExportDoesNotLeakTrashedItemsAndRestoresFromIndex() async throws {
        let source = library("source")
        var (_, clip) = try await saveHistory(in:source)
        do {
            _ = try await source.batchExport([clip],organized:true)
            XCTFail("deleted after selection")
        } catch is Problem {}
        clip.personal.trashedAt = nil
        do {
            _ = try await source.exportForUpload(clip)
            XCTFail("should not upload a stale selection")
        } catch is Problem {}
        try await source.annotate(clip)
        let checked = try await source.exportForUpload(clip)
        try fm.removeItem(at:checked.deletingLastPathComponent())
        let zip = try await source.batchExport([clip,clip],organized:true)
        defer { try? fm.removeItem(at:zip.deletingLastPathComponent()) }
        let archive = try Archive(url:zip,accessMode:.read)
        let destination = base.at("organized")
        try destination.mkdir()
        for entry in archive {
            let url = destination.at(entry.path)
            try url.deletingLastPathComponent().mkdir()
            _ = try archive.extract(entry,to:url)
        }
        let article = try XCTUnwrap(archive.first { $0.path.hasSuffix("/article.md") })
        XCTAssertTrue(article.path.hasPrefix("Archives/web/"))
        XCTAssertEqual(article.path.split(separator:"/").count,6)
        let index = try String(contentsOf:destination.at("index.md"),encoding:.utf8)
        XCTAssertEqual(index.components(separatedBy:"(\(article.path))").count,2)
        let fresh = library("target")
        let restored = try await fresh.restore(destination.at(article.path).deletingLastPathComponent())
        XCTAssertEqual(restored.personal.notes,clip.personal.notes)
        XCTAssertEqual(restored.comments.last?.parent,"1")
        XCTAssertEqual(try Data(contentsOf:fresh.saved(restored.id).at("assets/0.png")),photo)
    }

    func testBatchMarkdownUsesFullDocumentsAndIndependentRelativeAssets() async throws {
        let source = library("source")
        let (first, latest) = try await saveHistory(in:source)
        let zip = try await source.batchExport([latest,first,latest])
        defer { try? fm.removeItem(at:zip.deletingLastPathComponent()) }
        let archive = try Archive(url:zip,accessMode:.read)
        XCTAssertNil(archive["ClipFlowBackup.json"])
        for (index, clip) in [latest,first].enumerated() {
            let prefix = "\(index+1)-\(clip.id.uuidString)/"
            let folder = base.at("batch").at(prefix)
            try folder.at("assets").mkdir()
            for entry in archive where entry.path.hasPrefix(prefix) {
                _ = try archive.extract(entry,to:base.at("batch").at(entry.path))
            }
            let recovered = try BundleIO.check(folder)
            XCTAssertEqual(recovered.id,clip.id)
            let article = try String(contentsOf:folder.at("article.md"),encoding:.utf8)
            XCTAssertTrue(article.contains(clip.markdown))
            let personal = try String(contentsOf:folder.at("personal.md"),encoding:.utf8)
            XCTAssertTrue(personal.contains(latest.personal.notes))
            XCTAssertTrue(article.contains("](personal.md)"))
            XCTAssertEqual(try Data(contentsOf:folder.at("assets/0.png")),photo)
        }
        XCTAssertFalse(archive.contains { $0.path.hasPrefix("3-") })
        let report = try await library("legacy").restoreExport(zip)
        XCTAssertEqual(report.added,2)
    }
}
