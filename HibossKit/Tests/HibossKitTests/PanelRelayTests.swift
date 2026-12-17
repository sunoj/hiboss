// Verifies native v2 checkpoint ordering, epoch handoff, and observation rules.
// Exports PanelRelayTests with duplicate/gap and ownership regression coverage.
// Dependencies: XCTest and HibossKit relay contracts.

import XCTest
@testable import HibossKit

final class PanelRelayTests: XCTestCase {
    func testDuplicatePatchIsIgnoredAndGapRequestsResync() {
        var state = baseline()
        XCTAssertEqual(state.apply(.patch(.init(checkpoint: checkpoint(sequence: 1), baseSequence: 0))), .ignored)
        XCTAssertEqual(state.apply(.patch(.init(checkpoint: checkpoint(sequence: 3), baseSequence: 2))), .resyncRequired)
        XCTAssertEqual(state.sequence, 1)
    }
    func testSnapshotInstallsNewEpochAtSequenceZeroAndRejectsRetiredEpoch() {
        var state = baseline()
        XCTAssertEqual(state.apply(.snapshot(checkpoint(epoch: "new", sequence: 0))), .installed)
        XCTAssertEqual(state.sequence, 0)
        XCTAssertEqual(state.apply(.snapshot(checkpoint(sequence: 9))), .rejected)
        XCTAssertEqual(state.epoch, "new")
    }
    func testPatchFromDifferentEpochCannotInstall() {
        var state = baseline()
        XCTAssertEqual(state.apply(.patch(.init(checkpoint: checkpoint(epoch: "foreign", sequence: 2), baseSequence: 1))), .rejected)
    }
    func testUnchangedObservationKeepsSequenceAndUpdatesFreshness() {
        var state = baseline()
        let observation = checkpoint(sequence: 1, observation: 2)
        XCTAssertEqual(state.apply(.observation(observation)), .applied)
        XCTAssertEqual(state.sequence, 1)
        XCTAssertEqual(state.checkpoint?.observationVersion, 2)
        XCTAssertEqual(state.apply(.observation(checkpoint(sequence: 1, observation: 1))), .rejected)
    }
    func testCheckpointCannotCrossPanelOrDefinitionBoundary() {
        var state = baseline()
        let wrong = PanelRelaySnapshot(panelID: "other", definitionRevision: 1, epoch: nil, sequence: 0, task: .null)
        XCTAssertEqual(state.apply(.snapshot(wrong)), .rejected)
    }
    @MainActor func testRunningAndPausedStayOnWall() throws {
        for (state, group) in [(PanelTaskState.running, PanelWallGroup.running), (.paused, .paused)] {
            XCTAssertEqual(try place(state), .now(group))
        }
    }

    @MainActor func testWatchingDeadlinePreservesTaskAndInputUntilExplicitRenewal() throws {
        let model = PanelsModel(demoMode: false, autoload: false)
        let tile = try wallTile(.running)
        model.tiles = [tile]
        model.pendingQuestionnaires = [.init(requestId: "q", panelId: tile.id, requestRevision: 1,
            title: "Question", blocking: true, expiresAt: nil, createdAt: "")]
        func deliver(_ kind: String, time: Int, until: Int, version: Int) throws {
            let frame: [String: Any] = [
                "kind": kind, "panelId": tile.id, "protocolVersion": 2, "definitionRevision": 1,
                "sequence": 0, "epoch": "producer", "task": [:], "observationVersion": version,
                "persistedAt": 0, "serverTime": time * 1000,
                "visibleUntil": Date(timeIntervalSince1970: Double(until)).ISO8601Format()
            ]
            let data = try JSONSerialization.data(withJSONObject: frame)
            model.receive(try JSONDecoder().decode(PanelRelayFrame.self, from: data), for: tile.id)
        }
        try deliver("state.snapshot", time: 100, until: 110, version: 0)
        XCTAssertEqual(model.nowTiles.map(\.id), [tile.id])
        model.serverClocks[tile.id] = (Date(timeIntervalSince1970: 110), ProcessInfo.processInfo.systemUptime, Date())
        XCTAssertTrue(model.nowTiles.isEmpty)
        try deliver("state.observation", time: 111, until: 110, version: 1)
        XCTAssertEqual(model.tiles(in: .archived).map(\.id), [tile.id])
        XCTAssertEqual(model.tiles(in: .needsInput).map(\.id), [tile.id])
        XCTAssertEqual(model.tiles.first?.lifecycle.taskState, .running)
        model.tiles[0].metadata?.preference.placement = .pinned
        XCTAssertEqual(model.nowTiles.map(\.id), [tile.id])
        model.tiles[0].metadata?.preference.placement = .automatic
        try deliver("state.observation", time: 112, until: 150, version: 2)
        XCTAssertEqual(model.nowTiles.map(\.id), [tile.id])
        model.tiles[0].metadata?.preference.placement = .archived
        try deliver("state.observation", time: 113, until: 160, version: 3)
        XCTAssertTrue(model.nowTiles.isEmpty)
    }

