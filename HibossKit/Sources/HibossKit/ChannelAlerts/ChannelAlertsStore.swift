// Account-scoped "handled" state of every bot channel's alerts, shared by the sidebar or session list and
// the channel screen. Marks are optimistic and revert, with an inline error, when the server refuses.
// Reloads on connect, on app activation and when a new alert message arrives. Display state only.
// Exports ChannelAlertsStore and the `channelAlerts` environment value.
// Dependencies: Observation, SwiftUI, ChannelAlertsServing, ChannelAlertEntry, BotEvent, HistoryMessage.

import Foundation
import Observation
import SwiftUI

@MainActor @Observable
public final class ChannelAlertsStore {
    public private(set) var entries: [String: ChannelAlertEntry] = [:]
    /// False until the first answer: until then the sidebar falls back to the latest alert it has.
    public private(set) var hasLoaded = false
    /// Alerts undone here whose write has not answered yet; they read unhandled at once.
    public private(set) var undone: Set<MessageID> = []
    /// Set when a write failed and was reverted; the screen shows it in place of a caption.
    public private(set) var writeError: String?
    @ObservationIgnored private var api: (any ChannelAlertsServing)?
    @ObservationIgnored private var generation = 0
    @ObservationIgnored private var pending: [String: Int] = [:]
    /// Writes started per channel, ever: a reload that began before a write must not overwrite it.
    @ObservationIgnored private var writesStarted: [String: Int] = [:]
    @ObservationIgnored private var loadTask: Task<Void, Never>?
    @ObservationIgnored private var loadedAt: Date?
    @ObservationIgnored private var seenAlerts: Set<MessageID> = []

    public init(api: (any ChannelAlertsServing)? = nil, entries: [ChannelAlertEntry] = []) {
        self.api = api
        self.entries = Dictionary(entries.map { ($0.sessionID, $0) }, uniquingKeysWith: { _, last in last })
        hasLoaded = !entries.isEmpty
    }

    public var isAvailable: Bool { api != nil }

    public func connect(api: (any ChannelAlertsServing)?) {
        disconnect()
        self.api = api
        refresh()
    }

    public func disconnect() {
        generation += 1
        loadTask?.cancel()
        loadTask = nil
        api = nil
        entries = [:]
        hasLoaded = false
        undone = []
        writeError = nil
        pending = [:]
        writesStarted = [:]
        loadedAt = nil
        seenAlerts = []
    }

    // MARK: Reads

    public func entry(sessionID: String) -> ChannelAlertEntry? { entries[sessionID] }

    public func isHandled(_ event: BotEvent, sessionID: String) -> Bool {
        guard event.kind == .alert, !undone.contains(event.id) else { return false }
        return entries[sessionID]?.isHandled(event.id, time: event.time) == true
    }

    public func latestUnhandled(sessionID: String) -> ChannelLatestAlert? {
        entries[sessionID]?.latestUnhandled
    }

    public func hasUnhandled(sessionID: String) -> Bool {
        guard let entry = entries[sessionID] else { return false }
        return entry.unhandled > 0 || entry.latestUnhandled != nil
    }

    // MARK: Loading

    /// Starts a reload; a reload already waiting is replaced, so a burst of arrivals asks once.
    public func refresh(after delay: Duration = .zero) {
        guard api != nil else { return }
        loadTask?.cancel()
        loadTask = Task { [weak self] in
            if delay > .zero { try? await Task.sleep(for: delay) }
            guard !Task.isCancelled else { return }
            await self?.load()
        }
    }

    public func load() async {
        guard let api else { return }
        let account = generation
        let started = Date()
        let writesBefore = writesStarted
        do {
            let loaded = try await api.channelAlerts()
            guard account == generation, !Task.isCancelled else { return }
            var next = Dictionary(loaded.map { ($0.sessionID, $0) }, uniquingKeysWith: { _, last in last })
            // A channel written since this reload began (or still writing) keeps what the boss just did.
            for (session, count) in writesStarted where count != writesBefore[session] || (pending[session] ?? 0) > 0 {
                next[session] = entries[session]
            }
            entries = next
            hasLoaded = true
            loadedAt = started
        } catch {
            // Keep the last good state; the next activation or arrival tries again.
        }
    }

    /// Reloads when an alert newer than the last load shows up in the loaded messages.
    public func noteMessages(_ messages: [HistoryMessage]) {
        guard let loadedAt else { return }
        var fresh = false
        for message in messages where Self.isAlert(message) && !seenAlerts.contains(message.id) {
            seenAlerts.insert(message.id)
            if (ISODate.parse(message.createdAt) ?? .distantPast) > loadedAt.addingTimeInterval(-5) { fresh = true }
        }
        if fresh { refresh(after: .milliseconds(500)) }
    }

    // MARK: Write bookkeeping (ChannelAlertsStore+Writes.swift)

    var currentAPI: (any ChannelAlertsServing)? { api }

    func apply(_ entry: ChannelAlertEntry, removingUndone ids: [MessageID] = [], addingUndone added: [MessageID] = []) {
        writeError = nil
        entries[entry.sessionID] = entry
        undone.subtract(ids)
        undone.formUnion(added)
    }

    func restore(_ entry: ChannelAlertEntry?, sessionID: String) { entries[sessionID] = entry }

    func clearUndone() { undone = [] }

    func removeUndone(_ ids: [MessageID]) { undone.subtract(ids) }

    func fail(_ message: String) { writeError = message }

    /// Counts the write in flight and returns the account it belongs to.
    func beginWrite(_ sessionID: String) -> Int {
        pending[sessionID, default: 0] += 1
        writesStarted[sessionID, default: 0] += 1
        return generation
    }

    /// False when the account changed while the write was out: its answer is dropped.
    func finishWrite(_ sessionID: String, account: Int) -> Bool {
        guard account == generation else { return false }
        pending[sessionID] = max(0, (pending[sessionID] ?? 1) - 1)
        return true
    }

    /// No other write of the channel is still out, so its answer is the whole truth.
    func isSettled(_ sessionID: String) -> Bool { (pending[sessionID] ?? 0) == 0 }

    /// The server's alert rule: a stamped alert, or an unstamped webhook message of high or critical priority.
    public nonisolated static func isAlert(_ message: HistoryMessage) -> Bool {
        if let stamped = message.metadata?.channelClass { return stamped.kind == .alert }
        guard message.metadata?.source == "webhook" else { return false }
        return ["high", "critical"].contains(message.priority.lowercased())
    }
}

private struct ChannelAlertsKey: EnvironmentKey {
    static let defaultValue: ChannelAlertsStore? = nil
}

extension EnvironmentValues {
    public var channelAlerts: ChannelAlertsStore? {
        get { self[ChannelAlertsKey.self] }
        set { self[ChannelAlertsKey.self] = newValue }
    }
}
