// Verifies recent-message ordering, state indicators, stable identity and search.
// Exercises the production sidebar projection against the shared session directory.

import HibossKit
import SwiftUI
import XCTest
@testable import HibossIsland

final class SidebarSessionGroupsTests: XCTestCase {
    private func sessions(_ query: String = "") -> [TodaySession] {
        let recent = SessionDirectoryFixture.snapshot().sidebarSessions
        return SidebarSessionRow.rows(recent, pins: [], query: query) { $0.projectLabel }.compactMap {
            guard case let .session(entry, _) = $0 else { return nil }
            return entry.summary
        }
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

    func testPinMovesOneLiveRowAndKeepsSavedRowsSearchable() {
        let recent = SessionDirectoryFixture.snapshot().sidebarSessions
        let saved = PinnedSession(id: "archived", label: "Archived project", branch: "old-branch")
        let pin = PinnedSession(id: "ask", label: "Previous name", branch: nil)
        func rows(_ query: String, _ pins: [PinnedSession]) -> [SidebarSessionRow] {
            SidebarSessionRow.rows(recent, pins: pins, query: query) { $0.projectLabel }
        }
        let pinned = rows("", [saved, pin])
        // The recent rows get their own header, or they read as part of the pinned group.
        XCTAssertEqual(pinned.map(\.id), ["header.pinned", "session.archived", "session.ask",
                                         "header.recent", "session.build", "session.old"])
        let ask = SidebarSessionEntry(pin: PinnedSession(id: "ask", label: "hiboss", branch: "main"),
                                      summary: recent.first { $0.id == "ask" })
        XCTAssertEqual(rows("hiboss", [pin]), [.pinnedHeader, .session(ask, pinned: true)])
        XCTAssertEqual(rows("old-branch", [saved]), [.pinnedHeader,
            .session(SidebarSessionEntry(pin: saved, summary: nil), pinned: true)])
        XCTAssertEqual(rows("", [saved]).map(\.id), ["header.pinned", "session.archived", "header.recent",
                                                    "session.build", "session.ask", "session.old"])
    }

    func testPinsReopenInPinOrderAndUnpinOnlyInTheActiveAccount() throws {
        let suite = UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        func open() -> AppStorage<SessionPins> {
            AppStorage(wrappedValue: SessionPins(), SessionPins.storageKey, store: defaults)
        }
        let first = PinnedSession(id: "old", label: "First", branch: nil)
        let second = PinnedSession(id: "build", label: "Second", branch: "feature")
        let storage = open()
        storage.wrappedValue.toggle(first, in: "A")
        storage.wrappedValue.toggle(second, in: "A")
        storage.wrappedValue.toggle(first, in: "B")
        XCTAssertEqual(open().wrappedValue["A"], [second, first])
        storage.wrappedValue.toggle(first, in: "A")
        XCTAssertEqual(open().wrappedValue["A"], [second])
        XCTAssertEqual(open().wrappedValue["B"], [first])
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

    /// Pinned and Recent headers in the real sidebar, light and dark, for review.
    @MainActor func testRenderPinnedAndRecentForReview() async throws {
        guard let directory = ProcessInfo.processInfo.environment["HIBOSS_RENDER_DIR"] else {
            throw XCTSkip("Set HIBOSS_RENDER_DIR to render the sidebar for review")
        }
        let pin = PinnedSession(id: "ask", label: "hiboss", branch: "main")
        for (name, appearance) in [("light", NSAppearance.Name.aqua), ("dark", .darkAqua)] {
            let sidebar = OverviewSidebar(snapshot: SessionDirectoryFixture.snapshot(), selection: .today,
                historyState: .loaded, connectionState: .connected, pinnedSessions: [pin],
                onSelect: { _ in }, onRefresh: {})
            let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 280, height: 560), styleMask: [.titled],
                                  backing: .buffered, defer: false)
            window.isReleasedWhenClosed = false
            window.appearance = NSAppearance(named: appearance)
            window.contentViewController = NSHostingController(rootView: sidebar.frame(width: 280, height: 560))
            try await SettingsWindowCapture.write(window, directory: directory, name: "sidebar-pinned-recent-\(name)")
            window.close()
        }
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
