// First-run main window: pair with a one-time code (or a pasted hiboss://pair link) in place.
// Exports: FirstRunGate, which replaces the workspace while the Mac has no account.
// Dependencies: SwiftUI, AppSettings.needsSignIn, and PairWithCodeSheet (HibossKit redeem).

import HibossKit
import SwiftUI

struct FirstRunGate: ViewModifier {
    @ObservedObject var settings: AppSettings
    let isPreview: Bool
    let onPaired: (ConnectionConfig) -> Void
    @State private var pairing = false
    @Environment(\.openWindow) private var openWindow

    func body(content: Content) -> some View {
        if settings.needsSignIn, !isPreview {
            ContentUnavailableView {
                Label(L("Connect to HiBoss"), systemImage: "antenna.radiowaves.left.and.right.slash")
            } description: {
                Text(L("Sign this Mac in from a signed-in iPhone, or paste a pairing link from another device."))
            } actions: {
                Button(L("Sign In This Mac…")) { pairing = true }
                    .buttonStyle(.borderedProminent)
                    .accessibilityIdentifier("firstRun.pairWithCode")
                    .layoutProbe("firstRun.pairWithCode")
                Button(L("Other Ways to Sign In…")) { openWindow(id: "settings") }
                    .layoutProbe("firstRun.otherWays")
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .accessibilityIdentifier("firstRun.connect")
            .sheet(isPresented: $pairing) {
                SignInThisMacSheet(settings: settings, onSignedIn: onPaired)
            }
        } else {
            content
        }
    }
}
