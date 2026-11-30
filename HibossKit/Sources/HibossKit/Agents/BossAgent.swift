// Boss-visible agent identity and optional registered avatar.
// Exports BossAgent, AgentsServing, and the authenticated HibossAPI agents fetch.
// Dependencies: Foundation Codable and the existing boss API decoder.

import Foundation

public struct BossAgent: Decodable, Equatable, Sendable, Identifiable {
    public let id: String
    public let name: String
    public let avatarURL: URL?
    /// "agent" or "integration" (a webhook bot); nil from servers that predate the field.
    public let kind: String?

    /// A webhook bot: its sessions open the bot-channel screen.
    public var isIntegration: Bool { kind == "integration" }

    enum CodingKeys: String, CodingKey {
        case id, name, kind
        case avatarURL = "avatar_url"
    }

    public init(id: String, name: String, avatarURL: URL? = nil, kind: String? = nil) {
        self.id = id
        self.name = name
        self.avatarURL = avatarURL
        self.kind = kind
    }

    public init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        id = try values.decode(String.self, forKey: .id)
        name = try values.decode(String.self, forKey: .name)
        avatarURL = try values.decodeIfPresent(URL.self, forKey: .avatarURL)
        kind = try? values.decodeIfPresent(String.self, forKey: .kind)
    }
}

public protocol AgentsServing: Sendable {
    func fetchAgents() async throws -> [BossAgent]
}

extension HibossAPI: AgentsServing {
    public func fetchAgents() async throws -> [BossAgent] {
        let response = try await decode(AgentsResponse.self,
            from: apiURL.appendingPathComponent("agents"), context: "agents")
        return response.agents
    }
}

private struct AgentsResponse: Decodable {
    let agents: [BossAgent]
}
