import Foundation
import XCTest
import Intake
@testable import ClipCore

final class ReviewRuleTests: XCTestCase {
    private let base = FileManager.default.temporaryDirectory.at(UUID().uuidString)
    private var inbox: Inbox { Inbox(root: base) }

    override func tearDownWithError() throws {
        if fm.fileExists(atPath: base.path) { try fm.removeItem(at: base) }
    }

    func testLocalStreakLeapYearAndReviewAcrossDaylightSaving() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try XCTUnwrap(TimeZone(identifier: "America/Los_Angeles"))
        func date(_ year: Int, _ month: Int, _ day: Int, hour: Int = 12) throws -> Date {
            try XCTUnwrap(calendar.date(from: DateComponents(year: year, month: month, day: day, hour: hour)))
        }
        func clip(_ year: Int, _ month: Int, _ day: Int) throws -> Clip {
            var c = Clip()
            c.personal.firstCollectedAt = try date(year, month, day)
            return c
        }

        var first = try clip(2024, 3, 9)
        first.personal.bodyOverride = "摘 存\n"
        first.personal.authorOverride = "手动作者"
        first.assets = [
            Asset(role: .screenshot, order: 0, path: "assets/a.png", result: .saved),
            Asset(role: .video, order: 1, source: "https://example.org/watch"),
            Asset(role: .cover, order: 2, path: "assets/b.png", result: .saved)
        ]
        var version = first
        version.id = UUID()
        var sunday = try clip(2024, 3, 10)
        sunday.personal.archived = true
        let today = try clip(2024, 3, 11)
        let previous = try clip(2023, 3, 11)
        var trashed = today
        trashed.item = UUID()
        trashed.personal.trashedAt = today.firstSaved
        let items = try [previous, first, version, sunday, today, trashed, clip(2024, 3, 12)]
        let now = try date(2024, 3, 11, hour: 14)
        let stats = ReviewStats(items, now: now, timeZone: calendar.timeZone)
        XCTAssertEqual(stats.activeDays, 4)
        XCTAssertEqual(stats.weekCount, 1)
        XCTAssertEqual(stats.streak, 3)
        XCTAssertEqual(stats.reunions.map(\.item), [previous.item])
        XCTAssertEqual(stats.heatmap().count, 13)
        XCTAssertEqual(stats.heatmap().last?.compactMap { $0 }.map(\.count), [1])
        XCTAssertEqual(stats.daily?.item, ReviewStats(items.reversed(), now: now, timeZone: calendar.timeZone).daily?.item)
        XCTAssertEqual(ReviewStats(items, now: now, includeArchived: false, timeZone: calendar.timeZone).streak, 1)
        let report = stats.report(year: 2024)
        XCTAssertEqual(report.total, 3)
        XCTAssertEqual(report.images, 1)
        XCTAssertEqual(report.videos, 0)
        XCTAssertEqual(report.characters, 2)
        XCTAssertEqual(report.authors.map(\.name), ["手动作者"])
        let year = ReviewStats(items, now: try date(2025, 1, 1), timeZone: calendar.timeZone).heatmap(year: 2024)
        XCTAssertEqual(year.flatMap { $0 }.compactMap { $0 }.count, 366)
    }

    func testUnsavedTrialNeverCreatesFilesOrCascades() async throws {
        let library = Library(inbox: inbox)
        var clip = Clip()
        clip.title = "探店食记"
        clip.personal.tags = "推荐"
        clip.personal.collection = "手选"
        clip.personal.starred = false
        let original = try await library.applyCaptureRules(to: clip)
        XCTAssertEqual(original.personal, clip.personal)
        var draft = try await library.ruleBook()
        var first = CaptureRule.recipes[2]
        first.folder = "美食"
        var second = CaptureRule("候补", conditions: [.init(.tag, "推荐")])
        second.addTags = "推荐，地铁"
        second.folder = "交通"
        second.star = false
        var third = CaptureRule("不应匹配刚添加的标签", conditions: [.init(.tag, "想去")])
        third.archive = true
        draft.rules = [first, second, third]
        let plan = try draft.preview([clip, clip])
        XCTAssertEqual(plan.scope, 1)
        XCTAssertEqual(plan.matched, 1)
        XCTAssertEqual(plan.changes.first?.conflicts.count, 2)
        let initial = draft.evaluate(clip).updated
        XCTAssertEqual(initial.personal.collection, "手选")
        XCTAssertFalse(initial.isStarred)
        let historical = draft.evaluate(clip, historical: true).updated
        XCTAssertEqual(historical.personal.collection, "美食")
        XCTAssertTrue(historical.isStarred)
        XCTAssertFalse(historical.isArchived)
        XCTAssertEqual(historical.tagNames, ["推荐", "想去", "地铁"])
        XCTAssertFalse(fm.fileExists(atPath: base.path))
    }

    private struct Offline: WebClient {
        func get(_ url: URL, image: Bool) async throws -> Fetch {
            XCTFail("只收链接不应发出网络请求")
            throw Problem("禁止联网")
        }
    }

    func testLinkOnlyBeforeFetchAndFirstSaveOnly() async throws {
        let library = Library(inbox: inbox, web: Offline())
        var rule = CaptureRule.recipes[0]
        rule.conditions = [.init(.host, "example.org")]
        rule.addTags = "待处理"
        let draft = RuleBook(rules: [rule])
        try await library.saveRuleBook(draft)
        do {
            try await library.saveRuleBook(draft)
            XCTFail("应拒绝旧窗口覆盖")
        } catch is Problem {}
        var outside = Input()
        outside.link = "https://notexample.org"
        let captured = try await library.captureAsLinkOnly(outside)
        XCTAssertFalse(captured)
        let url = "https://a.example.org/item"
        try inbox.enqueue(url)
        let preview = try await library.prepare(XCTUnwrap(inbox.list().first))
        XCTAssertEqual(preview.bodyResult, .skipped)
        XCTAssertNil(preview.parsedAt)
        let saved = try await library.save(preview, applyRules: true)
        XCTAssertEqual(saved.tagNames, ["待处理"])
        try await library.updatePersonal(saved.item) { $0.tags = "手动"; $0.notes = "保留" }
        try inbox.enqueue(url)
        let again = try await library.prepare(XCTUnwrap(inbox.list().first))
        let version = try await library.save(again, applyRules: true)
        XCTAssertEqual(version.item, saved.item)
        XCTAssertEqual(version.personal.tags, "手动")
        XCTAssertEqual(version.personal.notes, "保留")
        try Data([0]).write(to: base.at("Rules.json"))
        let fallback = try await library.applyCaptureRules(to: version)
        XCTAssertEqual(fallback.personal, version.personal)
        XCTAssertTrue(fallback.warnings.contains { $0.contains("规则文件") })
        let conservative = try await library.captureAsLinkOnly(outside)
        XCTAssertTrue(conservative)
    }

    func testHistoryRejectsStalePreviewResumesAndRestoresWithoutOverwritingLaterEdits() async throws {
        let library = Library(inbox: inbox)
        for text in ["探店一", "探店二"] {
            try inbox.enqueue(text)
            let receipt = try await library.prepare(XCTUnwrap(inbox.list().first))
            try await library.save(receipt)
        }
        let book = try await library.saveRuleBook(RuleBook(rules: [CaptureRule.recipes[2]]))
        let before = try await library.entries()
        let first = try XCTUnwrap(before.first)
        let stale = try book.preview(before)
        try await library.updatePersonal(first.item) {
            $0.tags = "本地"
            $0.notes = "不应进入日志"
        }
        do {
            try await library.applyRulePlan(stale)
            XCTFail("应拒绝预览后发生变更的批次")
        } catch is Problem {}
        let priorRun = try await library.lastRuleRun()
        XCTAssertNil(priorRun)

        let plan = try book.preview(await library.entries())
        let task = Task {
            withUnsafeCurrentTask { $0?.cancel() }
            return try await library.applyRulePlan(plan)
        }
        do {
            _ = try await task.value
            XCTFail("应暂停并保留可恢复批次")
        } catch is CancellationError {}
        let reopened = Library(inbox: inbox)
        let receipt = try await reopened.lastRuleRun()
        let pending = try XCTUnwrap(receipt)
        XCTAssertEqual(pending.phase, .applying)
        let run = try await reopened.resumeRuleRun(pending.id, undo: false)
        XCTAssertEqual(run.changed, 2)
        let retried = try await reopened.resumeRuleRun(run.id, undo: false)
        XCTAssertEqual(retried.phase, .applied)
        let organized = try await reopened.entries()
        XCTAssertEqual(organized.count, 2)
        XCTAssertTrue(organized.allSatisfy { $0.isStarred && $0.tagNames.contains("想去") })
        XCTAssertFalse(try String(contentsOf: base.at("RuleRun.json"), encoding: .utf8).contains("不应进入日志"))
        let second = try XCTUnwrap(before.last)
        try await reopened.updatePersonal(second.item) { $0.collection = "之后整理" }
        let restored = try await reopened.resumeRuleRun(run.id, undo: true)
        XCTAssertEqual(restored.changed, 1)
        XCTAssertEqual(restored.skipped, 1)
        let entries = try await reopened.entries()
        let original = try XCTUnwrap(entries.first { $0.item == first.item })
        XCTAssertEqual(original.tagNames, ["本地"])
        XCTAssertFalse(original.isStarred)
        XCTAssertEqual(original.personal.notes, "不应进入日志")
        XCTAssertEqual(entries.first { $0.item == second.item }?.personal.collection, "之后整理")
    }
}
