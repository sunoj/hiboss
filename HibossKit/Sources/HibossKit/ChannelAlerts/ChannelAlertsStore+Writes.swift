// The optimistic writes of ChannelAlertsStore: mark (every member of a folded row), undo, and mark all.
// Each shows at once; the server's entry replaces the guess when the channel's last write answers, and a
// refused write is reverted with an inline error. Dependencies: ChannelAlertsStore, ChannelAlertsServing.

import Foundation

extension ChannelAlertsStore {
    /// Marks every alert of `events` that is not handled yet.
    public func mark(_ events: [BotEvent], sessionID: String) async {
        let ids = events.filter { $0.kind == .alert && $0.isMarkable && !isHandled($0, sessionID: sessionID) }.map(\.id)
        guard let api = currentAPI, !ids.isEmpty else { return }
        let previous = entries[sessionID]
        var entry = previous ?? ChannelAlertEntry(sessionID: sessionID)
        entry.handled.formUnion(ids)
        entry.unhandled = max(0, entry.unhandled - ids.count)
        if let latest = entry.latestUnhandled, ids.contains(latest.id) { entry.latestUnhandled = nil }
        apply(entry, removingUndone: ids)
        await write(sessionID: sessionID, undone: [], revert: { store in
            store.restore(previous, sessionID: sessionID)
        }) { try await Self.each(ids) { try await api.markChannelAlertHandled($0, sessionID: sessionID) } }
    }

    /// Undoes `events` (a row's members) that are handled.
    public func unmark(_ events: [BotEvent], sessionID: String) async {
        let handled = events.filter { isHandled($0, sessionID: sessionID) }
        let ids = handled.map(\.id)
        guard let api = currentAPI, !ids.isEmpty else { return }
        let previous = entries[sessionID]
        var entry = previous ?? ChannelAlertEntry(sessionID: sessionID)
        entry.handled.subtract(ids)
        entry.unhandled = min(99, entry.unhandled + ids.count)
        if let newest = handled.max(by: { $0.time < $1.time }),
           entry.latestUnhandled.flatMap({ ISODate.parse($0.createdAt) }).map({ newest.time > $0 }) ?? true {
            entry.latestUnhandled = ChannelLatestAlert(id: newest.id, title: newest.title,
                                                       severity: newest.severity ?? .warning,
                                                       createdAt: ISODate.string(from: newest.time))
        }
        apply(entry, addingUndone: ids)
        await write(sessionID: sessionID, undone: ids, revert: { store in
            store.restore(previous, sessionID: sessionID)
        }) { try await Self.each(ids) { try await api.unmarkChannelAlertHandled($0, sessionID: sessionID) } }
    }

    /// Everything that has arrived is handled; the server sets the exact watermark.
    public func markAll(sessionID: String) async {
        guard let api = currentAPI else { return }
        let previous = entries[sessionID]
        var entry = previous ?? ChannelAlertEntry(sessionID: sessionID)
        entry.handledThrough = ISODate.string(from: Date())
        entry.handled = []
        entry.unhandled = 0
        entry.latestUnhandled = nil
        apply(entry, removingUndone: [])
        clearUndone()
        await write(sessionID: sessionID, undone: [], revert: { store in
            store.restore(previous, sessionID: sessionID)
        }) { try await api.markAllChannelAlertsHandled(sessionID: sessionID) }
    }

    /// One request per id, in order; the last answer is the channel's entry.
    private static func each(_ ids: [MessageID],
                             _ send: (MessageID) async throws -> ChannelAlertEntry) async throws -> ChannelAlertEntry? {
        var answer: ChannelAlertEntry?
        for id in ids { answer = try await send(id) }
        return answer
    }

    /// Runs `send`; on failure reverts, explains and reloads. `undone` leaves the pending set either way.
    private func write(sessionID: String, undone: [MessageID], revert: (ChannelAlertsStore) -> Void,
                       send: () async throws -> ChannelAlertEntry?) async {
        let account = beginWrite(sessionID)
        let answer: ChannelAlertEntry?
        do {
            answer = try await send()
        } catch {
            guard finishWrite(sessionID, account: account) else { return }
            revert(self)
            removeUndone(undone)
            fail(kitL("Couldn't save the handled state. Try again."))
            refresh()
            return
        }
        guard finishWrite(sessionID, account: account) else { return }
        removeUndone(undone)
        if let answer, isSettled(sessionID) { restore(answer, sessionID: sessionID) }
    }
}

extension ChannelAlertsStore {
    /// The Handled control of an alert row: handled when every alert of the fold is; marks every member.
    public func handling(for group: BotFoldGroup, sessionID: String) -> BotRowHandling? {
        let alerts = group.events.filter { $0.kind == .alert && $0.isMarkable }
        guard isAvailable, group.latest.kind == .alert, !alerts.isEmpty else { return nil }
        return BotRowHandling(
            isHandled: alerts.allSatisfy { isHandled($0, sessionID: sessionID) },
            onMark: { [weak self] in Task { await self?.mark(alerts, sessionID: sessionID) } },
            onUndo: { [weak self] in Task { await self?.unmark(alerts, sessionID: sessionID) } })
    }

    /// Whether "Mark all handled" has anything to do: the server's count, or a loaded alert not handled.
    /// Unhandled alerts the server counts (last 7 days) that are not among the loaded `events`:
    /// they sit below the loaded page, where no row offers Handled.
    public func earlierUnhandled(sessionID: String, loaded events: [BotEvent], now: Date = .now) -> Int {
        guard let entry = entries[sessionID], entry.unhandled > 0 else { return 0 }
        let window = now.addingTimeInterval(-7 * 86_400)
        let loaded = events.filter {
            $0.kind == .alert && $0.isMarkable && $0.time >= window && !isHandled($0, sessionID: sessionID)
        }.count
        return max(0, entry.unhandled - loaded)
    }

    public func hasUnhandled(sessionID: String, events: [BotEvent]) -> Bool {
        hasUnhandled(sessionID: sessionID)
            || events.contains { $0.kind == .alert && $0.isMarkable && !isHandled($0, sessionID: sessionID) }
    }
}
