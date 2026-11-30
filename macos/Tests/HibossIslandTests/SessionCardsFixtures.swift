// Synthetic sessions with their own cards for the Mac session-card tests: a conversation and a
// PanelsModel holding live cards (one asking a question), earlier finished cards, and a card of
// another session that must never show. Synthetic data only (0x5EED addresses).
// Exports: SessionCardsFixtures. Dependencies: Foundation, HibossKit (testable), AttentionTestSupport.

import Foundation
@testable import HibossKit
@testable import HibossIsland

@MainActor
enum SessionCardsFixtures {
    static let sessionID = "session-0x5EED"

    enum Variant: String, CaseIterable {
        /// Three live cards (one needs input) and three earlier ones.
        case three
        /// No cards at all: the session shows nothing.
        case none
        /// Five live cards: the strip pages, the column shows three and "+2 more".
        case five
    }

    static func messages(now: Date = .now) -> [HistoryMessage] {
        let lines = [
            ("m1", "Started the release checklist for build 0x5EED-42.", -3_600.0),
            ("m2", "Checkout tests are running against staging-0x5EED.", -2_400.0),
            ("m3", "One checkout test failed on retry; I asked which retry policy to use.", -600.0),
        ]
        return lines.map { id, body, offset in
            HistoryMessage(id: MessageID(rawValue: id), body: body, agentName: "builder-0x5EED",
                direction: "agent_to_boss", status: "delivered", priority: "normal",
                createdAt: AttentionTestSupport.iso(now.addingTimeInterval(offset)), sessionId: sessionID)
        }
    }

    static func panels(_ variant: Variant, now: Date = .now) throws -> PanelsModel {
        let panels = PanelsModel(demoMode: false, autoload: false)
        panels.clockTask?.cancel()
        let ended = ISO8601DateFormatter().string(from: now.addingTimeInterval(-7_200))
        var tiles: [PanelTile] = [try tile("other", "service-monitor.json", .running, session: "session-other", order: 99)]
        switch variant {
        case .none:
            break
        case .three, .five:
            tiles += [
                try tile("checklist", "todo.json", .running, order: 0),
                try tile("tests", "e2e-test-run.json", .running, order: 1),
                try tile("monitor", "service-monitor.json", .running, order: 2),
            ]
            if variant == .five {
                tiles += [try tile("download", "download-progress.json", .running, order: 3),
                          try tile("bench", "benchmark-sweep.json", .running, order: 4)]
            }
            tiles += [
                try tile("bench-old", "benchmark-sweep.json", .completed, order: 10, endedAt: ended),
                try tile("lint-old", "e2e-test-run.json", .failed, order: 11, endedAt: ended),
                try tile("assets-old", "download-progress.json", .cancelled, order: 12, endedAt: ended),
            ]
            panels.pendingQuestionnaires = [PendingQuestionnaire(requestId: "q-0x5EED", panelId: "tests",
                requestRevision: 1, title: "Which retry policy?", blocking: true, expiresAt: nil,
                createdAt: AttentionTestSupport.iso(now))]
        }
        panels.tiles = tiles
        return panels
    }

    /// A catalog example from the repository (todo.json is not among the kit's bundled demo copies).
    private static func catalog(_ name: String) throws -> PanelFixture {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent()
        let url = root.appendingPathComponent("panel-runtime/fixtures/examples").appendingPathComponent(name)
        return try PanelFixture(name: name, data: Data(contentsOf: url))
    }

    private static func tile(_ id: String, _ example: String, _ state: PanelTaskState, session: String = sessionID,
                             order: Int, endedAt: String? = nil) throws -> PanelTile {
        let fixture = try catalog(example)
        let lifecycle = PanelLifecycle(taskState: state, mode: "run", expectedUpdateIntervalSeconds: 15,
            lastObservedAt: nil, terminalAt: state.isTerminal ? endedAt : nil, lostAt: state == .lost ? endedAt : nil,
            lostReason: nil, result: nil)
        let metadata = PanelMetadata(serverTime: 0, lifecycle: lifecycle,
            preference: PanelPreference(preferenceVersion: 1, placement: .automatic),
            finalSnapshot: nil, supersedesPanelId: nil, panelId: id, agentId: "agent-0x5EED", agentName: nil,
            targetBossId: "boss-0x5EED", taskKey: id, sessionId: session, sessionLabel: nil,
            title: fixture.title, catalogId: "hiboss.panel", catalogVersion: 1, definitionRevision: 1,
            metadataVersion: 1, summary: .object([:]), createdAt: AttentionTestSupport.iso(.now))
        return PanelTile(id: id, fixture: fixture, store: PanelStore(fixture: fixture), producer: nil, agentID: nil,
            agentName: nil, sessionLabel: nil, definitionRevision: 1, order: order, metadata: metadata)
    }
}
