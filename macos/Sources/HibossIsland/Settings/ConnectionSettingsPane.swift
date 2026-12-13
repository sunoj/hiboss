// Connection pane: live state, signing identity, and account credentials.
// Exports: ConnectionSettingsPane.
// Dependencies: SwiftUI, AppSettings, OptionFlowStore, PairingLinkRouter, and DesignTokens.

import HibossKit
import SwiftUI

struct ConnectionSettingsPane: View {
    static let serverFieldID = "settings.connection.server"
    @ObservedObject var settings: AppSettings
    @ObservedObject var flow: OptionFlowStore
    let isConnecting: Bool
    let reconnect: () -> Void
    var onPairWithCode: (() -> Void)? = nil

    @State private var editingCredentials = false

    var body: some View {
        Form {
            if settings.activeClientConfig != nil { currentAccount }
            Section {
                if settings.activeClientConfig == nil {
                    credentialFields
                } else {
                    DisclosureGroup(isExpanded: $editingCredentials) {
                        credentialFields
                    } label: {
                        Label(L("Use a Boss Token"), systemImage: "key")
                    }
                }
            } footer: {
                if settings.activeClientConfig == nil || editingCredentials {
                    Text(L("Token is stored locally in Keychain."))
                        .foregroundStyle(.secondary)
                }
                if let notice = settings.clientExchangeNotice {
                    Label(notice, systemImage: "exclamationmark.triangle")
                        .foregroundStyle(.secondary)
                }
            }
            .disabled(isConnecting)
            if let onPairWithCode {
                Section {
                    Button(action: onPairWithCode) {
                        Label(L("Pair with Code…"), systemImage: "link")
                    }
                    .disabled(isConnecting)
                } footer: {
                    Text(L(
                        "On a signed-in iPhone or Mac, open Settings › Devices and copy its pairing link."
                    ))
                }
            }
        }
        .formStyle(.grouped)
        .onSubmit(reconnect)
    }

    private var credentialFields: some View {
        Group {
            TextField(L("Server URL"), text: $settings.serverAddress)
                .font(.system(.body, design: .monospaced))
                .layoutProbe(Self.serverFieldID)
            SecureField(L("Boss Token"), text: $settings.bossToken)
            TextField(L("Device label"), text: $settings.deviceLabel)
        }
    }

    private var currentAccount: some View {
        Section {
            LabeledContent(L("Endpoint")) {
                Text(verbatim: settings.activeClientConfig?.serverURL.host() ?? L("not configured"))
                    .textSelection(.enabled)
            }
            if let detail = status.detail {
                Label(detail, systemImage: "exclamationmark.circle")
                    .foregroundStyle(.secondary)
                    .textSelection(.enabled)
            }
            signingKey
            if !status.isLive {
                Button(L("Reconnect"), action: reconnect).disabled(isConnecting)
            }
        }
    }

    private var signingKey: some View {
        LabeledContent(L("Signing key")) {
            let fingerprint = MacMessageSigning.current()?.fingerprint
            Text(verbatim: fingerprint ?? L("None: pair with a code to sign replies"))
                .font(.system(.caption, design: .monospaced))
                .foregroundStyle(.secondary)
                .textSelection(.enabled)
            if let fingerprint {
                Button(L("Copy")) {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(fingerprint, forType: .string)
                }
            }
        }
    }

    private var status: SettingsConnectionStatus {
        SettingsConnectionStatus(flow.connectionState)
    }
}
