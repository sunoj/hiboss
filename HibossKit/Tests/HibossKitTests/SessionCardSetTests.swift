// The session-scoped card selector over one visit: stable slot order, appends, cards that finish
// while the boss watches keep their slot until the visit ends, and session scope only.
// Exports: SessionCardSetTests. Dependencies: XCTest and HibossKit.

import XCTest
@testable import HibossKit

final class SessionCardSetTests: XCTestCase {
    private let opened = Date(timeIntervalSince1970: 1_800_000_000)

    private func card(_ id: String, _ state: PanelTaskState = .running, order: Int, session: String = "s-1",
                      pending: Int = 0, archived: Bool = false, ack: Bool = false, endedAt: Date? = nil) -> SessionCardInput {
        SessionCardInput(id: id, sessionID: session, state: state, isArchived: archived, needsAcknowledgement: ack,
                         endedAt: endedAt ?? (state.isEnded ? opened.addingTimeInterval(-60) : nil), order: order,
                         pendingCount: pending)
    }

    func testOnlyThisSessionsCardsInPublishOrderAndArchivedNever() {
        var visit = SessionCardVisit(sessionID: "s-1", openedAt: opened)
        let set = visit.observe([card("c", order: 3), card("a", order: 1), card("x", order: 0, session: "s-2"),
                                 card("b", .paused, order: 2), card("z", order: 4, archived: true)])
        XCTAssertEqual(set.live.map(\.id), ["a", "b", "c"])
        XCTAssertTrue(set.earlier.isEmpty)
    }

    func testAnUpdateNeverReorders() {
        var visit = SessionCardVisit(sessionID: "s-1", openedAt: opened)
        _ = visit.observe([card("a", order: 1), card("b", order: 2), card("c", order: 3)])
        // c starts asking a question and a reload renumbers publish order: slots stay.
        let set = visit.observe([card("c", order: 0, pending: 1), card("b", .paused, order: 5), card("a", order: 9)])
        XCTAssertEqual(set.live.map(\.id), ["a", "b", "c"])
        XCTAssertEqual(set.needsYouCount, 1)
        XCTAssertEqual(set.firstNeedingInput, 2)
    }

    func testANewCardAppends() {
        var visit = SessionCardVisit(sessionID: "s-1", openedAt: opened)
        _ = visit.observe([card("b", order: 5), card("c", order: 6)])
        let set = visit.observe([card("a", order: 0), card("b", order: 5), card("c", order: 6)])
        XCTAssertEqual(set.live.map(\.id), ["b", "c", "a"], "a card published later goes last, whatever its order")
    }

    func testACardFinishingKeepsItsSlotUntilTheBossLeaves() {
        var visit = SessionCardVisit(sessionID: "s-1", openedAt: opened)
        _ = visit.observe([card("a", order: 1), card("b", order: 2), card("c", order: 3)])
        let later = opened.addingTimeInterval(30)
        let inputs = [card("a", .completed, order: 1, endedAt: later), card("b", order: 2),
                      card("c", .failed, order: 3, ack: true, endedAt: later)]
        let set = visit.observe(inputs)
        XCTAssertEqual(set.live.map(\.id), ["a", "b", "c"])
        XCTAssertEqual(set.live.map(\.state), [.completed, .running, .failed])
        XCTAssertTrue(set.earlier.isEmpty)
        // Leaving ends the visit; the next one files them under Earlier, newest first.
        var next = SessionCardVisit(sessionID: "s-1", openedAt: opened.addingTimeInterval(120))
        let revisit = next.observe(inputs)
        XCTAssertEqual(revisit.live.map(\.id), ["b"])
        XCTAssertEqual(revisit.earlier.map(\.id), ["c", "a"])
        XCTAssertEqual(revisit.earlierCount, 2)
    }

    func testACardThatFinishedAfterOpeningButBeforeTheFirstReadIsLive() {
        var visit = SessionCardVisit(sessionID: "s-1", openedAt: opened)
        let set = visit.observe([card("a", .completed, order: 1, endedAt: opened.addingTimeInterval(1))])
        XCTAssertEqual(set.live.map(\.id), ["a"])
    }

    func testAlreadyFinishedCardsAreEarlierButUnacknowledgedLostStaysLive() {
        var visit = SessionCardVisit(sessionID: "s-1", openedAt: opened)
        let set = visit.observe([
            card("done", .completed, order: 1, endedAt: opened.addingTimeInterval(-600)),
            card("gone", .lost, order: 2, ack: true), card("seen-lost", .lost, order: 3),
            card("cancelled", .cancelled, order: 4, endedAt: opened.addingTimeInterval(-60)),
        ])
        XCTAssertEqual(set.live.map(\.id), ["gone"])
        XCTAssertEqual(set.earlier.map(\.id), ["cancelled", "seen-lost", "done"])
        XCTAssertFalse(set.isEmpty)
    }

    func testANewSessionWithNoCardsIsEmpty() {
        var visit = SessionCardVisit(sessionID: "s-1", openedAt: opened)
        let set = visit.observe([card("a", order: 1, session: "s-2")])
        XCTAssertTrue(set.isEmpty)
        XCTAssertEqual(set.needsYouCount, 0)
        XCTAssertNil(set.firstNeedingInput)
    }
}
