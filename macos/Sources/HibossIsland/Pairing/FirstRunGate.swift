// First-run main window: sign this Mac in (scan with an iPhone, or paste a pairing link) in place.
// Exports: FirstRunGate, which replaces the workspace while the Mac has no account.
// Dependencies: SwiftUI, AppSettings.needsSignIn, and SignInThisMacSheet.

import HibossKit
import SwiftUI

struct FirstRunGate: ViewModifier {
    @ObservedObject var settings: AppSettings
    let isPreview: Bool
    let onPaired: (ConnectionConfig) -> Void
    @State private var signInMethod: SignInThisMacSheet.Method?
    @Environment(\.openWindow) private var openWindow

    private static var selfHostGuideURL: URL? {
        let isChinese = Locale.preferredLanguages.first?.hasPrefix("zh") == true
        return URL(string: isChinese
            ? "https://hiboss.org/zh/docs/self-host/"
            : "https://hiboss.org/docs/self-host/")
    }

    func body(content: Content) -> some View {
        if settings.needsSignIn, !isPreview {
            ContentUnavailableView {
                Label(L("Connect to HiBoss"), systemImage: "antenna.radiowaves.left.and.right.slash")
            } description: {
                Text(L("Pair with the link from hiboss setup, or sign in with a paired iPhone."))
            } actions: {
                VStack(spacing: 10) {
                    HStack(spacing: 10) {
                        Button(L("Pair with Code…")) { signInMethod = .link }
                            .buttonStyle(.borderedProminent)
                            .accessibilityIdentifier("firstRun.pairWithCode")
                            .layoutProbe("firstRun.pairWithCode")
                        Button(L("Sign in with iPhone…")) { signInMethod = .iPhone }
                            .accessibilityIdentifier("firstRun.signInWithPhone")
                    }
                    HStack(spacing: 12) {
                        Button(L("Other Ways to Sign In…")) { openWindow(id: "settings") }
                            .buttonStyle(.link)
                            .layoutProbe("firstRun.otherWays")
                        if let guide = Self.selfHostGuideURL {
                            Link(L("Don't have a server? Set one up"), destination: guide)
                                .accessibilityIdentifier("firstRun.selfHostGuide")
                        }
                    }
                    .font(.callout)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .accessibilityIdentifier("firstRun.connect")
            .sheet(item: $signInMethod) { method in
                SignInThisMacSheet(settings: settings, method: method, onSignedIn: onPaired)
            }
        } else {
            content
        }
    }
}
