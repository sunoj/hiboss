// Verifies recent-message ordering, state indicators, stable identity and search.
// Exercises the production sidebar projection against the shared session directory.

import HibossKit
import XCTest
@testable import HibossIsland

final class SidebarSessionGroupsTests: XCTestCase {
    private func sessions(_ query: String = "") -> [TodaySession] {
        SidebarSessionList.matching(SessionDirectoryFixture.snapshot().sidebarSessions, query: query) { $0.projectLabel }
    }

    func testLatestMessageOutranksAnOlderPendingSession() {
        XCTAssertEqual(sessions().map(\.id), ["build", "ask", "old"])
    }

    func testRecentListPreservesPendingWorkingAndIdleStates() {
        let rows = sessions()
        XCTAssertEqual(rows.filter(\.needsYou).map(\.id), ["ask"])
        XCTAssertEqual(rows.filter { !$0.needsYou && $0.hasLiveWork(now: .now) }.map(\.id), ["build"])
        XCTAssertEqual(rows.filter { !$0.hasLiveWork(now: .now) }.map(\.id), ["old"])
    }

    func testSearchTrimsQueryAndDropsMissingSessions() {
        XCTAssertEqual(sessions("  router ").map(\.id), ["build"])
        XCTAssertTrue(sessions("nothing").isEmpty)
    }

    func testSearchMatchesAgentAndBranch() {
        XCTAssertEqual(sessions("codex").map(\.id), ["old"])
        XCTAssertEqual(sessions("feat-retry").map(\.id), ["build"])
    }

    func testNewMessageMovesExistingRowAcrossStatesWithoutChangingIdentity() {
        let previous = SessionDirectoryFixture.message("old", label: "Older", age: 12000, status: nil)
        let inbound = HistoryMessage(id: "new", body: "Ready", direction: "agent_to_boss",
            status: "delivered", priority: "normal", replyTo: "old", createdAt: AttentionTestSupport.iso(.now))
        let other = SessionDirectoryFixture.message("build", label: "Build", age: 20, status: "working")
        func ids(_ history: [HistoryMessage]) -> [String] {
            OverviewSnapshot(history: history, live: nil, now: .now).sidebarSessions.map(\.id)
        }
        XCTAssertEqual(ids([]), [])
        XCTAssertEqual(ids([previous, other]), ["build", "old"])
        XCTAssertEqual(ids([previous, other, inbound]), ["old", "build"])
    }
}

private enum SessionDirectoryFixture {
    static func snapshot() -> OverviewSnapshot {
        let ask = message("ask", label: "hiboss", age: 20, status: "waiting",
            metadata: MessageMetadata(options: ["Ship", "Hold"]))
        let history = [
            ask,
            message("build", label: "smart-router", age: 10, status: "working", branch: "feat-retry"),
            message("old", label: "discover-more", age: 10_000, status: nil, agent: "ming-codex"),
        ]
        return OverviewSnapshot(history: history, live: nil, now: .now, requiredInputs: [ask])
    }

    static func message(_ session: String, label: String, age: TimeInterval, status: String?,
                         branch: String = "main", agent: String = "ming-claude",
                         metadata: MessageMetadata? = nil) -> HistoryMessage {
        HistoryMessage(id: MessageID(rawValue: session), body: "Update from \(label)",
            agentName: agent, direction: "agent_to_boss", status: "delivered", priority: "normal",
            metadata: metadata, createdAt: AttentionTestSupport.iso(Date.now.addingTimeInterval(-age)),
            sessionId: session, sessionLabel: label, sessionBranch: branch, sessionStatus: status)
    }
}
