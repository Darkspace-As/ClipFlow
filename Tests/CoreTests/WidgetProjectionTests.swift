import Foundation
import XCTest
import Intake
import ClipCore

final class WidgetProjectionTests: XCTestCase {
    private let base = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    private var inbox: Inbox { Inbox(root: base) }

    override func tearDownWithError() throws {
        if FileManager.default.fileExists(atPath: base.path) { try FileManager.default.removeItem(at: base) }
    }

    private func row(_ n: Int, starred: Bool = true, archived: Bool = false, hidden: Bool = false,
                     trashed: Bool = false) -> WidgetCandidate {
        let date = Date(timeIntervalSince1970: Double(n) * 86_400)
        return WidgetCandidate(id: UUID(), title: "第 \(n) 条", first: date, last: date,
                               highlighted: "一段摘录\n第二行保密", folder: "个人文件夹", starred: starred,
                               archived: archived, hidden: hidden, trashed: trashed)
    }

    func testDefaultOffLockAndScopeNeverReadExcludedImages() throws {
        var options = ClipWidgetOptions()
        let data = [row(10), row(11, starred: false), row(12, archived: true), row(13, hidden: true),
                    row(14, trashed: true)]
        let off = try WidgetProjection(options: options, candidates: data, locked: false, schemeEnabled: true)
        XCTAssertNil(off)
        let store = WidgetProjectionStore(inbox)
        try store.publish(off)
        XCTAssertFalse(FileManager.default.fileExists(atPath: base.path))

        options.enabled = true
        let titles = try XCTUnwrap(WidgetProjection(options: options, candidates: data, locked: false,
                                                     schemeEnabled: true) { _ in XCTFail("未授权读取图片"); return nil })
        XCTAssertEqual(titles.cards.map(\.title), ["第 10 条"])
        XCTAssertTrue(titles.display(.quote, at: Date()).isEmpty)
        XCTAssertTrue(titles.display(.frame, at: Date()).isEmpty)
        XCTAssertNil(titles.link(for: try XCTUnwrap(titles.cards.first)))

        options.includeArchived = true
        options.images = true
        options.range = .folder
        options.folder = "个人文件夹"
        var requested = Set<UUID>()
        let snapshot = try XCTUnwrap(WidgetProjection(options: options, candidates: data, locked: false,
                                                      schemeEnabled: false) { id in
            requested.insert(id)
            return Data([1])
        })
        XCTAssertEqual(snapshot.cards.map(\.title), ["第 12 条", "第 11 条", "第 10 条"])
        XCTAssertEqual(requested, Set(snapshot.cards.map(\.id)))
        try store.publish(snapshot)
        let locked = WidgetProjection(options: options, candidates: data, locked: true, schemeEnabled: true) { _ in
            XCTFail("锁定时不处理内容")
            return nil
        }
        try store.publish(locked)
        XCTAssertNil(try store.read())
    }

    func testSevenModesBoundedSnapshotsAndDeepLinks() throws {
        var options = ClipWidgetOptions()
        options.enabled = true
        options.range = .all
        options.images = true
        options.excerpts = true
        options.openItem = true
        options.paper = .green
        options.interval = .sixHours
        var calls = 0
        var candidates = (0..<80).map { row($0) }
        candidates.append(candidates[79])
        let now = Date(timeIntervalSince1970: 79 * 86_400 + 3600)
        let projection = try XCTUnwrap(WidgetProjection(options: options, candidates: candidates, locked: false,
                                                       schemeEnabled: true, now: now) { _ in
            calls += 1
            return Data([1, 2])
        })
        XCTAssertEqual(calls, 10)
        try WidgetProjectionStore(inbox).publish(projection)
        let recovered = try XCTUnwrap(WidgetProjectionStore(inbox).read())
        XCTAssertEqual(recovered.cards.count, 50)
        XCTAssertEqual(recovered.paper, .green)
        XCTAssertEqual(recovered.cards.first?.quote, "一段摘录")
        XCTAssertEqual(recovered.display(.latest, at: now).map(\.title), ["第 79 条", "第 78 条", "第 77 条"])
        XCTAssertEqual(recovered.display(.covers, at: now).count, 3)
        var utc = Calendar(identifier: .gregorian)
        utc.timeZone = try XCTUnwrap(TimeZone(secondsFromGMT: 0))
        XCTAssertEqual(recovered.footprint(ending: now, calendar: utc), Array(repeating: 1, count: 28))
        XCTAssertEqual(recovered.nextRequest(.frame, after: now), now.addingTimeInterval(6 * 3600))
        for kind in ClipWidgetKind.allCases {
            let card = try XCTUnwrap(recovered.display(kind, at: now).first)
            let url = try XCTUnwrap(recovered.link(for: card))
            XCTAssertEqual(CaptureRoute.parse(url, enabled: true, token: nil), .open(card.id))
            XCTAssertNil(CaptureRoute.parse(url, enabled: false, token: nil))
        }
        options.range = .picked
        options.picked = [try XCTUnwrap(projection.cards.first?.id)]
        let restricted = try XCTUnwrap(WidgetProjection(options: options, candidates: candidates, locked: false,
                                                      schemeEnabled: false))
        XCTAssertEqual(restricted.cards.count, 1)
        XCTAssertNil(restricted.link(for: try XCTUnwrap(restricted.cards.first)))
    }

    func testClearingOnlyRemovesProjectionAndCorruptSnapshotIsRepairable() async throws {
        try inbox.enqueue("正文始终保留")
        let library = Library(inbox: inbox)
        let preview = try await library.prepare(XCTUnwrap(inbox.list().first))
        let clip = try await library.save(preview)
        let store = WidgetProjectionStore(inbox)
        let path = base.appendingPathComponent("WidgetProjection.plist")
        try Data([0]).write(to: path)
        XCTAssertThrowsError(try store.read())
        var options = ClipWidgetOptions()
        options.enabled = true
        let updated = try WidgetProjection(options: options, candidates: [row(1)], locked: false, schemeEnabled: false)
        try store.publish(updated)
        XCTAssertEqual(try store.read()?.cards.count, 1)
        try store.clear()
        try store.clear()
        XCTAssertNil(try store.read())
        let reopened = try await Library(inbox: inbox).entries()
        XCTAssertEqual(reopened.map(\.id), [clip.id])
        XCTAssertEqual(reopened.first?.displayBody, "正文始终保留")
    }
}
