// On-device decision ranking, Home projection and Live Activity consistency tests.
// Exports: HomeAttentionModelTests covering filtering, ordering, grouping and expiry.
// Dependencies: XCTest, HiBoss app target, HibossKit HistoryMessage.

import Foundation
import HibossKit
import XCTest
@testable import HiBoss

final class HomeAttentionModelTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_000_000)

    func testAllClearIncludesWorkingSessionsWithoutDecisions() {
        let note = message("working", options: [], mode: "async")
        let snapshot = TodaySnapshot(history: [note], health: .live(checkedAt: now),
                                     coverageComplete: true, now: now)
        XCTAssertTrue(snapshot.isAllClear)
        XCTAssertEqual(snapshot.working.map(\.id), ["session-working"])
    }

    func testDeckShowsCriticalWorkAheadOfALowerPriorityAutomaticDecision() {
        let items = [message("automatic", expiresOffset: 10, defaultOption: "No"),
                     message("critical", priority: "critical")]
        XCTAssertEqual(home(items).deckItems.map(\.id), ["critical", "automatic"])
    }

    func testDeckSortsEqualPrioritiesByDeadlineWithUndatedItemsLast() {
        let items = [message("none"), message("later", expiresOffset: 60), message("soon", expiresOffset: 10)]
        XCTAssertEqual(home(items).deckItems.map(\.id), ["soon", "later", "none"])
    }

    func testDeckRetainsSharedRankingWhenPriorityAndDeadlineTie() {
        let items = [message("normal", createdOffset: -200), message("waiting", sessionStatus: "waiting")]
        XCTAssertEqual(home(items).deckItems.map(\.id), ["waiting", "normal"])
    }

    func testExplicitEmptyDecisionListTakesPrecedenceOverMessageHistory() {
        let snapshot = HomeAttentionSnapshot(
            messages: [message("old")], questionnaires: [], decisions: [], now: now
        )
        XCTAssertTrue(snapshot.groups.isEmpty)
        XCTAssertEqual(snapshot.count, 0)
    }

    private func home(_ messages: [HistoryMessage]) -> HomeAttentionSnapshot {
        HomeAttentionSnapshot(messages: messages, questionnaires: [], now: now)
    }

    @MainActor
    func testLiveActivityAndHomeAgreeAcrossDeadlineWaitingPriorityAndTimeout() {
        let messages = [
            message("priority", priority: "critical", createdOffset: -20),
            message("blocked", priority: "low", sessionStatus: "waiting", createdOffset: -40),
            message("auto", priority: "low", expiresOffset: 60, defaultOption: "No"),
            message("text", options: []),
            message("expired", isExpired: true),
        ]
        let snapshot = TodaySnapshot(history: [], requiredInputs: messages, health: .live(checkedAt: now),
                                     coverageComplete: true, now: now)
        let home = HomeAttentionSnapshot(messages: [], questionnaires: [],
            decisions: snapshot.decisions, now: now).groups.flatMap(\.items).map(\.id)
        XCTAssertEqual(home.filter { $0 != "text" }, ["auto", "blocked", "priority"])
        XCTAssertEqual(DecisionActivityManager.rankedMessages(from: messages, now: now).map(\.id), home)
        let later = now.addingTimeInterval(60)
        XCTAssertEqual(DecisionActivityManager.rankedMessages(from: messages, now: later).map(\.id)
            .filter { $0 != "text" }, ["blocked", "priority"])
    }

    /// The Live Activity carries the same top decision as the Mac Island, text-reply asks included.
    @MainActor
    func testLiveActivityTopDecisionIncludesTextAsks() {
        let messages = [message("option", priority: "low"), message("text", priority: "critical", options: [])]
        XCTAssertEqual(DecisionActivityManager.rankedMessages(from: messages, now: now).first?.id, "text")
        let snapshot = TodaySnapshot(history: [], requiredInputs: messages, health: .live(checkedAt: now),
                                     coverageComplete: true, now: now)
        XCTAssertEqual(snapshot.topDecision()?.id, "text")
    }

    @MainActor
    func testMissingLiveActivityDoesNotClaimAnUpdate() async {
        let state = DecisionActivityAttributes.ContentState(
            body: "Choose a path", options: ["Yes", "No"], priority: "normal", deadline: nil, content: nil
        )
        let updated = await DecisionActivityManager.updateExisting(
            id: UUID().uuidString, state: state, deadline: nil
        )
        XCTAssertFalse(updated)
    }

    private func message(
        _ id: String,
        priority: String = "normal",
        expiresOffset: TimeInterval? = nil,
        defaultOption: String? = nil,
        options: [String] = ["Yes", "No"],
        mode: String = "blocking",
        sessionStatus: String? = "working",
        isExpired: Bool = false,
        createdOffset: TimeInterval = -100
    ) -> HistoryMessage {
        HistoryMessage(
            id: MessageID(rawValue: id), body: "Question \(id)", agentName: "agent-\(id)",
            direction: "agent_to_boss", status: "delivered", priority: priority,
            mode: mode, metadata: MessageMetadata(
                options: options, isExpired: isExpired,
                defaultOption: defaultOption
            ), expiresAt: expiresOffset.map { now.addingTimeInterval($0).ISO8601Format() },
            createdAt: now.addingTimeInterval(createdOffset).ISO8601Format(),
            sessionId: "session-\(id)", sessionLabel: "project", sessionBranch: "main",
            sessionStatus: sessionStatus
        )
    }
}
