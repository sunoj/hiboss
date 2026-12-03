// SessionCardsModel over a real PanelsModel: session scope, needs input from open questionnaires,
// and a finished card that keeps its slot while the model lives.
// Exports: SessionCardsModelTests. Dependencies: XCTest, HibossKit, SessionCardFixtures.

import XCTest
@testable import HibossKit

@MainActor
final class SessionCardsModelTests: XCTestCase {
    private func tile(_ id: String, _ state: PanelTaskState, session: String, order: Int,
                      endedAt: String? = nil) throws -> PanelTile {
        let fixture = try SessionCardFixtures.catalog("todo.json")
        let lifecycle = PanelLifecycle(taskState: state, mode: "run", expectedUpdateIntervalSeconds: 15,
            lastObservedAt: nil, terminalAt: state.isTerminal ? endedAt : nil, lostAt: state == .lost ? endedAt : nil,
            lostReason: nil, result: nil)
        let metadata = PanelMetadata(serverTime: 0, lifecycle: lifecycle,
            preference: PanelPreference(preferenceVersion: 1, placement: .automatic),
            finalSnapshot: nil, supersedesPanelId: nil, panelId: id, agentId: "agent-0x5EED", agentName: nil,
            targetBossId: "boss-0x5EED", taskKey: id, sessionId: session, sessionLabel: nil, title: "Card \(id)",
            catalogId: "hiboss.panel", catalogVersion: 1, definitionRevision: 1, metadataVersion: 1,
            summary: .object([:]), createdAt: "2026-11-30T00:00:00Z")
        return PanelTile(id: id, fixture: fixture, store: PanelStore(fixture: fixture), producer: nil, agentID: nil,
            agentName: nil, sessionLabel: nil, definitionRevision: 1, order: order, metadata: metadata)
    }

    func testTimelineContainsOnlyPublishedAndObservedEvents() throws {
        let panels = PanelsModel(demoMode: false, autoload: false)
        panels.clockTask?.cancel()
        let card = try tile("events", .running, session: "session", order: 1)
        let published = try XCTUnwrap(panelDate(card.metadata?.createdAt))
        XCTAssertEqual(panels.observationTimeline(for: card), .timeline(published: published, observed: nil))
        let observation = published.addingTimeInterval(120)
        panels.lastUpdated[card.id] = observation
        XCTAssertEqual(panels.observationTimeline(for: card), .timeline(published: published, observed: observation))
    }

    func testSessionScopeNeedsAndFinishedCardsKeepTheirSlot() throws {
        let panels = PanelsModel(demoMode: false, autoload: false)
        panels.clockTask?.cancel()
        panels.tiles = [try tile("a", .running, session: "s-1", order: 0), try tile("b", .running, session: "s-1", order: 1),
                        try tile("x", .running, session: "s-2", order: 2),
                        try tile("old", .completed, session: "s-1", order: 3, endedAt: "2026-11-29T10:00:00Z")]
        panels.pendingQuestionnaires = [PendingQuestionnaire(requestId: "q-1", panelId: "b", requestRevision: 1,
            title: "Which retry policy?", blocking: true, expiresAt: nil, createdAt: "2026-11-30T00:00:00Z")]
        let model = SessionCardsModel(panels: panels, sessionID: "s-1")
        XCTAssertEqual(model.cards.live.map(\.id), ["a", "b"])
        XCTAssertEqual(model.cards.earlier.map(\.id), ["old"])
        XCTAssertEqual(model.cards.needsYouCount, 1)
        let needs = try XCTUnwrap(model.needs(for: try XCTUnwrap(model.tile("b"))))
        XCTAssertEqual(needs, SessionCardNeeds(count: 1, question: "Which retry policy?", blocking: true))
        XCTAssertNil(model.needs(for: try XCTUnwrap(model.tile("a"))))

        let finished = ISO8601DateFormatter().string(from: Date().addingTimeInterval(5))
        panels.tiles[0] = try tile("a", .completed, session: "s-1", order: 0, endedAt: finished)
        model.refresh()
        XCTAssertEqual(model.cards.live.map(\.id), ["a", "b"], "a card finishing does not move")
        XCTAssertEqual(model.cards.live.first?.state, .completed)
        XCTAssertEqual(model.liveTiles.map(\.id), ["a", "b"])
    }

    func testRefreshFollowsThePanelsModel() async throws {
        let panels = PanelsModel(demoMode: false, autoload: false)
        panels.clockTask?.cancel()
        let model = SessionCardsModel(panels: panels, sessionID: "s-1")
        XCTAssertTrue(model.cards.isEmpty)
        panels.tiles = [try tile("a", .running, session: "s-1", order: 0)]
        for _ in 0..<20 where model.cards.live.isEmpty { await Task.yield(); try await Task.sleep(for: .milliseconds(10)) }
        XCTAssertEqual(model.cards.live.map(\.id), ["a"])
    }
}