    @MainActor func testPlacementPrecedesLifecycle() throws {
        XCTAssertEqual(try place(.lost, .archived, requests: 1), .archived)
        XCTAssertEqual(try place(.running, .pinned, requests: 1), .now(.needsInput))
        XCTAssertEqual(try place(.failed, .pinned, requests: 1), .now(.failed))
        XCTAssertEqual(try place(.cancelled, .pinned, seen: 3), .now(.cancelled))
    }

    @MainActor func testCompletedAndCancelledLeaveOnceSeen() throws {
        for (state, group) in [(PanelTaskState.completed, PanelWallGroup.completed), (.cancelled, .cancelled)] {
            XCTAssertEqual(try place(state, seen: 2, ack: 3), .now(group))
            XCTAssertEqual(try place(state, seen: 3), .ended)
        }
    }

    @MainActor func testLostAndFailedLeaveOnceAcknowledged() throws {
        for (state, group) in [(PanelTaskState.failed, PanelWallGroup.failed), (.lost, .lost)] {
            XCTAssertEqual(try place(state, seen: 3, ack: 2), .now(group))
            XCTAssertEqual(try place(state, ack: 3), .ended)
        }
    }

    @MainActor func testLegacyTTLFieldsAndLostDecode() throws {
        let tile = try wallTile(.lost)
        XCTAssertEqual(tile.lifecycle.lostReason, "no_contact")
        XCTAssertTrue(tile.lifecycle.taskState.isEnded)
        XCTAssertFalse(tile.lifecycle.taskState.isTerminal)
        XCTAssertEqual(try wallTile(.running).lifecycle.taskState, .running)
    }

    @MainActor func testOrderAndNeedsLookCount() throws {
        let model = PanelsModel(demoMode: false, autoload: false)
        model.tiles = try [.cancelled, .completed, .paused, .running, .lost, .failed, .running]
            .enumerated().map { try wallTile($0.element, order: $0.offset) }
        model.pendingQuestionnaires = [.init(requestId: "q", panelId: "6", requestRevision: 1,
            title: "Question", blocking: true, expiresAt: nil, createdAt: "")]
        XCTAssertEqual(model.nowTiles.map(\.order), [6, 5, 4, 3, 2, 1, 0])
        // A lost panel waits in Watching but never counts as needing a look.
        XCTAssertEqual(model.needsLookCount, 2)
        XCTAssertTrue(model.tiles(in: .ended).isEmpty)
        model.tiles[5].metadata?.preference.acknowledgedTerminalVersion = 3
        model.tiles[1].metadata?.preference.seenTerminalVersion = 3
        model.tiles[2].metadata?.preference.placement = .archived
        XCTAssertEqual(model.tiles(in: .ended).map(\.order), [5, 1])
        let partition = model.nowTiles + model.tiles(in: .ended) + model.tiles(in: .archived)
        XCTAssertEqual(partition.map(\.order).sorted(), model.tiles.map(\.order).sorted())
    }

    @MainActor func testPinnedEndingsClearAttentionByOutcome() throws {
        let model = PanelsModel(demoMode: false, autoload: false)
        for state in [PanelTaskState.failed, .lost, .completed, .cancelled] {
            var tile = try wallTile(state)
            tile.metadata?.preference.placement = .pinned
            XCTAssertTrue(tile.hasUnreadResult)
            tile.metadata?.preference.seenTerminalVersion = 3
            XCTAssertEqual(tile.hasUnreadResult, state.requiresAcknowledgement)
            model.tiles = [tile]
            XCTAssertEqual(model.needsLookCount, state == .failed ? 1 : 0)
            tile.metadata?.preference.acknowledgedTerminalVersion = 3
            model.tiles = [tile]
            XCTAssertFalse(tile.hasUnreadResult)
            XCTAssertEqual(model.nowTiles.map(\.id), [tile.id])
            XCTAssertEqual(model.needsLookCount, 0)
        }
    }

