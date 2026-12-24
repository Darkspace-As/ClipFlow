import XCTest
import Intake
@testable import ClipCore

final class OrganizationTests:XCTestCase {
    let base = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    override func tearDown() { try? FileManager.default.removeItem(at:base) }
    func testEmptyFolderAndRestorePreserveOtherDevicesDefinitions() async throws {
        let inbox = Inbox(root:base.at("original"))
        let library = Library(inbox:inbox)
        var book = try await library.organizationBook()
        try book.put(OrganizationEntry(.folder,name:"旅行/海边"))
        try book.put(OrganizationEntry(.tagGroup,name:"风景",conditions:[.tag("山"),.tag("水")],any:true))
        let old = book
        book = try await library.saveOrganization(book)
        let loaded = try await Library(inbox:inbox).organizationBook()
        XCTAssertEqual(loaded,book)
        do { _ = try await library.saveOrganization(old); XCTFail("未拦截过期修改") } catch {}
        try inbox.enqueue("相机备忘")
        let preview = try await library.prepare(try XCTUnwrap(inbox.list().first))
        let saved = try await library.save(preview)
        try await library.updatePersonal(saved.item) { $0.tags = "山/雪峰"; $0.notes = "不可丢弃" }
        let rows = try await library.entries()
        XCTAssertEqual(book.entries[1].items(in:rows).count,1)
        XCTAssertTrue(book.entries[0].items(in:rows).isEmpty)
        let archive = try await library.makeBackup()
        defer { try? FileManager.default.removeItem(at:archive.deletingLastPathComponent()) }
        let other = Library(inbox:Inbox(root:base.at("other")))
        _ = try await other.restoreBackup(archive)
        var updated = try await other.organizationBook()
        XCTAssertEqual(updated,book)
        updated.entries.removeAll()
        _ = try await other.saveOrganization(updated)
        _ = try await other.restoreBackup(archive)
        let result = try await other.organizationBook()
        XCTAssertTrue(result.entries.isEmpty)
        let after = try await other.entries()
        XCTAssertEqual(after.first?.personal.tags,"山/雪峰")
        XCTAssertEqual(after.first?.personal.notes,"不可丢弃")
    }
    func testRulesAndPrivateScopes() throws {
        var a = Clip()
        a.title = "支持多关键词搜索"
        a.personal.tags = "相机/索尼"
        var b = Clip()
        b.title = a.title
        b.personal.starred = true
        b.personal.archived = true
        var c = Clip()
        c.title = a.title
        c.personal.starred = true
        c.personal.hidden = true
        var trashed = Clip()
        trashed.title = a.title
        trashed.personal.trashedAt = Date()
        trashed.personal.starred = true
        let clips = [a,b,c,trashed]
        var rule = OrganizationEntry(.smart,name:"拍摄",conditions:[.tag("相机"),.starred],query:"支持 搜索")
        XCTAssertTrue(rule.items(in:clips).isEmpty)
        rule.any = true
        XCTAssertEqual(rule.items(in:clips).map(\.item),[a.item])
        rule.includeArchived = true
        XCTAssertEqual(Set(rule.items(in:clips).map(\.item)),[a.item,b.item])
        var book = OrganizationBook()
        try book.put(rule)
        XCTAssertThrowsError(try book.put(.init(.smart,name:"拍摄",conditions:[.unread])))
        XCTAssertThrowsError(try book.put(.init(.folder,name:"a//b")))
        XCTAssertThrowsError(try book.put(.init(.tagGroup,name:"标签组",conditions:[.hidden])))
        XCTAssertEqual(book.entries,[rule])
    }

