// Verifies that an ended attempt replaced by a later attempt of the same task stops looking current.
// Exports PanelSupersedeTests; builds tiles directly with agent, task key, creation time and link.
// Dependencies: XCTest and HibossKit PanelsModel, PanelTile, PanelMetadata and fixtures.

import SwiftUI
import XCTest
@testable import HibossKit

@MainActor
final class PanelSupersedeTests: XCTestCase {
    struct Attempt {
        var id: String
        var state: PanelTaskState
        var agent = "agent-a"
        var task = "release-gate"
        var created: String
        var supersedes: String?
        var placement = PanelPlacement.automatic
        var ended: String?
        var result: String?
    }

    static func tile(_ attempt: Attempt, order: Int) throws -> PanelTile {
        let fixture = try XCTUnwrap(PanelFixtures.load().all.first)
        let lifecycle = PanelLifecycle(taskState: attempt.state, mode: "run", expectedUpdateIntervalSeconds: 15,
            lastObservedAt: nil, terminalAt: attempt.ended, lostAt: nil, lostReason: nil,
            result: attempt.result.map { PanelResult(title: $0, message: nil, code: nil) })
        let metadata = PanelMetadata(serverTime: 0, lifecycle: lifecycle,
            preference: PanelPreference(preferenceVersion: 1, placement: attempt.placement),
            finalSnapshot: nil, supersedesPanelId: attempt.supersedes, panelId: attempt.id, agentId: attempt.agent,
            agentName: nil, targetBossId: "boss", taskKey: attempt.task, sessionId: "session", sessionLabel: nil,
            title: attempt.id, catalogId: "hiboss.panel", catalogVersion: 1, definitionRevision: 1,
            metadataVersion: 1, summary: .object([:]), createdAt: attempt.created)
        return PanelTile(id: attempt.id, fixture: fixture, store: PanelStore(fixture: fixture), producer: nil,
            agentID: attempt.agent, agentName: nil, sessionLabel: nil, definitionRevision: 1, order: order,
            metadata: metadata)
    }

    private func model(_ attempts: [Attempt]) throws -> PanelsModel {
        let model = PanelsModel(demoMode: false, autoload: false)
        model.clockTask?.cancel()
        model.tiles = try attempts.enumerated().map { try Self.tile($1, order: $0) }
        return model
    }

    private func tile(_ id: String, in model: PanelsModel) throws -> PanelTile {
        try XCTUnwrap(model.tiles.first { $0.id == id })
    }

    private func isSuperseded(_ id: String, in model: PanelsModel) throws -> Bool {
        try model.freshness(for: tile(id, in: model)).text(at: .now) == "Superseded"
    }

    func testExplicitLinkSupersedesAnEndedAttempt() throws {
        let model = try model([
            Attempt(id: "first", state: .failed, task: "gate-1", created: "2026-11-30T10:00:00Z"),
            Attempt(id: "second", state: .running, task: "gate-2", created: "2026-11-30T10:05:00Z",
                    supersedes: "first"),
        ])
        XCTAssertTrue(try isSuperseded("first", in: model))
        XCTAssertFalse(try isSuperseded("second", in: model))
    }

    func testLaterAttemptOfTheSameAgentAndTaskSupersedesAnEndedOne() throws {
        let model = try model([
            Attempt(id: "old", state: .completed, created: "2026-11-30T10:00:00Z"),
            Attempt(id: "new", state: .failed, created: "2026-11-30T10:05:00Z"),
        ])
        XCTAssertTrue(try isSuperseded("old", in: model))
        XCTAssertFalse(try isSuperseded("new", in: model), "the newest attempt is the current one")
    }

    func testARunningPredecessorIsNeverSuperseded() throws {
        let model = try model([
            Attempt(id: "running", state: .running, created: "2026-11-30T10:00:00Z"),
            Attempt(id: "linked", state: .running, task: "other", created: "2026-11-30T10:05:00Z",
                    supersedes: "running"),
            Attempt(id: "newer", state: .running, created: "2026-11-30T10:06:00Z"),
        ])
        XCTAssertEqual(Set(model.todayTiles.map(\.id)), ["running", "linked", "newer"])
        XCTAssertNotEqual(try model.freshness(for: tile("running", in: model)).text(at: .now), "Superseded")
    }

    func testAnotherTaskOrAnotherAgentDoesNotSupersede() throws {
        let model = try model([
            Attempt(id: "failed", state: .failed, created: "2026-11-30T10:00:00Z"),
            Attempt(id: "other-task", state: .running, task: "deploy", created: "2026-11-30T10:05:00Z"),
            Attempt(id: "other-agent", state: .running, agent: "agent-b", created: "2026-11-30T10:06:00Z"),
        ])
        XCTAssertFalse(try isSuperseded("failed", in: model))
        XCTAssertTrue(try tile("failed", in: model).needsAcknowledgement)
        XCTAssertEqual(model.needsLookCount, 1)
    }

