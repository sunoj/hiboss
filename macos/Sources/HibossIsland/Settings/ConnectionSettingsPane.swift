// Connection pane: live state, signing identity, and account credentials.
// Exports: ConnectionSettingsPane.
// Dependencies: SwiftUI, AppSettings, OptionFlowStore, PairingLinkRouter, and DesignTokens.

import HibossKit
import SwiftUI

struct ConnectionSettingsPane: View {
    @ObservedObject var settings: AppSettings
    @ObservedObject var flow: OptionFlowStore
    let isConnecting: Bool
    let reconnect: () -> Void
    var onPairWithCode: (() -> Void)? = nil

    var body: some View {
        Form {
            Section {
                LabeledContent(L("Status")) {
                    VStack(alignment: .trailing, spacing: 2) {
                        Label {
                            Text(status.title)
                        } icon: {
                            Image(systemName: status.isLive ? "circle.fill" : "circle")
                                .foregroundStyle(status.isLive ? DesignTokens.live : Color(nsColor: .tertiaryLabelColor))
                        }
                        if let detail = status.detail {
                            Text(detail)
                                .font(.callout)
                                .foregroundStyle(.secondary)
                                .multilineTextAlignment(.trailing)
                                .textSelection(.enabled)
                        }
                    }
                }
                LabeledContent(L("Endpoint")) {
                    Text(endpoint)
                        .font(.system(.caption, design: .monospaced))
                        .foregroundStyle(.secondary)
                        .textSelection(.enabled)
                }
                // What agent machines pin; empty until the Mac pairs with a code.
                signingKey
                HStack(spacing: 12) {
                    Button(L("Reconnect"), action: reconnect)
                        .disabled(isConnecting)
                    if let onPairWithCode {
                        Button(L("Pair with Code…"), action: onPairWithCode)
                            .disabled(isConnecting)
                    }
                }
            } header: {
                Text(L("Connection"))
            }

            Section {
                TextField(L("Server URL"), text: $settings.serverAddress)
                    .font(.system(.body, design: .monospaced))
                SecureField(L("Boss Token"), text: $settings.bossToken)
                TextField(L("Device label"), text: $settings.deviceLabel)
            } header: {
                Text(L("Use a Boss Token"))
            } footer: {
                Text(L("Token is stored locally in Keychain."))
                    .foregroundStyle(.secondary)
                if let notice = settings.clientExchangeNotice {
                    Label(notice, systemImage: "exclamationmark.triangle")
                        .foregroundStyle(.secondary)
                }
            }
            .disabled(isConnecting)

        }
        .formStyle(.grouped)
        .onSubmit(reconnect)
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

    private var endpoint: String {
        guard case let .success(config) = settings.connectionConfig() else {
            return L("not configured")
        }
        return config.serverURL.host ?? config.serverURL.absoluteString
    }
}
