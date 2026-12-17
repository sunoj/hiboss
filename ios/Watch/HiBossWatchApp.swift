// The HiBoss Watch app: open decisions from the paired iPhone, answered from the wrist.
// Exports HiBossWatchApp. Dependencies: SwiftUI, WatchStore, QueueView.

import SwiftUI

@main
struct HiBossWatchApp: App {
    @State private var store = WatchStore()
    /// A demo launch can open one decision directly (HIBOSS_WATCH_DEMO_OPEN=<id>).
    @State private var path: [String] = WatchDemo.isActive
        ? ProcessInfo.processInfo.environment["HIBOSS_WATCH_DEMO_OPEN"].map { [$0] } ?? [] : []
    @Environment(\.scenePhase) private var phase

    var body: some Scene {
        WindowGroup {
            NavigationStack(path: $path) {
                QueueView()
            }
            .environment(store)
            .task { store.activate() }
            .onChange(of: phase) { _, phase in
                if phase == .active { store.refresh() }
            }
        }
    }
}
