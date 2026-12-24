import XCTest
import Foundation
import Intake
@testable import ClipCore

final class ICloudExchangeTests: XCTestCase {
    private let root = fm.temporaryDirectory.at(UUID().uuidString)
    private var cloud:URL { root.at("simulated-cloud") }
    private var source:Library { Library(inbox:Inbox(root:root.at("one"))) }
    private var target:Library { Library(inbox:Inbox(root:root.at("two"))) }

    override func tearDownWithError() throws {
        if fm.fileExists(atPath:root.path) { try fm.removeItem(at:root) }
    }

    private func create() async throws -> Clip {
        try cloud.mkdir()
        try root.at("assets").mkdir()
        var c = Clip()
        c.title = "照片与网页"
        c.original = "https://example.org/post/1"
        c.markdown = "![照片](assets/0.png)\n\n![网页](assets/1.png)"
        c.bodyResult = .saved
        for index in 0...1 {
            let path = "assets/\(index).png"
            let bytes = Data("sample \(index)".utf8)
            try bytes.write(to:root.at(path))
            c.assets.append(Asset(role:.image,order:index,source:index == 1 ? "https://example.org/image.png" : nil,
                                  path:path,size:bytes.count,type:"png",result:.saved))
        }
        c.comments = [Comment(id:"c1",content:"原评论"), Comment(id:"c2",parent:"c1",content:"回复")]
        c.coverage.fetched = 2
        try BundleIO.write(c,files:root,to:source.saved(c.id))
        c.personal.notes = "原笔记"
        c.personal.tags = "相册"
        c.personal.bodyOverride = "本机修改"
        c.personal.bodySnapshot = c.id
        try await source.annotate(c)
        return c
    }

    private func sync(_ library:Library, images:Bool = false, decision:ICloudResolution? = nil) async throws -> ICloudReport {
        try await library.exchangeFiles(in:cloud,scope:"test-account",enabled:true,webImages:images,decision:decision)
    }

    func testConsentGateAndIndependentImageSelectionAcrossRestarts() async throws {
        let original = try await create()
        _ = try await source.exchangeFiles(in:cloud,scope:"test-account",enabled:false,webImages:true,
                                           authorize:{ XCTFail("Disabled sync must not request access.") })
        XCTAssertTrue(try fm.contentsOfDirectory(atPath:cloud.path).isEmpty)
        let sent = try await sync(source)
        XCTAssertTrue(sent.issues.isEmpty)
        XCTAssertEqual(sent.published,2)
        let received = try await sync(target)
        XCTAssertEqual(received.imported,1)
        let subset = try await target.entries()
        let projected = try XCTUnwrap(subset.first)
        XCTAssertEqual(projected.item,original.item)
        XCTAssertNotEqual(projected.id,original.id)
        XCTAssertEqual(projected.assets.map(\.result),[.saved,.skipped])
        XCTAssertEqual(projected.displayBody,original.personal.bodyOverride)
        XCTAssertEqual(projected.comments.last?.parent,"c1")
        XCTAssertFalse(fm.fileExists(atPath:target.saved(projected.id).at("assets/1.png").path))
        XCTAssertEqual(try Data(contentsOf:target.saved(projected.id).at("assets/0.png")),Data("sample 0".utf8))
        let extra = try await sync(source,images:true)
        XCTAssertEqual(extra.published,1)
        let disabled = try await sync(target)
        XCTAssertEqual(disabled.imported,0)
        let enabled = try await sync(target,images:true)
        XCTAssertEqual(enabled.imported,1)
        XCTAssertEqual(try Data(contentsOf:target.saved(original.id).at("assets/1.png")),Data("sample 1".utf8))
        let upgraded = try await target.entries()
        XCTAssertEqual(Clip.preferred(upgraded)?.id,original.id)
        XCTAssertEqual(Clip.preferred(upgraded)?.displayBody,original.personal.bodyOverride)
        let unpinned = upgraded.map { value -> Clip in
            var c = value
            c.personal = Personal()
            c.assets.append(Asset(role:.icon,order:2,source:"https://example.org/missing.png",result:.failed))
            return c
        }
        XCTAssertEqual(Clip.preferred(unpinned)?.id,original.id)
        XCTAssertEqual(Clip.preferred(Array(unpinned.reversed()))?.id,original.id)
        let repeated = try await sync(target,images:true)
        XCTAssertEqual(repeated.imported,0)
        XCTAssertEqual(repeated.published,0)
        XCTAssertTrue(repeated.conflicts.isEmpty)
        try await target.deleteSnapshot(projected.id)
        try await target.deleteSnapshot(original.id)
        let afterDelete = try await sync(target,images:true)
        XCTAssertEqual(afterDelete.imported,0)
        XCTAssertTrue(fm.fileExists(atPath:source.saved(original.id).path))
    }

