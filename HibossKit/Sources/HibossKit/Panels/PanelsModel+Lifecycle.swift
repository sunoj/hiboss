// Projects lifecycle, freshness, and placement into native panel walls.
// Exports filtered tiles and relay reconciliation for PanelsModel.
// Dependencies: server checkpoint deadlines, PanelRelayConnection, and tile metadata.

import Foundation

extension PanelsModel {
    public var visibleTiles: [PanelTile] { tiles(in: section) }

    public var nowTiles: [PanelTile] { tiles(in: .now) }
    /// Today's panels: the wall's Now without lost or superseded ones. A lost panel is clean-up, not
    /// work in progress; it waits in Watching for acknowledgement and never crowds Today. A pinned
    /// superseded attempt stays on the wall only.
    public var todayTiles: [PanelTile] {
        nowTiles.filter { $0.lifecycle.taskState != .lost && !$0.isSuperseded }
    }
    /// Panels that want the boss: open input or a failure to acknowledge. Lost panels are not counted.
    public var needsLookCount: Int {
        nowTiles.filter { tile in
            guard case let .now(group) = placement(tile), tile.lifecycle.taskState != .lost else { return false }
            return group == .needsInput || tile.needsAcknowledgement
        }.count
    }
    private func placement(_ tile: PanelTile) -> PanelWallPlace {
        let deadline = tile.metadata?.finalSnapshot?.visibleUntil ?? relayStates[tile.id]?.checkpoint?.visibleUntil
        if tile.preference.placement == .automatic, let until = panelDate(deadline), until <= serverNow(for: tile.id) {
            return tile.lifecycle.taskState.isEnded ? .ended : .archived
        }
        return PanelWall.place(tile, pendingRequests: pendingCount(for: tile, blockingOnly: true))
    }

    public func tiles(in section: PanelWallSection) -> [PanelTile] {
        switch section {
        case .now:
            return tiles.compactMap { tile -> (PanelWallGroup, PanelTile)? in
                guard case let .now(group) = placement(tile) else { return nil }
                return (group, tile)
            }.sorted { ($0.0.rawValue, $0.1.order) < ($1.0.rawValue, $1.1.order) }.map { $0.1 }
        case .needsInput:
            // Every open request, optional or blocking: this filter is where an optional
            // questionnaire is found (docs/live-panels/questionnaires.md). Manual archive hides the card.
            return tiles.filter { pendingCount(for: $0) > 0 && $0.preference.placement != .archived }
                .sorted { $0.order < $1.order }
        case .archived: return tiles.filter { placement($0) == .archived }
        case .ended:
            return tiles.filter { placement($0) == .ended }
                .sorted { endingRank($0) < endingRank($1) }
        }
    }

    private func endingRank(_ tile: PanelTile) -> (Double, Int) {
        let date = tile.lifecycle.endingDate ?? .distantPast
        return (-date.timeIntervalSince1970, tile.order)
    }

    public func acknowledgeAll() async {
        for tile in nowTiles where tile.needsAcknowledgement {
            await setPreference(tile, acknowledge: true)
        }
    }

    public func markSeen(_ tile: PanelTile) async {
        guard let current = tiles.first(where: { $0.id == tile.id }), current.lifecycle.taskState.isEnded,
              let version = tile.metadata?.metadataVersion, current.metadata?.metadataVersion == version,
              current.preference.seenTerminalVersion != version else { return }
        await setPreference(current, seen: version)
    }

    public func serverNow(for id: String) -> Date {
        serverClocks[id].map { $0.server.addingTimeInterval(ProcessInfo.processInfo.systemUptime - $0.uptime) } ?? now
    }

    /// Server time now, projected from the most recently received panel payload; nil before any
    /// payload carried a server time (then callers fall back to the device clock).
    public var observedServerNow: Date? {
        serverClocks.values.max { $0.uptime < $1.uptime }
            .map { $0.server.addingTimeInterval(ProcessInfo.processInfo.systemUptime - $0.uptime) }
    }

    /// A received projection establishes coverage even when its producer is stale or offline.
    /// Losing the relay makes the projection unknown until a new snapshot arrives.
    public func hasPanelCoverage(for tile: PanelTile) -> Bool {
        if tile.lifecycle.taskState != .running { return true }
        if tile.agentID == nil { return lastUpdated[tile.id] != nil }
        return liveSubscriptions.contains(tile.id) && relayStates[tile.id]?.checkpoint != nil
    }

    public var hasCompleteCoverage: Bool {
        loadState == .loaded && !isFetching && tiles.allSatisfy { hasPanelCoverage(for: $0) }
            && hasCompleteQuestionnaires && questionnaireError == nil
    }

    /// Ordinary reads keep the last complete display; relay invalidations revoke it immediately.
    public var hasDisplayCoverage: Bool {
        hasCompleteCoverage || (retainedRefreshCoverage && (isFetching || isLoadingQuestions)
            && failureMessage == nil && tiles.allSatisfy { hasPanelCoverage(for: $0) })
    }

