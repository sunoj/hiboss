// Security API boundary for token queries and access-group verification.
// Exports internal KeychainOperating and SecurityKeychain.
// Dependencies: Foundation and Security.

import Foundation
import Security

protocol KeychainOperating: Sendable {
    func read(_ query: [String: Any]) -> (OSStatus, Data?, String?)
    func update(_ query: [String: Any], attributes: [String: Any]) -> OSStatus
    func add(_ item: [String: Any]) -> OSStatus
    func delete(_ query: [String: Any]) -> OSStatus
}

struct SecurityKeychain: KeychainOperating {
    func read(_ query: [String: Any]) -> (OSStatus, Data?, String?) {
        var item: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &item)
        if let attributes = item as? [String: Any] {
            return (
                status,
                attributes[kSecValueData as String] as? Data,
                attributes[kSecAttrAccessible as String] as? String
            )
        }
        return (status, item as? Data, nil)
    }

    func update(_ query: [String: Any], attributes: [String: Any]) -> OSStatus {
        SecItemUpdate(query as CFDictionary, attributes as CFDictionary)
    }

    func add(_ item: [String: Any]) -> OSStatus {
        SecItemAdd(item as CFDictionary, nil)
    }

    func delete(_ query: [String: Any]) -> OSStatus {
        SecItemDelete(query as CFDictionary)
    }
}
