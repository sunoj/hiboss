// What the iPhone app and the HiBoss Watch app exchange over WatchConnectivity.
// Exports WatchDecision, WatchSnapshot, WatchSubmit, WatchOutcome and WatchWire (dictionary keys,
// size limits and JSON coding); WatchMessage.swift holds the message types.
// Compiled into both apps; depends only on Foundation.

import Foundation

/// One open decision as the Watch shows it. The iPhone derives it from the server's
/// required inputs; the Watch never reads the server.
struct WatchDecision: Codable, Equatable, Identifiable, Sendable {
    enum Kind: String, Codable, Sendable {
        /// Answered on the Watch by choosing one of `options`.
        case choice
        /// A typed reply or a form: shown on the Watch, answered on the iPhone.
        case text, form
    }

    let id: String
    let title: String
    /// The start of the ask's Markdown body, at most `WatchWire.excerptLimit` characters.
    let excerpt: String?
    let options: [String]
    let defaultOption: String?
    let deadline: Date?
    /// High or critical priority.
    let urgent: Bool
    /// "Agent · project/branch", as the iPhone's Home rows show it.
    let origin: String
    let kind: Kind
}

/// The iPhone's view of open decisions at `generatedAt`; the Watch shows its age.
struct WatchSnapshot: Codable, Equatable, Sendable {
    let decisions: [WatchDecision]
    let generatedAt: Date
    /// False while the iPhone has no connected account (signed out or in the demo).
    let connected: Bool
}

/// The Watch's answer. A repeated `requestID` returns the first outcome instead of answering twice.
struct WatchSubmit: Codable, Equatable, Sendable {
    let requestID: String
    let messageID: String
    let choice: String
}

/// How a decision closed before this answer: who answered and with what, when the server says.
struct WatchClosure: Codable, Equatable, Sendable {
    /// The recorded answer; nil when the decision closed unanswered.
    let answer: String?
    /// The device the answer came from, such as "iPhone" or "Mac mini".
    let device: String?
    /// The server took the default when the deadline passed: not an answer from the boss.
    let automatic: Bool
}

enum WatchOutcome: Codable, Equatable, Sendable {
    /// The server accepted the answer.
    case sent
    /// The decision was already answered, expired or withdrawn; this request sent nothing.
    /// A repeat of a request whose first reply was lost also lands here, with its own answer.
    case closed(WatchClosure?)
    /// Another answer to this decision is in flight on the iPhone; nothing was sent.
    case busy
    /// The iPhone has no connected account; nothing was sent.
    case signedOut
    /// Sending failed before the server could record it; the Watch may retry with the same request.
    case failed(String)
    /// Sending failed after the answer may have reached the server. The Watch says it is not
    /// confirmed, and its retry with the same request checks the decision before sending.
    case unconfirmed
}

enum WatchWire {
    static let kindKey = "kind"
    static let payloadKey = "payload"
    static let snapshotKey = "snapshot"
    /// A reply that carries no payload: the request could not be read or the load failed.
    static let errorKey = "error"
    static let excerptLimit = 600
    /// A message's details sent to the Watch; keeps a reply well under WatchConnectivity's limit.
    static let contentLimit = 8_000
    /// Keeps the application context well under WatchConnectivity's size limit.
    static let decisionLimit = 20

    enum Kind: String {
        case submit, refresh, message
    }

    /// Trimmed text, cut at `limit` characters with an ellipsis; nil when empty.
    static func clip(_ text: String?, to limit: Int) -> String? {
        guard let text = text?.trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty else { return nil }
        return text.count <= limit ? text : String(text.prefix(limit)) + "…"
    }

    static func encode<Value: Encodable>(_ value: Value) throws -> Data {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .millisecondsSince1970
        return try encoder.encode(value)
    }

    static func decode<Value: Decodable>(_ type: Value.Type, from data: Data) throws -> Value {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .millisecondsSince1970
        return try decoder.decode(type, from: data)
    }
}
