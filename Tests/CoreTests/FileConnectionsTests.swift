import Foundation
import XCTest
import Intake
@testable import ClipCore

final class FileConnectionsTests: XCTestCase {
    private let base = FileManager.default.temporaryDirectory.at(UUID().uuidString)
    private var directory: URL { base.at("用户选择的仓库") }
    private var library: Library { Library(inbox:Inbox(root:base.at("app"))) }

    override func tearDownWithError() throws {
        if fm.fileExists(atPath:base.path) { try fm.removeItem(at:base) }
    }

    private func fixture() throws -> Clip {
        try directory.mkdir()
        try base.at("assets").mkdir()
        let file = Data("local attachment".utf8)
        try file.write(to:base.at("assets/0.txt"))
        var clip = Clip()
        clip.title = "../不能成为文件名"
        clip.markdown = "完整正文 [附件](assets/0.txt)"
        clip.assets = [Asset(role:.document,order:0,path:"assets/0.txt",size:file.count,type:"txt",result:.saved)]
        clip.personal.notes = "私人笔记"
        try BundleIO.write(clip,files:base,to:library.saved(clip.id))
        return clip
    }

    func testVaultRetryKeepsExternalEditsAndLocalChangesGetNewMapping() async throws {
        let clip = try fixture()
        let selection = FileDelivery.markdown(item:clip.item,snapshot:clip.id)
        let initial = try await library.deliver(selection,to:directory)
        XCTAssertFalse(initial.reused)
        XCTAssertFalse(initial.path.contains(".."))
        let article = directory.at(initial.path)
        let folder = article.deletingLastPathComponent()
        XCTAssertEqual(try BundleIO.check(folder).id,clip.id)
        let text = try String(contentsOf:article,encoding:.utf8)
        XCTAssertTrue(text.contains(clip.markdown))
        XCTAssertTrue(text.contains("](personal.md)"))
        XCTAssertFalse(text.contains(clip.personal.notes))
        XCTAssertTrue(try String(contentsOf:folder.at("personal.md"),encoding:.utf8).contains(clip.personal.notes))
        let again = try await library.deliver(selection,to:directory)
        XCTAssertTrue(again.reused)
        XCTAssertEqual(again.path,initial.path)
        let external = "来自 Obsidian 的修改"
        try Data(external.utf8).write(to:article)
        do {
            _ = try await library.deliver(selection,to:directory)
            XCTFail("An outside edit must not be overwritten.")
        } catch DeliveryProblem.conflict(let path) {
            XCTAssertEqual(path,initial.path)
        }
        let separate = try await library.deliver(selection,to:directory,saveAlongside:true)
        let retry = try await library.deliver(selection,to:directory,saveAlongside:true)
        XCTAssertNotEqual(separate.path,initial.path)
        XCTAssertEqual(separate.path,retry.path)
        XCTAssertTrue(retry.reused)
        try await library.updatePersonal(clip.item) { $0.notes = "新的本地笔记" }
        let newer = try await library.deliver(selection,to:directory)
        XCTAssertNotEqual(newer.path,retry.path)
        XCTAssertEqual(try String(contentsOf:article,encoding:.utf8),external)
        let annotations = directory.at(newer.path).deletingLastPathComponent().at("personal.md")
        XCTAssertTrue(try String(contentsOf:annotations,encoding:.utf8).contains("新的本地笔记"))
        XCTAssertTrue(try String(contentsOf:folder.at("personal.md"),encoding:.utf8).contains(clip.personal.notes))
        let restarted = try await library.lastDelivery(selection)
        XCTAssertEqual(restarted?.snapshot,clip.id)
        XCTAssertEqual(restarted?.path,newer.path)
        try await library.updatePersonal(clip.item) { $0.trashedAt = Date() }
        do {
            _ = try await library.deliver(selection,to:directory)
            XCTFail("The selected clip has since been trashed.")
        } catch DeliveryProblem.changed {}
    }

    func testManualBackupHasStableContentMappingAndRestoresInAnotherLibrary() async throws {
        let clip = try fixture()
        let first = try await library.deliver(.libraryBackup,to:directory)
        let second = try await library.deliver(.libraryBackup,to:directory)
        XCTAssertEqual(first.path,second.path)
        XCTAssertTrue(second.reused)
        XCTAssertNil(first.snapshot)
        let original = directory.at(first.path)
        let target = Library(inbox:Inbox(root:base.at("restored")))
        let report = try await target.restoreBackup(original)
        XCTAssertEqual(report.added,1)
        XCTAssertEqual(try BundleIO.check(target.saved(clip.id)).personal.notes,clip.personal.notes)
        try Data("unrelated".utf8).write(to:original)
        do {
            _ = try await library.deliver(.libraryBackup,to:directory)
            XCTFail("A mismatching backup is a conflict.")
        } catch DeliveryProblem.conflict {}
        let copy = try await library.deliver(.libraryBackup,to:directory,saveAlongside:true)
        XCTAssertNotEqual(copy.path,first.path)
        XCTAssertEqual(try Data(contentsOf:original),Data("unrelated".utf8))
        try await target.verifyBackup(directory.at(copy.path))
    }

    func testSelectedFolderCannotRedirectWritesThroughForeignSymlink() async throws {
        let clip = try fixture()
        let outside = base.at("outside")
        try outside.mkdir()
        try fm.createSymbolicLink(at:directory.at("ClipFlow"),withDestinationURL:outside)
        let source = FileDelivery.markdown(item:clip.item,snapshot:clip.id)
        do {
            _ = try await library.deliver(source,to:directory)
            XCTFail("Do not traverse symbolic links inside the selected directory.")
        } catch DeliveryProblem.access {}
        XCTAssertTrue(try fm.contentsOfDirectory(atPath:outside.path).isEmpty)
        let record = try await library.lastDelivery(source)
        XCTAssertNil(record)
    }
}
