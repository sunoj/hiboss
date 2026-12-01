// Typed failures of the channel-template endpoints, read from the HTTP status and the body's
// `reason`: propose's nothing_repeats (404), unavailable (503) and daily_limit (429); a stale
// activation's changed (409) and a full channel's too_many_templates (409); viewer writes (403).
// Exports ChannelTemplateError and ChannelTemplateLimits. Dependencies: Foundation, kitL.

import Foundation

public enum ChannelTemplateError: Error, Equatable, LocalizedError, Sendable {
    /// No shape in the last 200 messages has at least 3 embeds.
    case nothingRepeats
    /// No Typesafe key on the server, or the lookup failed.
    case unavailable
    /// The channel used its suggestions for today.
    case dailyLimit
    /// The channel already holds the most templates it may (8 active, 32 in all).
    case tooManyTemplates
    /// The template changed since it was read (`if_updated_at` did not match).
    case changed
    /// Only admins and managers may change templates.
    case forbidden
    case notFound
    /// The server rejected the spec; `message` is its explanation when it sent one.
    case invalid(String)
    case failed(status: Int)

    public init(status: Int, body: Data) {
        let reply = try? JSONDecoder().decode(Reply.self, from: body)
        switch (status, reply?.reason) {
        case (404, "nothing_repeats"): self = .nothingRepeats
        case (404, _): self = .notFound
        case (503, _): self = .unavailable
        case (429, _): self = .dailyLimit
        case (409, "changed"): self = .changed
        case (409, "too_many_templates"): self = .tooManyTemplates
        case (403, _): self = .forbidden
        case (400, _), (422, _): self = .invalid(reply?.error ?? reply?.message ?? "")
        default: self = .failed(status: status)
        }
    }

    public var errorDescription: String? {
        switch self {
        case .nothingRepeats: kitL("Nothing repeats enough yet.")
        case .unavailable: kitL("Unavailable: the server has no Typesafe key. You can still write one by hand.")
        case .dailyLimit: kitL("Used 8 suggestions today. Try tomorrow, or write one by hand.")
        case .tooManyTemplates: kitL("This channel has as many tracked events as it can hold. Turn one off or delete one first.")
        case .changed: kitL("This tracked event changed in the meantime. Showing the newer version.")
        case .forbidden: kitL("Only an admin or manager can change tracked events.")
        case .notFound: kitL("This tracked event no longer exists.")
        case let .invalid(message):
            message.isEmpty ? kitL("The server did not accept this tracked event.") : message
        case let .failed(status): kitL("Server request failed (HTTP \(status)).")
        }
    }

    private struct Reply: Decodable {
        let reason: String?
        let error: String?
        let message: String?
    }
}

/// The server's limits on templates, mirrored so the form can say what is wrong before saving.
public enum ChannelTemplateLimits {
    public static let activePerChannel = 8
    public static let totalPerChannel = 32
    public static let nameLength = 40
    public static let labelLength = 40
    public static let labelsPerList = 8
    public static let separators = 3
    public static let specBytes = 2048
    public static let decimals = 0...4
    public static let unitLength = 8
}
