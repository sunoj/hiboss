// One `GET /api/boss/sessions` answer: everything without a cursor, the changes after one.
// Exports SessionInventoryPage and the account key that selects the shared SessionInventory.
// Dependencies: Foundation and CryptoKit (account key).

import CryptoKit
import Foundation

/// `removed` is present only on a delta; a nil `cursor` means the server cannot send deltas.
public struct SessionInventoryPage: Decodable, Sendable {
    public let sessions: [ProjectSession]
    public let removed: [String]?
    public let cursor: String?

    public init(sessions: [ProjectSession], removed: [String]? = nil, cursor: String? = nil) {
        self.sessions = sessions
        self.removed = removed
        self.cursor = cursor
    }
}

extension SessionInventory {
    @MainActor private static var accounts: [String: SessionInventory] = [:]

    /// The one inventory of an account, shared by every screen that shows sessions.
    @MainActor public static func shared(for key: String) -> SessionInventory {
        if let inventory = accounts[key] { return inventory }
        let inventory = SessionInventory()
        accounts[key] = inventory
        return inventory
    }

    /// The cache key of an account: its server and a digest of its token, never the token itself.
    public nonisolated static func key(for config: ConnectionConfig) -> String {
        let digest = SHA256.hash(data: Data(config.bossToken.utf8)).map { String(format: "%02x", $0) }.joined()
        return "\(config.serverURL.absoluteString)|\(digest.prefix(32))"
    }
}
