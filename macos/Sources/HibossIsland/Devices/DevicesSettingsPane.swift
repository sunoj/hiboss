// Device management pane alongside Connection in native macOS Settings.
// Exports: DevicesSettingsPane.
// Dependencies: SwiftUI, AppSettings, and HibossKit's shared device section.

import HibossKit
import SwiftUI

struct DevicesSettingsPane: View {
    @ObservedObject var settings: AppSettings
    @ObservedObject var model: JoinRequestsModel
    let review: (String) -> Void
    let pairingLinks: PairingLinkRouter
    let onSignedIn: (ConnectionConfig) -> Void
    @State private var sheet: ConnectionSheet?
    let reconnect: (ConnectionConfig) -> Void

    var body: some View {
        Form {
            DeviceRequestsView(model: model, review: review)
            Section {
                Button(L("Pair another device…")) { sheet = .devicePairing }
                    .disabled(!settings.isConfigured)
                Button(L("Sign in with iPhone…")) { sheet = .signinWithPhone }
                Button(L("Pair with Code…")) { pairingLinks.present() }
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
            case .devicePairing: DevicePairingSheet(settings: settings)
            case .signinWithPhone: SigninWithPhoneSheet(settings: settings, onSignedIn: onSignedIn)
            }
        }
    }
}

/// The sheets the Devices pane presents; one at a time.
enum ConnectionSheet: String, Identifiable {
    case devicePairing
    case signinWithPhone

    var id: String { rawValue }
}
