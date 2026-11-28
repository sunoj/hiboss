// The composer's reply target: an explicit choice never silently becomes another decision.
// Exports SessionReplyTargetResolveTests. Dependencies: XCTest, SessionReplyTarget, HibossKit MessageID.

import HibossKit
import XCTest
@testable import HiBoss

final class SessionReplyTargetResolveTests: XCTestCase {
    private func target(_ id: String, decision: Bool = true) -> SessionReplyTarget {
        SessionReplyTarget(id: MessageID(rawValue: id), sequence: 1, text: id, isDecision: decision)
    }

    func testAChosenDecisionThatClosesLeavesNoTargetInsteadOfAnother() {
        let a = target("a")
        let chosenB = MessageID(rawValue: "b")
        // Another device answered B: only A is still open.
        XCTAssertNil(SessionReplyTarget.resolve(targets: [a], pinned: nil, selected: chosenB,
                                                primary: a.id, direct: false))
        XCTAssertNil(SessionReplyTarget.resolve(targets: [a], pinned: chosenB, selected: nil,
                                                primary: a.id, direct: false))
    }

    func testWithoutAChoiceThePrimaryDecisionIsTheTarget() {
        let a = target("a"), b = target("b")
        XCTAssertEqual(SessionReplyTarget.resolve(targets: [a, b], pinned: nil, selected: nil,
                                                  primary: a.id, direct: false), a)
        XCTAssertEqual(SessionReplyTarget.resolve(targets: [a, b], pinned: nil, selected: b.id,
                                                  primary: a.id, direct: false), b)
    }
}
