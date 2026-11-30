// Per-boss notify level for one integration channel: GET/PUT /api/sessions/{id}/notify.
// Exports ChannelNotifyLevel, ChannelNotifyServing and the HibossAPI calls.
// The server answers 404 for a session that is not an integration channel.
// Dependencies: HibossAPI request helpers.

import Foundation

public enum ChannelNotifyLevel: String, Codable, CaseIterable, Sendable {
    /// Push every event.
    case all
    /// Push only warning and critical events; the default.
    case alerts
    /// Never push; events still appear in the channel.
    case off

    public static let `default`: ChannelNotifyLevel = .alerts

    public var title: String {
        switch self {
        case .all: kitL("All events")
        case .alerts: kitL("Alerts only")
        case .off: kitL("Off")
        }
    }
}

public protocol ChannelNotifyServing: Sendable {
    func channelNotifyLevel(sessionID: String) async throws -> ChannelNotifyLevel
    @discardableResult
    func setChannelNotifyLevel(_ level: ChannelNotifyLevel, sessionID: String) async throws -> ChannelNotifyLevel
}

extension HibossAPI: ChannelNotifyServing {
    public func channelNotifyLevel(sessionID: String) async throws -> ChannelNotifyLevel {
        try await decode(NotifyBody.self, from: notifyURL(sessionID), context: "channel notify level").level
    }

    /// Returns the level the server stored.
    @discardableResult
    public func setChannelNotifyLevel(_ level: ChannelNotifyLevel, sessionID: String) async throws -> ChannelNotifyLevel {
        var request = authorizedRequest(url: notifyURL(sessionID), method: "PUT")
        request.httpBody = try JSONEncoder().encode(NotifyBody(level: level))
        let data = try await validatedData(for: request)
        do {
            return try decoder.decode(NotifyBody.self, from: data).level
        } catch {
            throw HibossAPIError.decodingFailed(context: "channel notify level",
                                                body: String(data: data, encoding: .utf8) ?? "<non-text>")
        }
    }

    private func notifyURL(_ sessionID: String) -> URL {
        config.serverURL.appending(path: "api/sessions").appendingPathComponent(sessionID)
            .appendingPathComponent("notify")
    }
}

private struct NotifyBody: Codable {
    let level: ChannelNotifyLevel
}