    @MainActor func testObservationPhrases() throws {
        let model = PanelsModel(demoMode: false, autoload: false)
        let tile = try wallTile(.running)
        model.tiles = [tile]
        let date = try XCTUnwrap(panelDate(tile.metadata?.createdAt))
        XCTAssertEqual(model.freshness(for: tile), .waitingForFirstUpdate(published: date))
        model.wallConnectivityChanged(true)
        model.wallConnectivityChanged(false)
        XCTAssertEqual(model.freshness(for: tile), .asOf(date))
        model.connectionDidChange()
        model.liveSubscriptions.insert(tile.id)
        XCTAssertEqual(model.freshness(for: tile), .waitingForFirstUpdate(published: date))
        XCTAssertEqual(model.freshness(for: try wallTile(.paused)), .paused(nil))
        XCTAssertEqual(model.freshness(for: try wallTile(.lost)), .ended(.lost, date))
    }

    @MainActor func testConnectedMetadataAndRevivedEnding() throws {
        let model = PanelsModel(demoMode: false, autoload: false)
        let tile = try wallTile(.running, observed: "2026-01-01T00:00:00Z")
        let observed = try XCTUnwrap(panelDate(tile.lifecycle.lastObservedAt))
        // No subscription delivers this card, so it reads as of its last observation.
        XCTAssertEqual(model.freshness(for: tile), .asOf(observed))
        model.wallConnectivityChanged(true)
        XCTAssertEqual(model.freshness(for: tile), .asOf(observed))
        model.liveSubscriptions.insert(tile.id)
        XCTAssertEqual(model.freshness(for: tile), .quiet(since: observed), "a subscribed card's old observation is quiet")
        model.liveSubscriptions.remove(tile.id)
        let done = try wallTile(.completed, order: 5)
        XCTAssertEqual(model.freshness(for: done), .ended(.completed, observed.addingTimeInterval(5)))
        model.pendingQuestionnaires = [.init(requestId: "q", panelId: done.id, requestRevision: 1,
            title: "Question", blocking: true, expiresAt: nil, createdAt: "")]
        XCTAssertEqual(model.pendingCount(for: done, blockingOnly: true), 0)
        XCTAssertEqual(model.pendingCount(for: done), 0)

        model.tiles = [tile]
        let deadline = observed.addingTimeInterval(10).ISO8601Format()
        let frame = PanelRelaySnapshot(panelID: tile.id, definitionRevision: 1, epoch: "e",
            sequence: 1, task: .null, lastObservedAt: observed.ISO8601Format(),
            staleAt: deadline, leaseExpiresAt: deadline, serverTime: Int64(observed.timeIntervalSince1970 * 1000))
        model.receive(.snapshot(frame), for: tile.id)
        XCTAssertEqual(model.freshness(for: tile), .updated(observed))
        XCTAssertEqual(model.freshness(for: tile, at: Date().addingTimeInterval(20)), .quiet(since: observed))
    }

    /// A periodic publisher releases its lease after each update; its declared interval
    /// (through `staleAt`) alone decides how long the observation stays live.
    @MainActor func testReleasedLeaseStaysLiveUntilTheDeclaredDeadline() throws {
        let model = PanelsModel(demoMode: false, autoload: false)
        let tile = try wallTile(.running, observed: "2026-01-01T00:00:00Z")
        let observed = try XCTUnwrap(panelDate(tile.lifecycle.lastObservedAt))
        model.tiles = [tile]
        model.liveSubscriptions.insert(tile.id)
        model.receive(.snapshot(PanelRelaySnapshot(panelID: tile.id, definitionRevision: 1, epoch: "e",
            sequence: 1, task: .null, lastObservedAt: observed.ISO8601Format(),
            staleAt: observed.addingTimeInterval(120).ISO8601Format(), leaseExpiresAt: nil,
            serverTime: Int64(observed.timeIntervalSince1970 * 1000))), for: tile.id)
        XCTAssertEqual(model.freshness(for: tile, at: Date().addingTimeInterval(90)), .updated(observed))
        XCTAssertEqual(model.freshness(for: tile, at: Date().addingTimeInterval(121)), .quiet(since: observed))
    }