    /// The questionnaire check is current, or a routine refresh is re-reading a check that was.
    public var hasQuestionnaireDisplayCoverage: Bool {
        questionnaireError == nil && (hasCompleteQuestionnaires
            || (retainedQuestionnaireCoverage && (isFetching || isLoadingQuestions) && failureMessage == nil))
    }

    func reportPanelCoverage() {
        let complete = loadState == .loaded && !isFetching
            && tiles.allSatisfy { hasPanelCoverage(for: $0) }
        guard complete != reportedPanelCoverage else { return }
        reportedPanelCoverage = complete
        if complete { StartupLog.record("panel coverage complete", count: tiles.count) }
    }

    public func observationTimeline(for tile: PanelTile) -> PanelMiniChart? {
        let published = panelDate(tile.metadata?.createdAt)
        let observed = lastObservation(for: tile)
        guard published != nil || observed != nil else { return nil }
        return .timeline(published: published, observed: observed)
    }

    private func lastObservation(for tile: PanelTile) -> Date? {
        let checkpoint = tile.metadata?.finalSnapshot ?? relayStates[tile.id]?.checkpoint
        let recorded = panelDate(tile.lifecycle.lastObservedAt)
        let received = panelDate(checkpoint?.lastObservedAt)
        return [recorded, received].compactMap { $0 }.max() ?? lastUpdated[tile.id]
    }

    public func freshness(for tile: PanelTile, at reference: Date? = nil) -> PanelFreshnessPhrase {
        let checkpoint = tile.metadata?.finalSnapshot ?? relayStates[tile.id]?.checkpoint
        let published = panelDate(tile.metadata?.createdAt)
        let observed = lastObservation(for: tile)
        let state = tile.lifecycle.taskState
        if wallHasConnected && !isWallConnected {
            if let date = observed ?? published { return .asOf(date) }
        }
        if state.isEnded {
            if tile.isSuperseded { return .superseded(tile.lifecycle.endingDate) }
            let noContact = state == .lost && tile.lifecycle.lostReason == "no_contact"
            return .ended(state, noContact ? observed ?? published : tile.lifecycle.endingDate)
        }
        if state == .paused { return .paused(observed) }
        guard let observed else { return .waitingForFirstUpdate(published: published) }
        let anchor = serverClocks[tile.id]
        let now = reference.map { date in
            anchor.map { $0.server.addingTimeInterval(date.timeIntervalSince($0.wall)) } ?? date
        } ?? serverNow(for: tile.id)
        if tile.agentID == nil {
            return now.timeIntervalSince(observed) < 5 ? .updated(observed) : .quiet(since: observed)
        }
        // Without a receiving subscription this client is offline for the card: it shows what it
        // last saw ("as of"), never "Updated" from an unexpired lease, nor a producer silence it
        // cannot observe ("No update for").
        // The producer's declared interval decides how long an observation stays live: the server
        // sets `staleAt` from it. The lease is not consulted, because a periodic publisher releases
        // it after every update.
        guard liveSubscriptions.contains(tile.id) else { return .asOf(observed) }
        guard let stale = panelDate(checkpoint?.staleAt), stale > now else { return .quiet(since: observed) }
        return .updated(observed)
    }

    func startSubscriptions(config: ConnectionConfig) {
        for tile in tiles where tile.agentID != nil && !tile.lifecycle.taskState.isEnded && relayConnections[tile.id] == nil {
            let connection = PanelRelayConnection(config: config, panelID: tile.id) { [weak self] frame in
                self?.receive(frame, for: tile.id)
            } onDisconnect: { [weak self] in
                self?.liveSubscriptions.remove(tile.id)
                self?.reportPanelCoverage()
            }
            relayConnections[tile.id] = connection
            connection.start()
        }
    }

    public func receive(_ frame: PanelRelayFrame, for tileID: String) {
        if frame == .metadataChanged { reconcileSoon(); return }
        if frame == .subscriptionRevoked {
            liveSubscriptions.remove(tileID)
            reportPanelCoverage()
            relayConnections.removeValue(forKey: tileID)?.stop()
            reconcileSoon()
            return
        }
        guard let tile = tiles.first(where: { $0.id == tileID }), let revision = tile.definitionRevision,
              !tile.lifecycle.taskState.isEnded else { return }
        var state = relayStates[tileID] ?? PanelRelayState(panelID: tileID, definitionRevision: revision)
        let result = state.apply(frame)
        if result == .resyncRequired { relayConnections[tileID]?.requestSnapshot(); return }
        guard result == .installed || result == .applied else { return }
        if let checkpoint = state.checkpoint {
            serverClocks[tileID] = (Date(timeIntervalSince1970: Double(checkpoint.serverTime) / 1000), ProcessInfo.processInfo.systemUptime, Date())
        }
        relayStates[tileID] = state
        liveSubscriptions.insert(tileID)
        tile.store.replaceTask(state.task)
        reportPanelCoverage()
    }
}
