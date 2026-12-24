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
}
