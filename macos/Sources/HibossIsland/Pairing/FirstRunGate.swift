// First-run workspace with a local, reversible decision and device-specific sign-in paths.
// Uses the regular pairing sheets and the Settings window for manual credentials.

import AppKit
import HibossKit
import SwiftUI

extension EnvironmentValues {
    @Entry var firstRunRouter: PairingLinkRouter?
}

struct FirstRunGate: ViewModifier {
    @ObservedObject var settings: AppSettings
    let isPreview: Bool
    let onPaired: (ConnectionConfig) -> Void
    @State private var signInMethod: SignInThisMacSheet.Method?
    @Environment(\.firstRunRouter) private var firstRunRouter

    private static var selfHostGuideURL: URL? {
        let isChinese = Locale.preferredLanguages.first?.hasPrefix("zh") == true
        return URL(string: isChinese
            ? "https://hiboss.org/zh/docs/self-host/"
            : "https://hiboss.org/docs/self-host/")
    }

    func body(content: Content) -> some View {
        if settings.needsSignIn, !isPreview {
            GeometryReader { proxy in
                let wide = proxy.size.width >= 760
                let layout = wide
                    ? AnyLayout(HStackLayout(spacing: 48)) : AnyLayout(VStackLayout(spacing: 28))
                ScrollView {
                    layout {
                        FirstRunPreview()
                        signInOptions
                    }
                    .frame(maxWidth: wide ? 820 : 420)
                    .padding(32)
                    .frame(maxWidth: .infinity, minHeight: proxy.size.height)
                }
                .scrollBounceBehavior(.basedOnSize)
            }
            .background(Color(nsColor: .windowBackgroundColor))
            .accessibilityIdentifier("firstRun.connect")
            .sheet(item: $signInMethod) { method in
                SignInThisMacSheet(settings: settings, method: method, onSignedIn: onPaired)
            }
        } else {
            content
        }
    }

    private var signInOptions: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(L("Connect to HiBoss")).font(.title2.bold())
            Button { signInMethod = .link } label: {
                Label(L("Pair with Code…"), systemImage: "link").frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            .accessibilityIdentifier("firstRun.pairWithCode")
            .layoutProbe("firstRun.pairWithCode")
            Text(L(
                "Pair with the link from hiboss setup, or sign in with a paired iPhone."
            ))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            Divider()
            Button { signInMethod = .iPhone } label: {
                Label(L("Sign in with iPhone…"), systemImage: "qrcode").frame(maxWidth: .infinity)
            }
            .controlSize(.large)
            .accessibilityIdentifier("firstRun.signInWithPhone")
            Text(L(
                "This Mac shows a QR code. Scan it with HiBoss on a signed-in iPhone to approve this Mac."
            ))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            Divider()
            Button { firstRunRouter?.showTokenSettings() } label: {
                Label(L("Use a Boss Token"), systemImage: "key")
            }
            .buttonStyle(.link)
            .accessibilityIdentifier("firstRun.bossToken")
            .layoutProbe("firstRun.otherWays")
            if let guide = Self.selfHostGuideURL {
                Link(destination: guide) {
                    Label(L("Don't have a server? Set one up"), systemImage: "arrow.up.right.square")
                }
                .accessibilityIdentifier("firstRun.selfHostGuide")
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

private struct FirstRunPreview: View {
    @State private var answer: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            HStack(spacing: 12) {
                Image(nsImage: NSApp.applicationIconImage)
                    .resizable().frame(width: 64, height: 64)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 4) {
                    Text(verbatim: productName).font(.largeTitle.bold())
                    Text(L("Your agents ask. You decide.")).font(.title3)
                }
            }
            VStack(alignment: .leading, spacing: 16) {
                Label(L("Try a sample question"), systemImage: "bubble.left.and.bubble.right.fill")
                    .font(.callout).foregroundStyle(.secondary)
                Text(L("The draft is ready. Send it for review?"))
                    .font(.headline).fixedSize(horizontal: false, vertical: true)
                HStack(spacing: 12) {
                    if let answer {
                        Label(answer, systemImage: "checkmark.circle.fill")
                            .foregroundStyle(DesignTokens.live)
                            .layoutProbe("firstRun.answer")
                        Spacer()
                        Button(L("Try again")) { self.answer = nil }
                            .layoutProbe("firstRun.again")
                    } else {
                        Button(L("Approve")) { answer = L("Approve") }
                            .layoutProbe("firstRun.approve")
                        Button(L("Not now")) { answer = L("Not now") }
                    }
                }
                .controlSize(.large)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(20)
            .background(.background, in: RoundedRectangle(cornerRadius: 16))
            .overlay { RoundedRectangle(cornerRadius: 16).stroke(.quaternary) }
            .shadow(color: .black.opacity(0.05), radius: 12, y: 5)
        }
        .padding(26)
        .background(Color.accentColor.opacity(0.08), in: RoundedRectangle(cornerRadius: 24))
    }
}
