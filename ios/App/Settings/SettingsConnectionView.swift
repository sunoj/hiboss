// Settings › Connection: state, failure reason and Retry, server address, and signing key.
// Exports the connection page and its root-row summary.
// Dependencies: SwiftUI, HibossKit ConnectionState, ConnectionStore, Theme.

import HibossKit
import SwiftUI

struct SettingsConnectionView: View {
    @ObservedObject var connection: ConnectionStore
    let connectionState: ConnectionState
    let onReconnect: () -> Void

    var body: some View {
        Form {
            stateSection
            serverSection
            SettingsSigningKeySection(signer: connection.messageSigner)
        }
        .formStyle(.grouped)
        .contentMargins(.horizontal, Space.m, for: .scrollContent)
        .navigationTitle("Connection")
        .settingsPage()
    }

    private var configured: Bool { connection.isConfigured || isDemoMode }

    private var status: SettingsConnectionStatus {
        SettingsConnectionStatus(state: connectionState, configured: configured)
    }

    private var stateSection: some View {
        Section {
            VStack(alignment: .leading, spacing: Space.xs) {
                SettingsConnectionWord(status: status)
                    .font(.title2.bold())
                    .foregroundStyle(status.color)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(Text(verbatim: status.title))
                    .accessibilityIdentifier("settings-connection-state")
                if configured, let detail = connectionState.detail {
                    Label { Text(verbatim: detail) } icon: { Image(systemName: "exclamationmark.circle") }
                        .font(.subheadline).foregroundStyle(Theme.negative)
                }
                Text(verbatim: SettingsConnectionSummary.guidance(connectionState, configured: configured))
                    .font(.subheadline).foregroundStyle(Theme.ink2)
                if connection.isConfigured, case .failed = connectionState {
                    Button("Retry", action: onReconnect).hbButton(.primary)
                }
            }
            .padding(.vertical, Space.xs)
        } footer: {
            if let notice = connection.clientExchangeNotice {
                Label { Text(verbatim: notice) } icon: { Image(systemName: "exclamationmark.triangle") }
            }
        }
    }

    private var serverSection: some View {
        Section("Server") {
            VStack(alignment: .leading, spacing: Space.xxs) {
                Text("Address")
                Text(verbatim: connection.config?.serverURL.absoluteString
                     ?? (isDemoMode ? DemoDevices.serverURL.absoluteString : "—"))
                    .font(.hbMono)
                    .foregroundStyle(Theme.ink2)
                    .textSelection(.enabled)
            }
        }
    }
}

struct SettingsConnectionStatus {
    let state: ConnectionState
    let configured: Bool

    var title: String {
        guard configured else { return String(localized: "Not connected") }
        switch state {
        case .connected: return String(localized: "Live")
        case .connecting: return String(localized: "Connecting")
        case .disconnected: return String(localized: "Offline")
        case .failed: return String(localized: "Can’t connect")
        }
    }

    var color: Color {
        guard configured else { return Theme.ink3 }
        switch state {
        case .connected: return Theme.positive
        case .connecting: return Theme.ink2
        case .disconnected, .failed: return Theme.negative
        }
    }

    var symbol: String {
        guard configured else { return "wifi.slash" }
        switch state {
        case .connected: return "dot.radiowaves.left.and.right"
        case .connecting: return "circle.dotted"
        case .disconnected: return "wifi.slash"
        case .failed: return "exclamationmark.triangle"
        }
    }
}

private struct SettingsConnectionWord: View {
    let status: SettingsConnectionStatus
    @State private var showsSpinner = false

    var body: some View {
        Label {
            Text(verbatim: status.title)
        } icon: {
            if showsSpinner && status.state == .connecting {
                ProgressView()
                    .controlSize(.small)
                    .accessibilityHidden(true)
            } else {
                Image(systemName: status.symbol)
            }
        }
        .task(id: status.state == .connecting) {
            showsSpinner = false
            guard status.state == .connecting else { return }
            do {
                try await Task.sleep(for: .milliseconds(300))
                showsSpinner = true
            } catch {}
        }
    }
}

enum SettingsConnectionSummary {
    static func guidance(_ state: ConnectionState, configured: Bool) -> String {
        guard configured else { return String(localized: "Sign in to connect this phone.") }
        switch state {
        case .failed: return String(localized: "Check your connection, then tap Retry.")
        case .connecting: return String(localized: "Connecting to your server…")
        case .disconnected: return String(localized: "Open HiBoss again to reconnect to your server.")
        case .connected: return String(localized: "This phone is connected to your server.")
        }
    }
}
