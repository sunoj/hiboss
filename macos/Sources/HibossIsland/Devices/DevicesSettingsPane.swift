// Device management pane alongside Connection in native macOS Settings.
// Exports: DevicesSettingsPane.
// Dependencies: SwiftUI, AppSettings, and HibossKit's shared device section.

import HibossKit
import SwiftUI

struct DevicesSettingsPane: View {
    @ObservedObject var settings: AppSettings
    @ObservedObject var model: JoinRequestsModel
    let review: (String) -> Void
    let onSignedIn: (ConnectionConfig) -> Void
    @State private var sheet: ConnectionSheet?
    let reconnect: (ConnectionConfig) -> Void

    var body: some View {
        Form {
            DeviceRequestsView(model: model, review: review)
            // Two directions only: bring another device in, or sign this Mac in. A signed-in Mac
            // keeps the second as "Re-pair", which also gives it a signing key.
            // A live connection decides, not a saved token: a rejected account signs in again,
            // and nothing is offered while the stored token is still loading.
            Section {
                if settings.activeClientConfig != nil {
                    Button(L("Add a Device…")) { sheet = .addDevice }
                } else if settings.needsSignIn {
                    Button(L("Sign In This Mac…")) { sheet = .signIn }
                }
            } footer: {
                if settings.activeClientConfig != nil {
                    VStack(alignment: .leading, spacing: 4) {
                        Button(L("Re-pair This Mac…")) { sheet = .signIn }.buttonStyle(.link)
                        Text(L("Signs this Mac in again from another device and gives it a new signing key."))
                            .foregroundStyle(.secondary)
                    }
                    .font(.footnote)
                }
            }
            if let config = settings.activeClientConfig {
                BossClientsSection(api: HibossAPI(config: config), kind: .macos,
                    deviceLabel: settings.deviceLabel) { token in
                    let accepted = try settings.activateDeviceToken(token, replacing: config)
                    reconnect(accepted)
                    return HibossAPI(config: accepted)
                }
                    .id(config.serverURL.absoluteString + config.bossToken)
            } else {
                Section { Text(L("Connect to manage devices.")).foregroundStyle(.secondary) }
            }
        }
        .formStyle(.grouped)
        .sheet(item: $sheet) { sheet in
            switch sheet {
            case .addDevice: DevicePairingSheet(settings: settings)
            case .signIn: SignInThisMacSheet(settings: settings, onSignedIn: onSignedIn)
            }
        }
    }
}

/// The sheets the Devices pane presents; one at a time.
enum ConnectionSheet: String, Identifiable {
    case addDevice
    case signIn

    var id: String { rawValue }
}
