import XCTest
import Foundation
import ClipCore

final class FocusTests: XCTestCase {
    func testForegroundBarrierDoesNotHideManualRefreshOrApplyStaleResults() {
        var session = FocusSession()
        XCTAssertTrue(session.checkingOnReturn)
        session.receive(.privacy)
        let manual = session.start(onReturn:false)
        XCTAssertFalse(session.checkingOnReturn)
        session.suspend()
        session.receive(nil,request:manual)
        XCTAssertEqual(session.selection,.privacy)
        let active = session.start()
        XCTAssertTrue(session.checkingOnReturn)
        session.timedOut(active)
        XCTAssertFalse(session.checkingOnReturn)
        XCTAssertEqual(session.selection,.privacy)
        session.receive(.night,request:active)
        XCTAssertEqual(session.selection,.night)
        session.receive(nil)
        session.timedOut(active)
        XCTAssertEqual(session.status,.ready)
    }

    func testManualWinsAcrossFocusEntryAndExitWithoutEditingPreferences() throws {
        var rules = ContextRules()
        rules.entries = [
            .init([.focus, .earphones], mode: .night),
            .init([.cellular], mode: .economy)
        ]
        let saved = try JSONEncoder().encode(rules)
        let network: Set<ContextRules.Signal> = [.cellular]
        XCTAssertEqual(rules.resolve(network), .economy)
        XCTAssertEqual(rules.resolve(network, focus: .rules), .economy)
        XCTAssertEqual(rules.resolve([.earphones, .cellular], focus: .rules), .night)
        XCTAssertEqual(rules.resolve([.earphones, .cellular], focus: .privacy), .privacy)

        rules.manual = .normal
        XCTAssertEqual(rules.resolve(network, focus: .privacy), .normal)
        XCTAssertEqual(rules.resolve(network), .normal)
        rules.manual = nil
        XCTAssertEqual(rules.resolve(network, focus: .privacy), .privacy)
        XCTAssertEqual(rules.resolve(network), .economy)
        XCTAssertEqual(rules.resolve([]), .normal)
        XCTAssertEqual(try JSONDecoder().decode(ContextRules.self, from: saved), rules)
    }

    func testFocusDeliveryAndExitInvalidateDelayedForegroundReads() {
        var session = FocusSession()
        let startup = session.start()
        session.receive(.privacy)
        session.receive(nil, request: startup)
        XCTAssertEqual(session.selection, .privacy)
        let retry = session.start()
        session.failed(retry)
        XCTAssertEqual(session.status, .unavailable)
        XCTAssertEqual(session.selection, .privacy)

        let old = session.start()
        let current = session.start()
        session.receive(.night, request: old)
        XCTAssertEqual(session.status, .loading)
        session.receive(.economy, request: current)
        XCTAssertEqual(session.selection, .economy)
        let stale = session.start()
        session.receive(nil)
        session.receive(.privacy, request: stale)
        session.failed(stale)
        XCTAssertNil(session.selection)
        XCTAssertEqual(session.status, .ready)
    }
}
