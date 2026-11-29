// In-memory link lifecycle for the demo Box. Its reserved example domain serves no files.
// Uses the same expiration metadata and creation-only URL contract as the authenticated API.

import Foundation
import HibossKit

extension DemoBoxAPI: BoxShareServing {
    func boxShareLinks(itemID: String) -> [BoxShareRecord] { shareRecords[itemID] ?? [] }

    func createBoxShareLink(itemID: String, ttlSeconds: Int) -> CreatedBoxLink {
        let id = UUID().uuidString
        let expires = Date.now.addingTimeInterval(TimeInterval(ttlSeconds)).ISO8601Format()
        shareRecords[itemID, default: []].insert(.init(id: id, expiresAt: expires, active: true), at: 0)
        let url = URL(string: "https://example.invalid")!.appendingPathComponent("s").appendingPathComponent(id)
        return CreatedBoxLink(id: id, expiresAt: expires, url: url)
    }

    func revokeBoxShareLink(id: String) {
        for key in Array(shareRecords.keys) { shareRecords[key]?.removeAll { $0.id == id } }
    }
}