    func testPhraseTextUsesReferenceClockAndDatesOlderEndings() throws {
        let now = try XCTUnwrap(Calendar.current.date(from:
            DateComponents(year: 2027, month: 1, day: 15, hour: 12)))
        let recent = now.addingTimeInterval(-6)
        let previous = now.addingTimeInterval(-86400)
        let time = recent.formatted(date: .omitted, time: .shortened)
        let stamp = previous.formatted(date: .abbreviated, time: .shortened)
        let age = Duration.seconds(6).formatted(.units(allowed: [.seconds], width: .abbreviated))
        let cases: [(PanelFreshnessPhrase, String)] = [
            (.waitingForFirstUpdate(published: nil), kitL("Waiting for the first update")),
            (.updated(recent), kitL("Updated \(age) ago")),
            (.quiet(since: recent), kitL("No update for \(age)")),
            (.asOf(recent), kitL("as of \(time)")), (.paused(recent), kitL("Paused \(time)")),
            (.ended(.completed, recent), kitL("\(PanelTaskState.completed.title) · \(time)")),
            (.ended(.failed, previous), kitL("\(PanelTaskState.failed.title) · \(stamp)"))
        ]
        for (phrase, expected) in cases { XCTAssertEqual(phrase.text(at: now), expected) }
        let lost = PanelFreshnessPhrase.ended(.lost, previous)
        XCTAssertEqual(lost.text(at: now, lostReason: "no_contact"), kitL("Lost contact · no update since \(stamp)"))
        XCTAssertEqual(lost.text(at: now, lostReason: "session_ended"), kitL("Lost contact · session ended \(stamp)"))
    }

    @MainActor private func place(_ state: PanelTaskState, _ placement: PanelPlacement = .automatic,
                                  requests: Int = 0, seen: Int? = nil, ack: Int? = nil) throws -> PanelWallPlace {
        var tile = try wallTile(state)
        tile.metadata?.preference.placement = placement
        tile.metadata?.preference.seenTerminalVersion = seen
        tile.metadata?.preference.acknowledgedTerminalVersion = ack
        return PanelWall.place(tile, pendingRequests: requests)
    }

    @MainActor private func wallTile(_ state: PanelTaskState, order: Int = 0,
                                     observed: String? = nil) throws -> PanelTile {
        let observation = observed.map { "\"\($0)\"" } ?? "null"
        let json = """
        {"panelId":"\(order)","agentId":"a","targetBossId":"b","taskKey":"t","sessionId":"s",
         "title":"Test","catalogId":"panel","catalogVersion":1,"definitionRevision":1,"metadataVersion":3,
         "serverTime":1000,"summary":{},"createdAt":"2026-01-01T00:00:00Z",
         "preference":{"placement":"automatic","preferenceVersion":0},
         "lifecycle":{"taskState":"\(state.rawValue)","mode":"run","expectedUpdateIntervalSeconds":15,
         "terminalAt":"2026-01-01T00:00:0\(order)Z","lostReason":"no_contact","lastObservedAt":\(observation),
         "lostAt":\(state == .completed ? #""2025-11-01T00:00:00Z""# : "null"),
         "expiresAt":"old","dismissAt":"old","dismissalPolicy":null}}
        """
        let metadata = try JSONDecoder().decode(PanelMetadata.self, from: Data(json.utf8))
        let fixture = try XCTUnwrap(PanelFixtures.load().all.first)
        return PanelTile(id: metadata.id, fixture: fixture, store: PanelStore(fixture: fixture), producer: nil,
                         agentID: "a", agentName: nil, sessionLabel: nil, definitionRevision: 1,
                         order: order, metadata: metadata)
    }
    @MainActor
    func testTaskSnapshotDoesNotReplaceLocalFormDraft() throws {
        let fixture = try XCTUnwrap(PanelFixtures.load().all.first)
        let store = PanelStore(fixture: fixture)
        let form = panelValue(at: "/form", in: store.state)
        store.replaceTask(.object(["items": .array([.string("a"), .string("b")])]))
        XCTAssertEqual(panelValue(at: "/form", in: store.state), form)
        XCTAssertEqual(panelValue(at: "/task/items", in: store.state), .array([.string("a"), .string("b")]))
    }
    private func baseline() -> PanelRelayState {
        var state = PanelRelayState(panelID: "panel-1", definitionRevision: 4)
        _ = state.apply(.snapshot(checkpoint(sequence: 1)))
        return state
    }
    private func checkpoint(epoch: String = "epoch-1", sequence: Int, observation: Int = 1) -> PanelRelaySnapshot {
        PanelRelaySnapshot(panelID: "panel-1", definitionRevision: 4, epoch: epoch, sequence: sequence,
            task: .object(["count": .number(1)]), observationVersion: observation)
    }
}
