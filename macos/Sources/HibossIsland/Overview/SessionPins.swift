// Local session shortcuts scoped to the active account or demo workspace.
// The sidebar can still open a shortcut after its session leaves recent history.

import Foundation

struct PinnedSession: Codable, Equatable, Identifiable {
    let id: String
    let label: String
    let branch: String?
}

struct SessionPins: RawRepresentable {
    static let storageKey = "hiboss.sessionPins"
    private var accounts: [String: [PinnedSession]] = [:]

    init() {}

    init?(rawValue: String) {
        guard let saved = try? JSONDecoder().decode([String: [PinnedSession]].self, from: Data(rawValue.utf8))
        else { return nil }
        accounts = saved
    }

    var rawValue: String {
        let data = (try? JSONEncoder().encode(accounts)) ?? Data()
        return String(decoding: data, as: UTF8.self)
    }

    subscript(scope: String) -> [PinnedSession] { accounts[scope] ?? [] }

    mutating func toggle(_ pin: PinnedSession, in scope: String) {
        var pins = self[scope]
        if pins.contains(where: { $0.id == pin.id }) {
            pins.removeAll { $0.id == pin.id }
        } else {
            pins.insert(pin, at: 0)
        }
        accounts[scope] = pins.isEmpty ? nil : pins
    }
}
