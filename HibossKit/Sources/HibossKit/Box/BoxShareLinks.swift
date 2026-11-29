// Authenticated creation, inventory and revocation of expiring Box links.
// Only the creation response contains the URL.

import Foundation

public struct BoxShareRecord: Decodable, Sendable, Identifiable {
    public let id: String
    public let expiresAt: String
    public let active: Bool

    public init(id: String, expiresAt: String, active: Bool) {
        self.id = id
        self.expiresAt = expiresAt
        self.active = active
    }
}

public struct CreatedBoxLink: Decodable, Sendable {
    public let id: String
    public let expiresAt: String
    public let url: URL

    public init(id: String, expiresAt: String, url: URL) {
        self.id = id
        self.expiresAt = expiresAt
        self.url = url
    }
}

public protocol BoxShareServing: BoxServing {
    func boxShareLinks(itemID: String) async throws -> [BoxShareRecord]
    func createBoxShareLink(itemID: String, ttlSeconds: Int) async throws -> CreatedBoxLink
    func revokeBoxShareLink(id: String) async throws
}

extension HibossAPI: BoxShareServing {
    public func boxShareLinks(itemID: String) async throws -> [BoxShareRecord] {
        struct Response: Decodable { let shares: [BoxShareRecord] }
        return try await decode(Response.self, from: shareEndpoint(itemID), context: "Box share links").shares
    }

    public func createBoxShareLink(itemID: String, ttlSeconds: Int) async throws -> CreatedBoxLink {
        struct Payload: Encodable { let ttlSeconds: Int }
        var request = authorizedRequest(url: shareEndpoint(itemID), method: "POST")
        request.httpBody = try JSONEncoder().encode(Payload(ttlSeconds: ttlSeconds))
        let data = try await validatedData(for: request)
        return try decoder.decode(CreatedBoxLink.self, from: data)
    }

    public func revokeBoxShareLink(id: String) async throws {
        let url = config.serverURL.appendingPathComponent("api/box/shares").appendingPathComponent(id)
        try await send("DELETE", url: url)
    }

    private func shareEndpoint(_ id: String) -> URL {
        config.serverURL.appendingPathComponent("api/box/items").appendingPathComponent(id)
            .appendingPathComponent("shares")
    }
}
