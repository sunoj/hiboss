// Session project identity and the boss session inventory API.
// Exports ProjectSession, SessionsServing (paged inventory reads) and HibossAPI conformance.
import Foundation

public struct ProjectSession: Codable, Equatable, Sendable, Identifiable {
    public let id: String
    public let projectId: String?
    public let projectSlug: String?
    public let projectRef: ProjectIdentity?
    public let branch: String?
    public let label: String?
    /// Facts the session inventory reports; nil when an older server omits them or
    /// sends a malformed value, so one bad field never drops the session list.
    public let host: String?
    public let agentName: String?
    public let status: String?
    public let statusText: String?
    public let startedAt: String?
    public let lastSeenAt: String?
    /// The short unique name the CLI chose for this session, e.g. "otter".
    public let nickname: String?

    /// `last_seen_at` as a date; the server writes SQLite's "yyyy-MM-dd HH:mm:ss" in UTC.
    public var lastSeenDate: Date? { lastSeenAt.flatMap(ProjectSession.parseServerDate) }

    static func parseServerDate(_ text: String) -> Date? {
        ISODate.parse(text)
    }

    public var displayLabel: String {
        guard let slug = projectRef?.slug ?? projectSlug else { return label ?? String(id.prefix(8)) }
        guard let branch, !branch.isEmpty else { return slug }
        return "\(slug)/\(branch)"
    }

    enum CodingKeys: String, CodingKey {
        case id, branch, label
        case projectId = "project_id"
        case projectSlug = "project_slug"
        case projectRef = "project_ref"
        case host, status
        case agentName = "agent_name"
        case statusText = "status_text"
        case startedAt = "started_at"
        case lastSeenAt = "last_seen_at"
        case nickname
    }

    public init(
        id: String, projectId: String?, projectSlug: String?, branch: String?, label: String? = nil,
        projectRef: ProjectIdentity? = nil, host: String? = nil, agentName: String? = nil,
        status: String? = nil, statusText: String? = nil, startedAt: String? = nil, lastSeenAt: String? = nil,
        nickname: String? = nil
    ) {
        self.id = id
        self.projectId = projectId
        self.projectSlug = projectSlug
        self.projectRef = projectRef
        self.branch = branch
        self.label = label
        self.host = host
        self.agentName = agentName
        self.status = status
        self.statusText = statusText
        self.startedAt = startedAt
        self.lastSeenAt = lastSeenAt
        self.nickname = nickname
    }

    public init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        id = try values.decode(String.self, forKey: .id)
        projectId = try values.decodeIfPresent(String.self, forKey: .projectId)
        projectSlug = try values.decodeIfPresent(String.self, forKey: .projectSlug)
        projectRef = try values.decodeIfPresent(ProjectIdentity.self, forKey: .projectRef)
        branch = try values.decodeIfPresent(String.self, forKey: .branch)
        label = try values.decodeIfPresent(String.self, forKey: .label)
        func optional(_ key: CodingKeys) -> String? { (try? values.decodeIfPresent(String.self, forKey: key)) ?? nil }
        host = optional(.host)
        agentName = optional(.agentName)
        status = optional(.status)
        statusText = optional(.statusText)
        startedAt = optional(.startedAt)
        lastSeenAt = optional(.lastSeenAt)
        nickname = optional(.nickname)
    }
}

public protocol SessionsServing: Sendable {
    /// Selects the account's shared SessionInventory.
    var sessionInventoryKey: String { get }
    /// Every session when `cursor` is nil, otherwise only the changes after it.
    func sessionPage(after cursor: String?) async throws -> SessionInventoryPage
}

extension SessionsServing {
    /// The account's inventory after applying the changes since its last read.
    @MainActor public func sessionInventory() async throws -> SessionInventory {
        let inventory = SessionInventory.shared(for: sessionInventoryKey)
        try await inventory.refresh(using: self)
        return inventory
    }
}

extension HibossAPI: SessionsServing {
    public var sessionInventoryKey: String { SessionInventory.key(for: config) }

    public func sessionPage(after cursor: String?) async throws -> SessionInventoryPage {
        var query = [URLQueryItem(name: "include_inactive", value: "true")]
        if let cursor { query.append(URLQueryItem(name: "updated_after", value: cursor)) }
        return try await decode(SessionInventoryPage.self,
                                from: apiURL.appendingPathComponent("sessions").appending(queryItems: query),
                                context: "sessions")
    }
}