    func testInterruptedRenameDoesNotClaimManualDestinationOrPublishPartialState() async throws {
        let inbox = Inbox(root:base)
        let library = Library(inbox:inbox)
        try inbox.enqueue("临时条目")
        let draft = try await library.prepare(inbox.list()[0])
        let saved = try await library.save(draft)
        try await library.updatePersonal(saved.item) { $0.collection = "原位置" }
        let plan = try await library.previewRename(.folder,from:"原位置",to:"新位置")
        let task = Task {
            withUnsafeCurrentTask { $0?.cancel() }
            return try await library.applyRename(plan)
        }
        do { _ = try await task.value; XCTFail("应在持久化计划后停止") } catch is CancellationError {}
        let reopened = Library(inbox:inbox)
        let last = try await reopened.lastRename()
        let pending = try XCTUnwrap(last)
        XCTAssertTrue(pending.pending)
        let cloud = base.appendingPathComponent("test-drive")
        do {
            _ = try await reopened.exchangeFiles(in:cloud,scope:"account",enabled:true,webImages:false,definitions:true)
            XCTFail("未完成的改名不可同步")
        } catch let error as Problem { XCTAssertTrue(error.message.contains("改名")) }
        XCTAssertFalse(FileManager.default.fileExists(atPath:cloud.path))
        try await reopened.updatePersonal(saved.item) { $0.collection = "新位置" }
        let completed = try await reopened.resumeRename(pending.id)
        XCTAssertEqual(completed.skipped,1)
        let undone = try await reopened.resumeRename(pending.id,undo:true)
        XCTAssertEqual(undone.changed,0)
        let clips = try await reopened.entries()
        XCTAssertEqual(clips.first?.personal.collection,"新位置")
    }

    func testRenameSubtreeIncludesArchivedAndRestoresOnlyUnchangedFields() async throws {
        let inbox = Inbox(root:base)
        let library = Library(inbox:inbox)
        var items:[UUID] = []
        for path in ["旅行/上海","旅行/杭州","旅行","旅行社","旅行/隐藏","旅行/回收"] {
            try inbox.enqueue(path)
            let c = try await library.prepare(inbox.list()[0])
            let saved = try await library.save(c)
            try await library.updatePersonal(saved.item) { value in
                value.collection = path
                value.tags = "优先, 旅拍/照片"
                value.hidden = path.hasSuffix("隐藏")
                value.archived = path.hasSuffix("上海")
                value.trashedAt = path.hasSuffix("回收") ? Date() : nil
            }
            items.append(saved.item)
        }
        var book = OrganizationBook()
        try book.put(.init(.folder,name:"旅行/待去"))
        try book.put(.init(.smart,name:"目的地",conditions:[.folder("旅行"),.tag("旅拍")]))
        _ = try await library.saveOrganization(book)
        let plan = try await library.previewRename(.folder,from:"旅行",to:"出游")
        XCTAssertEqual(plan.count,3)
        XCTAssertEqual(plan.archived,1)
        XCTAssertEqual(plan.definitions,2)
        let unmodified = try await library.lastRename()
        XCTAssertNil(unmodified)
        let run = try await library.applyRename(plan)
        let reopened = Library(inbox:inbox)
        let renamed = try await reopened.entries()
        XCTAssertEqual(Set(renamed.map(\.personal.collection)),Set(["出游/上海","出游/杭州","出游","旅行社","旅行/隐藏","旅行/回收"]))
        let now = try await reopened.organizationBook()
        XCTAssertTrue(now.entries[1].conditions.contains(.folder("出游")))
        try await reopened.updatePersonal(items[0]) { $0.notes = "后来补充" }
        try await reopened.updatePersonal(items[1]) { $0.collection = "人工修改" }
        let reverse = try await reopened.resumeRename(run.id,undo:true)
        XCTAssertEqual(reverse.skipped,1)
        let rows = try await reopened.entries()
        XCTAssertEqual(rows.first { $0.item == items[0] }?.personal.notes,"后来补充")
        XCTAssertEqual(rows.first { $0.item == items[1] }?.personal.collection,"人工修改")
        let restored = try await reopened.organizationBook()
        XCTAssertEqual(restored.entries,book.entries)
        let tags = try await reopened.previewRename(.tag,from:"旅拍",to:"拍摄")
        try await reopened.updatePersonal(items[0]) { $0.tags = "旅拍, 新标签" }
        do { _ = try await reopened.applyRename(tags); XCTFail("应拦截失效预览") } catch is Problem {}
        let current = try await reopened.previewRename(.tag,from:"旅拍",to:"拍摄")
        let changed = try await reopened.applyRename(current)
        XCTAssertEqual(changed.changed,4)
        let tagged = try await reopened.entries()
        XCTAssertEqual(tagged.first { $0.item == items[0] }?.personal.tags,"拍摄, 新标签")
        XCTAssertEqual(tagged.first { $0.item == items[1] }?.personal.tags,"优先, 拍摄/照片")
        do { _ = try await reopened.previewRename(.tag,from:"拍摄",to:"优先"); XCTFail("不可合并到现有标签") } catch is Problem {}
    }
}
