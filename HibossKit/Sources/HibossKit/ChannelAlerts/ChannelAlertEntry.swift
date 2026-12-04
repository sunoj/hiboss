// Per-boss "handled" state of one bot channel's alerts, as GET /api/boss/channel-alerts and the
// /api/sessions/{id}/alerts/handled writes return it. Exports ChannelAlertEntry, ChannelLatestAlert,
// ChannelAlertsServing and the HibossAPI calls. Display state only: notifications never change.
// Dependencies: Foundation, HibossAPI request helpers, ISODate, MessageID, BotSeverity.

import Foundation

public struct ChannelLatestAlert: Codable, Equatable, Sendable {
    public let id: MessageID
    public let title: String
    public let severity: BotSeverity
    public let createdAt: String

    public init(id: MessageID, title: String, severity: BotSeverity, createdAt: String) {
        self.id = id
        self.title = title
        self.severity = severity
        self.createdAt = createdAt
    }

    private enum CodingKeys: String, CodingKey { case id, title, severity, createdAt = "created_at" }
}

public struct ChannelAlertEntry: Codable, Equatable, Sendable {
    public let sessionID: String
    /// Every alert that arrived at or before this instant is handled ("Mark all handled").
    public var handledThrough: String?
    /// Alerts marked one by one, newer than the watermark.
    public var handled: Set<MessageID>
    /// Unhandled alerts of the last 7 days, at most 99.
    public var unhandled: Int
    public var latestUnhandled: ChannelLatestAlert?

    public init(sessionID: String, handledThrough: String? = nil, handled: Set<MessageID> = [],
                unhandled: Int = 0, latestUnhandled: ChannelLatestAlert? = nil) {
        self.sessionID = sessionID
        self.handledThrough = handledThrough
        self.handled = handled
        self.unhandled = unhandled
        self.latestUnhandled = latestUnhandled
    }

    private enum CodingKeys: String, CodingKey {
        case sessionID = "session_id", handledThrough = "handled_through", handled, unhandled
        case latestUnhandled = "latest_unhandled"
    }

    /// Whether the alert `id` that arrived at `time` is handled.
    public func isHandled(_ id: MessageID, time: Date) -> Bool {
        if handled.contains(id) { return true }
        guard let handledThrough, let through = ISODate.parse(handledThrough) else { return false }
        return time <= through
    }
}

public protocol ChannelAlertsServing: Sendable {
    func channelAlerts() async throws -> [ChannelAlertEntry]
    func markChannelAlertHandled(_ messageID: MessageID, sessionID: String) async throws -> ChannelAlertEntry
    func markAllChannelAlertsHandled(sessionID: String) async throws -> ChannelAlertEntry
    func unmarkChannelAlertHandled(_ messageID: MessageID, sessionID: String) async throws -> ChannelAlertEntry
}

extension HibossAPI: ChannelAlertsServing {
    public func channelAlerts() async throws -> [ChannelAlertEntry] {
        struct Body: Decodable { let channels: [ChannelAlertEntry] }
        let url = config.serverURL.appending(path: "api/boss/channel-alerts")
        return try await decode(Body.self, from: url, context: "channel alerts").channels
    }

    public func markChannelAlertHandled(_ messageID: MessageID, sessionID: String) async throws -> ChannelAlertEntry {
        try await alertWrite("POST", handledURL(sessionID), body: ["message_id": messageID.rawValue])
    }

    public func markAllChannelAlertsHandled(sessionID: String) async throws -> ChannelAlertEntry {
        struct All: Encodable { let all = true }
        return try await alertWrite("POST", handledURL(sessionID), body: All())
    }

    public func unmarkChannelAlertHandled(_ messageID: MessageID, sessionID: String) async throws -> ChannelAlertEntry {
        try await alertWrite("DELETE", handledURL(sessionID).appendingPathComponent(messageID.rawValue), body: nil)
    }

    private func handledURL(_ sessionID: String) -> URL {
        config.serverURL.appending(path: "api/sessions").appendingPathComponent(sessionID)
            .appendingPathComponent("alerts").appendingPathComponent("handled")
    }

    private func alertWrite(_ method: String, _ url: URL, body: (any Encodable)?) async throws -> ChannelAlertEntry {
        var request = authorizedRequest(url: url, method: method)
        if let body { request.httpBody = try JSONEncoder().encode(body) }
        let data = try await validatedData(for: request)
        do {
            return try decoder.decode(ChannelAlertEntry.self, from: data)
        } catch {
            throw HibossAPIError.decodingFailed(context: "channel alerts",
                                                body: String(data: data, encoding: .utf8) ?? "<non-text>")
        }
    }
}
