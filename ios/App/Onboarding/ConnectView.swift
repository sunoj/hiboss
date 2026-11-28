// First-run connection screen: pairing (scan, typed code or link), Boss Token, or the demo.
// Exports: ConnectView that populates the ConnectionStore on success.
// Dependencies: SwiftUI, HibossKit, theme tokens.

import HibossKit
import SwiftUI

struct ConnectView: View {
    @ObservedObject var connection: ConnectionStore
    @State var connecting = false
    @State var error: String?
    @State var showingScanner = false
    @State var pairingPayload: PairingPayload?
    @State var pairingTask: Task<Void, Never>?
    @State var paired = false
    @State var showsNotificationContext = false
    @State var checksNotifications = false
    @State private var showsBossToken = false
    var onPairingChanged: (Bool) -> Void = { _ in }
    @State var showingCodeEntry = false
    @State var codePrefill: PairingPayload?
    @ObservedObject private var links = PairingLinkInbox.shared
    @FocusState var focus: Field?
    @Environment(\.openURL) private var openURL

    enum Field { case server, token, deviceLabel }

    var body: some View {
        OnboardingLayout {
            if showsNotificationContext {
                OnboardingNotificationContext {
                    finishPairing()
                }
            } else if paired {
                pairedContent
            } else if pairingPayload != nil {
                pairingContent
            } else if showsBossToken {
                bossTokenContent
            } else {
                welcomeContent
            }
        }
        .sheet(isPresented: $showingScanner) {
            PairingScannerView { payload in
                showingScanner = false
                pair(payload)
            }
        }
        .sheet(isPresented: $showingCodeEntry) {
            PairingCodeEntryView(prefill: codePrefill) { payload in
                showingCodeEntry = false
                pair(payload)
            }
        }
        .onAppear {
            pairDemoPayloadIfPresent()
            openPendingLink()
        }
        .onChange(of: links.pending) { _, _ in openPendingLink() }
        .onChange(of: links.refusal) { _, _ in openPendingLink() }
    }

    private var welcomeContent: some View {
        VStack(alignment: .leading, spacing: Space.xs) {
            HiBossBrandIcon(size: 60)
            Text(verbatim: "HiBoss").font(.hbH2)
            Text("Your agents ask, you decide. Pair this iPhone with your HiBoss server to start.")
                .font(.hbSmall).foregroundStyle(Theme.ink2)
            if let error { errorMessage(error) }
            Spacer(minLength: Space.xl)
            scanButton
            enterCodeButton
            Button("Use a Boss Token instead") {
                error = nil
                showsBossToken = true
            }
            .frame(maxWidth: .infinity, minHeight: ControlMetric.minTap)
            .accessibilityIdentifier("connect-use-boss-token")
            ConnectAlternatives(onExploreDemo: DemoSession.shared.enter)
        }
    }

    private var bossTokenContent: some View {
        VStack(alignment: .leading, spacing: Space.s) {
            Button {
                focus = nil
                error = nil
                showsBossToken = false
            } label: {
                Label("Back", systemImage: "chevron.backward")
            }
            .disabled(connecting)
            Text("Connect to HiBoss").font(.hbH2)
            credentialFields
            if let error { errorMessage(error) }
            connectButton
            if connecting {
                PendingStateView(title: String(localized: "Connecting…"), detail: String(localized:
                    "Still waiting for the server. Your credentials are kept here. Check your connection."
                ), onSettings: openNetworkSettings)
            }
        }
    }

    func errorMessage(_ error: String) -> some View {
        Label { Text(verbatim: error) } icon: { Image(systemName: "exclamationmark.circle") }
            .font(.hbCaption)
            .foregroundStyle(Theme.negative)
            .accessibilityIdentifier("connect-error")
    }

    private var credentialFields: some View {
        VStack(spacing: Space.m) {
            field(title: String(localized: "SERVER URL"), text: manualServerAddress,
                  placeholder: "https://hiboss.you.workers.dev", field: .server, secure: false)
            field(title: String(localized: "BOSS TOKEN"), text: $connection.bossToken,
                  placeholder: "hb_…", field: .token, secure: true)
            field(title: String(localized: "Device label"), text: $connection.deviceLabel,
                  placeholder: UIDevice.current.name, field: .deviceLabel, secure: false)
        }
        .padding(.top, Space.xl)
        .disabled(connecting)
    }

