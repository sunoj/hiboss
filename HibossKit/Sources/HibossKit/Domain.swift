// Domain contracts for message history, streamed options, and boss replies.
// Exports: message models, ConnectionConfig, and BossServing.
// Dependencies: Foundation Codable and async sequence primitives.

import Foundation

public struct MessageID: RawRepresentable, Codable, Hashable, Sendable,
    ExpressibleByStringLiteral, CustomStringConvertible {
    public let rawValue: String

    public init(rawValue: String) {
        self.rawValue = rawValue
    }

    public init(stringLiteral value: String) {
        self.rawValue = value
    }

    public var description: String { rawValue }
}

public struct OptionMessage: Codable, Identifiable, Equatable, Sendable {
    public let id: MessageID
    public let body: String
    public let agentName: String?
    public let metadata: MessageMetadata?
    public let expiresAt: String?
    public let sessionLabel: String?
    public let sessionBranch: String?

    enum CodingKeys: String, CodingKey {
        case id
        case body
        case agentName = "agent_name"
        case metadata
        case expiresAt = "expires_at"
        case sessionLabel = "session_label"
        case sessionBranch = "session_branch"
    }

    public init(
        id: MessageID,
        body: String,
        agentName: String? = nil,
        metadata: MessageMetadata? = nil,
        expiresAt: String? = nil,
        sessionLabel: String? = nil,
        sessionBranch: String? = nil
    ) {
        self.id = id
        self.body = body
        self.agentName = agentName
        self.metadata = metadata
        self.expiresAt = expiresAt
        self.sessionLabel = sessionLabel
        self.sessionBranch = sessionBranch
    }

    public var options: [String] {
        guard metadata?.isExpired != true else { return [] }
        return metadata?.options
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty } ?? []
    }

    /// Label of the option that fires automatically on timeout, if marked.
    public var defaultOption: String? { metadata?.defaultOption }

    public var content: String? { metadata?.richContent ?? metadata?.content }
    /// The details for plain-text surfaces: each message card becomes a one-line placeholder.
    public var plainContent: String? { content.map(MessageCardFences.plainText) }
    public var expirationDate: Date? { ISODate.parse(expiresAt) }
}

public struct HistoryMessage: Codable, Identifiable, Equatable, Sendable {
    public let id: MessageID
    public let body: String
    public let agentName: String?
    public let direction: String
    public let status: String
    public let priority: String
    public let channel: String?
    public let mode: String?
    /// Agent message type: `task_update`, `approval_request`, `text`, …
    public let type: String?
    /// Parent id when this message is a reply; a decision's answer is the reply
    /// whose `replyTo` equals the decision's id.
    public let replyTo: String?
    public let metadata: MessageMetadata?
    public let expiresAt: String?
    public let createdAt: String
    public let updatedAt: String?
    public let sessionId: String?
    /// Session a boss→agent reply is scoped to when `sessionId` is unset.
    public let targetSessionId: String?
    public let sessionLabel: String?
    public let sessionBranch: String?
    public let sessionStatus: String?

    enum CodingKeys: String, CodingKey {
        case id
        case body
        case agentName = "agent_name"
        case direction
        case status
        case priority
        case channel
        case mode
        case type
        case replyTo = "reply_to"
        case metadata
        case expiresAt = "expires_at"
        case createdAt = "created_at"
        case updatedAt = "updated_at"
        case sessionId = "session_id"
        case targetSessionId = "target_session_id"
        case sessionLabel = "session_label"
        case sessionBranch = "session_branch"
        case sessionStatus = "session_status"
    }

    public init(
        id: MessageID,
        body: String,
        agentName: String? = nil,
        direction: String,
        status: String,
        priority: String,
        channel: String? = nil,
        mode: String? = nil,
        type: String? = nil,
        replyTo: String? = nil,
        metadata: MessageMetadata? = nil,
        expiresAt: String? = nil,
        createdAt: String,
        updatedAt: String? = nil,
        sessionId: String? = nil,
        targetSessionId: String? = nil,
        sessionLabel: String? = nil,
        sessionBranch: String? = nil,
        sessionStatus: String? = nil
    ) {
        self.id = id
        self.body = body
        self.agentName = agentName
        self.direction = direction
        self.status = status
        self.priority = priority
        self.channel = channel
        self.mode = mode
        self.type = type
        self.replyTo = replyTo
        self.metadata = metadata
        self.expiresAt = expiresAt
        self.createdAt = createdAt
        self.updatedAt = updatedAt
        self.sessionId = sessionId
        self.targetSessionId = targetSessionId
        self.sessionLabel = sessionLabel
        self.sessionBranch = sessionBranch
        self.sessionStatus = sessionStatus
    }

