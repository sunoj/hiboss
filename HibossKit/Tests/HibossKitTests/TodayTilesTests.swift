// Verifies that Today leaves lost panels out and that they never count as needing a look.
// Exports TodayTilesTests; builds tiles directly with distinct ids and task states.
// Dependencies: XCTest and HibossKit PanelsModel, PanelTile and fixtures.

import XCTest
@testable import HibossKit

@MainActor
final class TodayTilesTests: XCTestCase {
    private func tile(_ id: String, _ state: PanelTaskState, order: Int) throws -> PanelTile {
        let fixture = try XCTUnwrap(PanelFixtures.load().all.first)
        let lifecycle = PanelLifecycle(taskState: state, mode: "run", expectedUpdateIntervalSeconds: 15,
            lastObservedAt: nil, terminalAt: nil, lostAt: nil, lostReason: state == .lost ? "no_contact" : nil, result: nil)
        let metadata = PanelMetadata(serverTime: 0, lifecycle: lifecycle,
            preference: PanelPreference(preferenceVersion: 1, placement: .automatic),
            finalSnapshot: nil, supersedesPanelId: nil, panelId: id, agentId: "agent", agentName: nil, targetBossId: "boss",
            taskKey: id, sessionId: "session", sessionLabel: nil, title: id, catalogId: "hiboss.panel", catalogVersion: 1,
            definitionRevision: 1, metadataVersion: 1, summary: .object([:]), createdAt: "2026-11-30T00:00:00Z")
        return PanelTile(id: id, fixture: fixture, store: PanelStore(fixture: fixture), producer: nil, agentID: nil,
            agentName: nil, sessionLabel: nil, definitionRevision: 1, order: order, metadata: metadata)
    }

    func testTodayLeavesLostPanelsOutAndOnlyAFailureNeedsALook() throws {
        let model = PanelsModel(demoMode: false, autoload: false)
        model.clockTask?.cancel()
        model.tiles = [try tile("running", .running, order: 0), try tile("lost", .lost, order: 1),
                       try tile("failed", .failed, order: 2)]
        XCTAssertEqual(Set(model.nowTiles.map(\.id)), ["running", "lost", "failed"], "lost still waits in Watching")
        XCTAssertEqual(Set(model.todayTiles.map(\.id)), ["running", "failed"])
        XCTAssertEqual(model.needsLookCount, 1)
    }
}