    private var manualServerAddress: Binding<String> {
        Binding(get: { connection.serverAddress }, set: { address in
            guard address != connection.serverAddress else { return }
            connection.bossToken = ""
            connection.serverAddress = address
        })
    }

    private func field(
        title: String, text: Binding<String>, placeholder: String,
        field: Field, secure: Bool
    ) -> some View {
        VStack(alignment: .leading, spacing: Space.xs) {
            Text(verbatim: title).hbLabel().foregroundStyle(Theme.ink4)
            Group {
                if secure {
                    SecureField(placeholder, text: text)
                } else {
                    TextField(placeholder, text: text)
                        .textInputAutocapitalization(.never)
                        .keyboardType(field == .server ? .URL : .default)
                        .autocorrectionDisabled()
                }
            }
            .font(.hbBody)
            .focused($focus, equals: field)
            .accessibilityIdentifier(fieldIdentifier(field))
            .padding(.horizontal, Space.m)
            .padding(.vertical, Space.s)
            .frame(minHeight: ControlMetric.fullWidth)
            .background(Theme.surface)
            .clipShape(RoundedRectangle(cornerRadius: Radius.medium, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: Radius.medium, style: .continuous)
                    .strokeBorder(focus == field ? Theme.ink3 : Theme.line2, lineWidth: 1)
            )
        }
    }

    private var connectButton: some View {
        Button(action: connect) {
            HStack(spacing: Space.xs) {
                if connecting { DelayedProgressView(tint: Theme.onAccent) }
                Text(connecting ? LocalizedStringKey("Connecting…") : LocalizedStringKey("Connect"))
                    .font(.hbBodyStrong)
            }
            .frame(maxWidth: .infinity)
            .frame(minHeight: ControlMetric.fullWidth)
        }
        .prominentAction()
        .disabled(connecting)
    }

    private func fieldIdentifier(_ field: Field) -> String {
        switch field {
        case .server: "server-url-field"
        case .token: "boss-token-field"
        case .deviceLabel: "device-label-field"
        }
    }

    private var scanButton: some View {
        Button {
            error = nil
            showingScanner = true
        } label: {
            Label("Scan a pairing code", systemImage: "qrcode.viewfinder")
        }
        .buttonStyle(FirstRunActionStyle())
        .accessibilityIdentifier("connect-scan-code")
    }

    private var enterCodeButton: some View {
        secondaryButton {
            codePrefill = nil
            showingCodeEntry = true
        } label: {
            Label("Enter the code", systemImage: "keyboard")
        }
        .accessibilityIdentifier("connect-enter-code")
    }

    private func secondaryButton(
        action: @escaping () -> Void, @ViewBuilder label: () -> some View
    ) -> some View {
        Button {
            focus = nil
            error = nil
            action()
        } label: {
            label()
                .font(.hbBodyStrong)
                .frame(maxWidth: .infinity, minHeight: ControlMetric.minTap)
        }
        .buttonStyle(.bordered)
        .buttonBorderShape(.capsule)
        .disabled(connecting)
    }

    private func connect() {
        focus = nil
        error = nil
        connecting = true
        Task {
            try? await DemoDelay.wait("CONNECT")
            // A demo never contacts a server; the onboarding preview stops at the wait.
            guard !isDemoMode else { connecting = false; return }
            let result = await connection.connect()
            connecting = false
            if case let .failure(failure) = result {
                error = ServerAddressPolicy.describe(failure)
            }
        }
    }

    private func openNetworkSettings() {
        guard let url = URL(string: UIApplication.openSettingsURLString) else { return }
        openURL(url)
    }

    /// A tapped `hiboss://pair` link opens the code sheet prefilled; the boss confirms with Pair.
    func openPendingLink() {
        guard !connecting, !paired, !showsNotificationContext else { return }
        if let refusal = links.takeRefusal() { error = refusal }
        guard let payload = links.take() else { return }
        focus = nil
        error = nil
        showingScanner = false
        pairingPayload = nil
        codePrefill = payload
        showingCodeEntry = true
    }

    private func pairDemoPayloadIfPresent() {
        guard isDemoMode, let rawValue = ProcessInfo.processInfo.environment["HIBOSS_DEMO_PAIRING_SCAN"],
              case let .success(payload) = PairingPayload.parse(rawValue) else { return }
        pair(payload)
    }
}
