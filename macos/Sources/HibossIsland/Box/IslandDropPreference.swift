// Persists whether resting the pointer on the notch reveals the Box drop target; off by default.
// Exports: IslandDropPreference and IslandDropToggle.
// Dependencies: Foundation UserDefaults and SwiftUI.

import Foundation
import SwiftUI

@MainActor
final class IslandDropPreference: ObservableObject {
    static let key = "hiboss.islandDropTarget"
    private let defaults: UserDefaults

    @Published var isEnabled: Bool {
        didSet { defaults.set(isEnabled, forKey: Self.key) }
    }

    init(defaults: UserDefaults) {
        self.defaults = defaults
        isEnabled = defaults.bool(forKey: Self.key)
    }
}

/// The settings switch; observes the preference itself because AppSettings does not
/// republish changes of an object it holds.
struct IslandDropToggle: View {
    @ObservedObject var preference: IslandDropPreference

    var body: some View {
        Toggle(L("Drop into Box from the notch"), isOn: $preference.isEnabled)
    }
}