    func testIndependentEditsNeedExplicitResolutionAndStaleChoiceCannotOverwrite() async throws {
        let c = try await create()
        _ = try await sync(source,images:true)
        _ = try await sync(target,images:true)
        try await target.updatePersonal(c.item) { $0.notes = "来自平板" }
        _ = try await sync(target,images:true)
        let automatic = try await sync(source,images:true)
        XCTAssertEqual(automatic.edits,1)
        let after = try await source.entries()
        XCTAssertEqual(after.first?.personal.notes,"来自平板")
        try await source.updatePersonal(c.item) { $0.notes = "手机修改" }
        try await target.updatePersonal(c.item) { $0.notes = "平板修改" }
        _ = try await sync(source,images:true)
        let overlap = try await sync(target,images:true)
        let conflict = try XCTUnwrap(overlap.conflicts.first)
        XCTAssertEqual(Set(conflict.alternatives.map(\.value.notes)),["手机修改","平板修改"])
        let unchanged = try await target.entries()
        XCTAssertEqual(unchanged.first?.personal.notes,"平板修改")
        try await target.updatePersonal(c.item) { $0.tags = "新标签" }
        let stale = try await sync(target,images:true,decision:conflict.resolve())
        XCTAssertFalse(stale.issues.isEmpty)
        let fresh = try await sync(target,images:true)
        let decision = try XCTUnwrap(fresh.conflicts.first).resolve()
        let resolved = try await sync(target,images:true,decision:decision)
        XCTAssertTrue(resolved.conflicts.isEmpty)
        let other = try await sync(source,images:true)
        XCTAssertTrue(other.conflicts.isEmpty)
        let final = try await source.entries()
        XCTAssertEqual(final.first?.personal.tags,"新标签")
        XCTAssertEqual(final.first?.personal.notes,"平板修改")
    }

    func testLateAccountFilesDoNotOverwriteAnOfflineEdit() async throws {
        let c = try await create()
        _ = try await sync(source)
        let folder = cloud.at("ClipFlowSync-v1")
        let event = try XCTUnwrap(fm.contentsOfDirectory(at:folder,includingPropertiesForKeys:nil)
            .first { $0.lastPathComponent.hasPrefix("edit_") })
        let waiting = root.at("late.json")
        try fm.moveItem(at:event,to:waiting)
        let partial = try await sync(target)
        XCTAssertEqual(partial.imported,1)
        XCTAssertEqual(partial.pending,1)
        XCTAssertEqual(partial.published,0)
        try await target.updatePersonal(c.item) { $0.notes = "平板离线编辑" }
        try fm.moveItem(at:waiting,to:event)
        let resumed = try await sync(target)
        let conflict = try XCTUnwrap(resumed.conflicts.first)
        XCTAssertEqual(Set(conflict.alternatives.map(\.value.notes)),["原笔记","平板离线编辑"])
        let rows = try await target.entries()
        XCTAssertEqual(rows.first?.personal.notes,"平板离线编辑")
        let remote = try XCTUnwrap(conflict.alternatives.first { $0.value.notes == "原笔记" })
        let resolved = try await sync(target,decision:conflict.resolve(using:remote))
        XCTAssertTrue(resolved.conflicts.isEmpty)
        let restored = try await target.entries()
        XCTAssertEqual(restored.first?.displayBody,c.personal.bodyOverride)
        XCTAssertEqual(restored.first?.personal.bodySnapshot,restored.first?.id)
    }

    func testCorruptionDoesNotInstallAndLocalTrashNeverMirrorsDeletion() async throws {
        let c = try await create()
        _ = try await sync(source)
        let folder = cloud.at("ClipFlowSync-v1")
        let objects = try fm.contentsOfDirectory(at:folder,includingPropertiesForKeys:nil)
        let archive = try XCTUnwrap(objects.first(where:{ $0.pathExtension == "zip" }))
        let original = try Data(contentsOf:archive)
        try Data("incomplete".utf8).write(to:archive)
        let damaged = try await sync(target)
        XCTAssertFalse(damaged.issues.isEmpty)
        let rows = try await target.entries()
        XCTAssertTrue(rows.isEmpty)
        try original.write(to:archive)
        let retry = try await sync(target)
        XCTAssertEqual(retry.imported,1)
        try await source.updatePersonal(c.item) { $0.trashedAt = Date() }
        _ = try await sync(source)
        let unchanged = try await sync(target)
        XCTAssertEqual(unchanged.edits,0)
        let existing = try await target.entries()
        XCTAssertEqual(existing.first?.isTrashed,false)
        XCTAssertEqual(try Data(contentsOf:archive),original)
    }
}
