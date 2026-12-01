// Verifies KeychainStore sets AfterFirstUnlock accessibility, migrates legacy items,
// and surfaces errSecInteractionNotAllowed instead of swallowing locked-Keychain errors.
// Dependencies: XCTest, Security, and HibossKit's internal KeychainStore boundary.

import Foundation
import Security
import XCTest
@testable import HibossKit

final class KeychainStoreTests: XCTestCase {
    func testWriteSetsAfterFirstUnlockAccessibilityOnAddAndUpdate() throws {
        let ops = MemoryKeychainOperations()
        let store = KeychainStore(service: "ai.hiboss.test", account: "boss", accessGroup: nil, operations: ops)

        try store.write("token-1")
        XCTAssertEqual(ops.storedAccessibility, kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly as String)
        XCTAssertEqual(ops.storedData, Data("token-1".utf8))

        ops.storedAccessibility = kSecAttrAccessibleWhenUnlocked as String
        try store.write("token-2")
        XCTAssertEqual(ops.storedAccessibility, kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly as String)
        XCTAssertEqual(ops.storedData, Data("token-2".utf8))
    }

    func testReadUpgradesLegacyAccessibilityInPlace() throws {
        let ops = MemoryKeychainOperations()
        ops.storedData = Data("legacy-token".utf8)
        ops.storedAccessibility = kSecAttrAccessibleWhenUnlocked as String
        let store = KeychainStore(service: "ai.hiboss.test", account: "boss", accessGroup: nil, operations: ops)

        let value = try store.read()
        XCTAssertEqual(value, "legacy-token")
        XCTAssertEqual(ops.storedAccessibility, kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly as String)
        XCTAssertEqual(ops.updateCalls, 1)
    }

    func testReadPropagatesInteractionNotAllowedWhenKeychainIsLocked() {
        let ops = MemoryKeychainOperations()
        ops.readStatusOverride = errSecInteractionNotAllowed
        let store = KeychainStore(service: "ai.hiboss.test", account: "boss", accessGroup: nil, operations: ops)

        XCTAssertThrowsError(try store.read()) { error in
            guard case let SettingsError.keychain(status) = error else {
                return XCTFail("Expected SettingsError.keychain, got \(error)")
            }
            XCTAssertEqual(status, errSecInteractionNotAllowed)
        }
    }
}

private final class MemoryKeychainOperations: KeychainOperating, @unchecked Sendable {
    var storedData: Data?
    var storedAccessibility: String?
    var readStatusOverride: OSStatus?
    var updateCalls = 0

    func read(_ query: [String: Any]) -> (OSStatus, Data?, String?) {
        if let override = readStatusOverride { return (override, nil, nil) }
        guard let storedData else { return (errSecItemNotFound, nil, nil) }
        return (errSecSuccess, storedData, storedAccessibility)
    }

    func update(_ query: [String: Any], attributes: [String: Any]) -> OSStatus {
        guard storedData != nil else { return errSecItemNotFound }
        updateCalls += 1
        if let data = attributes[kSecValueData as String] as? Data { storedData = data }
        if let accessibility = attributes[kSecAttrAccessible as String] as? String {
            storedAccessibility = accessibility
        }
        return errSecSuccess
    }

    func add(_ item: [String: Any]) -> OSStatus {
        storedData = item[kSecValueData as String] as? Data
        storedAccessibility = item[kSecAttrAccessible as String] as? String
        return errSecSuccess
    }

    func delete(_ query: [String: Any]) -> OSStatus {
        storedData = nil
        storedAccessibility = nil
        return errSecSuccess
    }
}
