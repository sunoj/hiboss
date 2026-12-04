// An in-memory ChannelAlertsServing with the server's rules (per-id marks, the "mark all" watermark,
// undo below the watermark, the 99 cap), for the apps' demo modes and tests. Exports LocalChannelAlertsService.
// Dependencies: Foundation, ChannelAlertEntry, HistoryMessage, ChannelAlertsStore.isAlert, BotEvent.

import Foundation

public actor LocalChannelAlertsService: ChannelAlertsServing {
    public struct Alert: Sendable, Equatable {
        public let id: MessageID
        public let title: String
        public let severity: BotSeverity
        public let time: Date

        public init(id: MessageID, title: String, severity: BotSeverity, time: Date) {
            self.id = id
            self.title = title
            self.severity = severity
            self.time = time
        }
    }

    /// Alerts per channel; a channel with none still answers with an empty entry.
    private var alerts: [String: [Alert]]
    private var handled: [String: Set<MessageID>] = [:]
    private var watermark: [String: Date] = [:]
    /// When set, every write fails with this error (to show the revert).
    private var failure: (any Error)?

    public init(alerts: [String: [Alert]]) {
        self.alerts = alerts
    }

    /// The alerts of `messages` grouped by session, read the way the server reads them.
    public init(messages: [HistoryMessage], channels: Set<String>) {
        var grouped: [String: [Alert]] = Dictionary(uniqueKeysWithValues: channels.map { ($0, []) })
        for message in messages where ChannelAlertsStore.isAlert(message) {
            let session = SessionGrouping.sessionKey(for: message)
            guard channels.contains(session) else { continue }
            let event = BotEvent(message: message)
            grouped[session, default: []].append(Alert(id: message.id, title: event.title,
                                                       severity: event.severity ?? .warning, time: event.time))
        }
        alerts = grouped
    }

    public func failWrites(with error: (any Error)?) { failure = error }

    /// A new alert arrives (demo producers and tests).
    public func add(_ alert: Alert, sessionID: String) { alerts[sessionID, default: []].append(alert) }

    public func channelAlerts() async throws -> [ChannelAlertEntry] {
        alerts.keys.sorted().map(entry)
    }

    public func markChannelAlertHandled(_ messageID: MessageID, sessionID: String) async throws -> ChannelAlertEntry {
        _ = try alert(messageID, sessionID)
        handled[sessionID, default: []].insert(messageID)
        return entry(sessionID)
    }

    public func markAllChannelAlertsHandled(sessionID: String) async throws -> ChannelAlertEntry {
        if let failure { throw failure }
        guard let newest = alerts[sessionID]?.map(\.time).max() else { return entry(sessionID) }
        watermark[sessionID] = max(watermark[sessionID] ?? newest, newest)
        handled[sessionID] = handled[sessionID]?.filter { id in
            (alerts[sessionID]?.first { $0.id == id }?.time ?? .distantPast) > newest
        }
        return entry(sessionID)
    }

    public func unmarkChannelAlertHandled(_ messageID: MessageID, sessionID: String) async throws -> ChannelAlertEntry {
        let target = try alert(messageID, sessionID)
        if let through = watermark[sessionID], target.time <= through {
            let older = (alerts[sessionID] ?? []).filter { $0.time < target.time }.map(\.time).max()
            let between = (alerts[sessionID] ?? []).filter {
                $0.time > (older ?? .distantPast) && $0.time <= through && $0.id != messageID
            }
            handled[sessionID, default: []].formUnion(between.map(\.id))
            watermark[sessionID] = older
        }
        handled[sessionID]?.remove(messageID)
        return entry(sessionID)
    }

    private func alert(_ id: MessageID, _ sessionID: String) throws -> Alert {
        if let failure { throw failure }
        guard let alert = alerts[sessionID]?.first(where: { $0.id == id }) else {
            throw HibossAPIError.requestFailed(status: 404, message: "")
        }
        return alert
    }

    private func entry(_ sessionID: String) -> ChannelAlertEntry {
        let through = watermark[sessionID]
        let marked = handled[sessionID] ?? []
        let open = (alerts[sessionID] ?? []).filter { alert in
            !marked.contains(alert.id) && through.map { alert.time > $0 } != false
        }.filter { $0.time > Date().addingTimeInterval(-7 * 86_400) }.sorted { $0.time > $1.time }
        let visible = marked.filter { id in
            guard let through else { return true }
            return (alerts[sessionID]?.first { $0.id == id }?.time ?? .distantPast) > through
        }
        return ChannelAlertEntry(
            sessionID: sessionID, handledThrough: through.map(ISODate.string(from:)), handled: visible,
            unhandled: min(99, open.count),
            // Like the server: only an alert from the last day becomes the row caption.
            latestUnhandled: open.first.flatMap { $0.time > Date().addingTimeInterval(-86_400) ? $0 : nil }.map {
                ChannelLatestAlert(id: $0.id, title: $0.title, severity: $0.severity,
                                   createdAt: ISODate.string(from: $0.time))
            })
    }
}
