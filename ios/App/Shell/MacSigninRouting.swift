// Opens Sign in a Mac over whichever tab is showing when a hiboss://signin link opens the app.
// Exports: MacSigninRouting (a view modifier for the shell).
// Dependencies: SwiftUI, AppRouter, ConnectionStore and MacSigninView.

import SwiftUI

struct MacSigninRouting: ViewModifier {
    @ObservedObject var router: AppRouter
    @ObservedObject var connection: ConnectionStore
    /// Closes the shell's own sheets first, as a tapped notification does, so this one can show.
    let closeOthers: () -> Void
    @State private var target: MacSigninTarget?

    func body(content: Content) -> some View {
        content
            .onChange(of: router.pendingMacSignin, initial: true) {
                guard let pending = router.takeMacSignin() else { return }
                closeOthers()
                target = pending
            }
            .sheet(item: $target) { target in
                NavigationStack {
                    MacSigninView(config: connection.config, api: connection.makeAPI(), initialLink: target.link)
                }
                .closesOnRouteTakeover { self.target = nil }
            }
    }
}
