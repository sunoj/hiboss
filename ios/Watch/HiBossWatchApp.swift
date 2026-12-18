// The HiBoss Watch app: open decisions from the paired iPhone, answered from the wrist, and the
// messages the boss opens from a notification or a Live Activity.
// Exports HiBossWatchApp and WatchRoute. Dependencies: SwiftUI, WatchStore, WatchAppDelegate, QueueView.

import SwiftUI

/// A screen pushed on the queue.
enum WatchRoute: Hashable {
    /// A decision from the queue.
    case decision(String)
    /// A tapped notification or Live Activity: the decision while it is open, otherwise the message.
    /// `choice` is a notification button's option, shown on the confirm sheet. A new `serial` per
    /// tap opens a fresh screen, also when the same message is already showing.
    case message(String, choice: String?, serial: UUID)
}

@main
struct HiBossWatchApp: App {
    @WKApplicationDelegateAdaptor private var delegate: WatchAppDelegate
    @State private var store = WatchStore()
    @State private var path: [WatchRoute] = WatchDemo.initialPath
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
            .onChange(of: delegate.opened, initial: true) { _, opened in
                guard let opening = opened?.opening else { return }
                store.open(opening)
                path = [.message(opening.messageID, choice: opening.choice, serial: opened?.serial ?? UUID())]
            }
            .onOpenURL { delegate.open($0) }
        }
    }
}
