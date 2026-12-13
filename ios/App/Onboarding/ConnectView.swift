// First-run connection screen: pairing (scan, typed code or link), Boss Token, or the demo.
// Exports: ConnectView that populates the ConnectionStore on success.
// Dependencies: SwiftUI, HibossKit, theme tokens.

import HibossKit
import SwiftUI

struct ConnectView: View {
    @ObservedObject var connection: ConnectionStore
    @StateObject var onboarding = ConnectOnboardingState()
    @State var showingScanner = false
    @State var showsNotificationContext = false
    @State var checksNotifications = false
    var onPairingChanged: (Bool) -> Void = { _ in }
    @State var showingCodeEntry = false
    @State var codePrefill: PairingPayload?
    @ObservedObject private var links = PairingLinkInbox.shared
    @FocusState var focus: Field?
    @State private var listWidth: CGFloat?
    @Environment(\.verticalSizeClass) private var heightClass
    @Environment(\.openURL) private var openURL

    enum Field { case server, token, deviceLabel }

    var body: some View {
        OnboardingLayout {
            if showsNotificationContext {
                OnboardingNotificationContext {
                    finishPairing()
                }
            } else if onboarding.paired {
                pairedContent
            } else if onboarding.pairingPayload != nil {
                pairingContent
            } else if onboarding.showsBossToken {
                bossTokenContent
            } else {
                welcomeContent
            }
        }
        .measuresListColumnWidth($listWidth)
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
            .adaptivePageSheet(wide: listWidth != nil)
        }
        .onAppear {
            pairDemoPayloadIfPresent()
            openPendingLink()
        }
        .onChange(of: links.pending) { _, _ in openPendingLink() }
        .onChange(of: links.refusal) { _, _ in openPendingLink() }
    }

    private var welcomeContent: some View {
        PairingStep(separatesActions: false) {
            HStack(spacing: Space.s) {
                HiBossBrandIcon(size: heightClass == .compact ? 40 : 56)
                VStack(alignment: .leading, spacing: Space.xxs) {
                    Text(verbatim: "HiBoss").font(.title.bold())
                    Text("Your agents ask. You decide.").font(.hbSmall).foregroundStyle(Theme.ink2)
                }
            }
            if heightClass != .compact {
                SampleDecision()
                    .padding(.vertical, Space.s)
            }
        } actions: {
            Text("Connect to HiBoss").font(.hbH3)
            Text("On a signed-in device, open Settings › Devices to get a pairing code.")
                .font(.hbSmall).foregroundStyle(Theme.ink2)
                .accessibilityIdentifier("connect-pairing-help")
            if let error = onboarding.error { errorMessage(error) }
            scanButton
            ViewThatFits(in: .horizontal) {
                HStack(spacing: Space.m) { manualMethods }.fixedSize()
                VStack(spacing: Space.xxs) { manualMethods }
            }
            .font(.hbSmall)
            .frame(maxWidth: .infinity)
            Divider()
            ConnectAlternatives(onExploreDemo: DemoSession.shared.enter)
            if heightClass == .compact { SampleDecision() }
        }
        .frame(maxWidth: 960)
    }

    @ViewBuilder
    private var manualMethods: some View {
        Button {
            onboarding.error = nil
            codePrefill = nil
            showingCodeEntry = true
        } label: {
            Label("Enter the code", systemImage: "keyboard")
                .frame(minHeight: ControlMetric.minTap)
        }
        .accessibilityIdentifier("connect-enter-code")
        Button {
            onboarding.showBossToken()
        } label: {
            Label("Use a Boss Token instead", systemImage: "key")
                .frame(minHeight: ControlMetric.minTap)
        }
        .accessibilityIdentifier("connect-use-boss-token")
    }

    private var bossTokenContent: some View {
        VStack(alignment: .leading, spacing: Space.s) {
            Button {
                focus = nil
                onboarding.hideBossToken()
            } label: {
                Label("Back", systemImage: "chevron.backward")
            }
            .disabled(onboarding.connecting)
            Label("Use a Boss Token instead", systemImage: "key").font(.hbH2)
            credentialFields
            if let error = onboarding.error { errorMessage(error) }
            connectButton
            if onboarding.connecting {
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
        .disabled(onboarding.connecting)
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
            Text(verbatim: title).hbLabel().foregroundStyle(Theme.ink2)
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
                if onboarding.connecting { DelayedProgressView(tint: Theme.onAccent) }
                Text(
                    onboarding.connecting ? LocalizedStringKey("Connecting…") : LocalizedStringKey("Connect")
                )
                    .font(.hbBodyStrong)
            }
            .frame(maxWidth: .infinity)
            .frame(minHeight: ControlMetric.fullWidth)
        }
        .prominentAction()
        .disabled(onboarding.connecting)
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
            onboarding.error = nil
            showingScanner = true
        } label: {
            Label("Scan a pairing code", systemImage: "qrcode.viewfinder")
        }
        .buttonStyle(FirstRunActionStyle())
        .accessibilityIdentifier("connect-scan-code")
    }

    private func connect() {
        focus = nil
        onboarding.error = nil
        onboarding.connecting = true
        Task {
            try? await DemoDelay.wait("CONNECT")
            // A demo never contacts a server; the onboarding preview stops at the wait.
            guard !isDemoMode else { onboarding.connecting = false; return }
            let result = await connection.connect()
            onboarding.connecting = false
            if case let .failure(failure) = result {
                onboarding.error = ServerAddressPolicy.describe(failure)
            }
        }
    }

    private func openNetworkSettings() {
        guard let url = URL(string: UIApplication.openSettingsURLString) else { return }
        openURL(url)
    }

    /// A tapped `hiboss://pair` link opens the code sheet prefilled; the boss confirms with Pair.
    func openPendingLink() {
        guard !onboarding.connecting, !onboarding.paired, !showsNotificationContext else { return }
        if let refusal = links.takeRefusal() { onboarding.error = refusal }
        guard let payload = links.take() else { return }
        focus = nil
        onboarding.error = nil
        showingScanner = false
        onboarding.pairingPayload = nil
        codePrefill = payload
        showingCodeEntry = true
    }

    private func pairDemoPayloadIfPresent() {
        guard isDemoMode, let rawValue = ProcessInfo.processInfo.environment["HIBOSS_DEMO_PAIRING_SCAN"],
              case let .success(payload) = PairingPayload.parse(rawValue) else { return }
        pair(payload)
    }
}