    public var options: [String] {
        metadata?.options ?? []
    }

    /// Label of the option that fires automatically on timeout, if marked.
    public var defaultOption: String? { metadata?.defaultOption }

    public var content: String? { metadata?.richContent ?? metadata?.content }
    /// The details for plain-text surfaces: each message card becomes a one-line placeholder.
    public var plainContent: String? { content.map(MessageCardFences.plainText) }

    public var expirationDate: Date? { ISODate.parse(expiresAt) }
}

public enum ResolutionStatus: String, Codable, Equatable, Sendable {
    case replied
    case expired
}

public struct OptionResolution: Codable, Equatable, Sendable {
    public let id: MessageID
    public let status: ResolutionStatus
    /// The option text that was chosen, when the decision was answered.
    public let answer: String?
    /// Where the answer came from: "ios", "macos", "telegram", "discord", "api".
    public let source: String?

    public let answeredBy: AnsweringDevice?
    /// Set when the boss closed the ask without an option; `answer` is then nil.
    public let dismissed: DismissReason?

    enum CodingKeys: String, CodingKey {
        case id, status, answer, source, dismissed
        case answeredBy = "answered_by"
    }

    public init(id: MessageID, status: ResolutionStatus, answer: String? = nil, source: String? = nil,
                answeredBy: AnsweringDevice? = nil, dismissed: DismissReason? = nil) {
        self.id = id
        self.status = status
        self.answer = answer
        self.source = source
        self.answeredBy = answeredBy
        self.dismissed = dismissed
    }

    /// Tolerant decode: older servers omit answer/source.
    public init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        id = try values.decode(MessageID.self, forKey: .id)
        status = try values.decode(ResolutionStatus.self, forKey: .status)
        answer = try values.decodeIfPresent(String.self, forKey: .answer)
        source = try values.decodeIfPresent(String.self, forKey: .source)
        answeredBy = try values.decodeIfPresent(AnsweringDevice.self, forKey: .answeredBy)
        dismissed = try? values.decodeIfPresent(DismissReason.self, forKey: .dismissed)
    }

    /// Human label for the resolving surface, e.g. "iOS", "macOS", "Telegram".
    public var sourceLabel: String? { answeredBy?.displayLabel ?? source.map(AnswerSource.label) }

    /// The stream event carries no metadata: the server encodes a reply marked
    /// `auto_default: true` as source `system`, and emits `system` for nothing else.
    public var isAutoDefault: Bool { status == .replied && source == "system" }
}

public enum BossEvent: Equatable, Sendable {
    case message(OptionMessage)
    case resolved(OptionResolution)
}

public enum ReplyOutcome: Equatable, Sendable {
    case accepted
    case acceptedOn(AnsweringDevice)
    case alreadyResolved
}

public struct ConnectionConfig: Equatable, Sendable {
    public let serverURL: URL
    public let bossToken: String

    public init(serverURL: URL, bossToken: String) {
        self.serverURL = serverURL
        self.bossToken = bossToken
    }
}

public protocol BossServing: Sendable {
    func messageStream() async -> AsyncThrowingStream<BossEvent, Error>
    func feedStream() async -> AsyncThrowingStream<HistoryMessage, Error>
    func fetchHistory() async throws -> [HistoryMessage]
    func fetchHistoryPage(updatedAfter: String?) async throws -> HistoryResponse
    func fetchMessage(_ messageID: MessageID) async throws -> MessageDetail
    func reply(to messageID: MessageID, with choice: String) async throws -> ReplyOutcome
}

/// Connection and device management, separate from the message stream contract.
public protocol BossClientsServing: Sendable {
    func verifyConnection() async throws
    func createClient(kind: BossClientKind, label: String) async throws -> BossClientGrant
    func listClients() async throws -> [BossClient]
    func revokeClient(id: BossClientID) async throws
}