    /// The production case: retries of one release gate, two failed and one still running.
    func testSupersededFailuresLeaveTodayAndTheLookCountForEnded() throws {
        let model = try model([
            Attempt(id: "try-1", state: .failed, created: "2026-11-30T10:00:00Z"),
            Attempt(id: "try-2", state: .failed, created: "2026-11-30T10:10:00Z"),
            Attempt(id: "try-3", state: .running, created: "2026-11-30T10:20:00Z"),
        ])
        XCTAssertEqual(model.todayTiles.map(\.id), ["try-3"])
        XCTAssertEqual(model.nowTiles.map(\.id), ["try-3"])
        XCTAssertEqual(model.needsLookCount, 0)
        XCTAssertEqual(Set(model.tiles(in: .ended).map(\.id)), ["try-1", "try-2"])
        XCTAssertFalse(try tile("try-1", in: model).needsAcknowledgement)
        XCTAssertFalse(model.nowTiles.contains(where: \.needsAcknowledgement), "Acknowledge all has nothing to do")
    }

    func testSupersededStatusIsNeutral() throws {
        let model = try model([
            Attempt(id: "old", state: .failed, created: "2026-11-30T10:00:00Z"),
            Attempt(id: "new", state: .running, created: "2026-11-30T10:05:00Z"),
        ])
        let phrase = model.freshness(for: try tile("old", in: model))
        XCTAssertEqual(phrase.text(at: .now), "Superseded")
        XCTAssertEqual(phrase.color, .secondary)
        XCTAssertNotEqual(phrase.symbol, PanelTaskState.failed.symbol)
    }

    func testAPinnedSupersededAttemptStaysOnTheWallButNotOnToday() throws {
        let model = try model([
            Attempt(id: "old", state: .failed, created: "2026-11-30T10:00:00Z", placement: .pinned),
            Attempt(id: "new", state: .running, created: "2026-11-30T10:05:00Z"),
        ])
        XCTAssertEqual(Set(model.nowTiles.map(\.id)), ["old", "new"], "the boss pinned it")
        XCTAssertEqual(model.todayTiles.map(\.id), ["new"])
        XCTAssertEqual(model.needsLookCount, 0)
    }

    func testArchivedSupersededAttemptStaysArchived() throws {
        let model = try model([
            Attempt(id: "old", state: .failed, created: "2026-11-30T10:00:00Z", placement: .archived),
            Attempt(id: "new", state: .running, created: "2026-11-30T10:05:00Z"),
        ])
        XCTAssertEqual(model.tiles(in: .archived).map(\.id), ["old"])
        XCTAssertTrue(model.tiles(in: .ended).isEmpty)
    }

    func testSuccessorReportsThatItsPreviousAttemptFailed() throws {
        let model = try model([
            Attempt(id: "try-1", state: .completed, created: "2026-11-30T09:00:00Z"),
            Attempt(id: "try-2", state: .failed, created: "2026-11-30T10:00:00Z"),
            Attempt(id: "try-3", state: .running, created: "2026-11-30T10:20:00Z"),
            Attempt(id: "linked-old", state: .failed, task: "a", created: "2026-11-30T10:00:00Z"),
            Attempt(id: "linked-new", state: .running, task: "b", created: "2026-11-30T10:01:00Z",
                    supersedes: "linked-old"),
            Attempt(id: "after-success", state: .running, task: "c", created: "2026-11-30T10:02:00Z",
                    supersedes: "try-1"),
        ])
        XCTAssertTrue(try tile("try-3", in: model).followsFailedAttempt, "the newest attempt follows try-2")
        XCTAssertTrue(try tile("linked-new", in: model).followsFailedAttempt)
        XCTAssertFalse(try tile("after-success", in: model).followsFailedAttempt)
        XCTAssertFalse(try tile("try-2", in: model).followsFailedAttempt, "only the newest attempt reads the task order")
        XCTAssertEqual(model.tiles.filter(\.isSuperseded).map(\.id), ["try-1", "try-2", "linked-old"])
    }

    func testSupersededAttemptKeepsItsPlaceAcrossPreferenceUpdates() throws {
        let model = try model([
            Attempt(id: "old", state: .failed, created: "2026-11-30T10:00:00Z"),
            Attempt(id: "new", state: .running, created: "2026-11-30T10:05:00Z"),
        ])
        model.tiles[0].metadata?.preference = PanelPreference(preferenceVersion: 2, placement: .automatic)
        XCTAssertTrue(model.tiles[0].isSuperseded)
        XCTAssertEqual(model.tiles(in: .ended).map(\.id), ["old"])
    }
}
