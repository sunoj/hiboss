// Device entry points and the existing registered-device inventory in a native Form.
// Exports: SettingsDevicesView. Security actions remain in their original models and views.
// Dependencies: SwiftUI, HibossKit BossClientsSection, ConnectionStore, JoinRequestsModel.

import HibossKit
import SwiftUI

struct SettingsDevicesView: View {
    @ObservedObject var connection: ConnectionStore
    @ObservedObject var joinRequests: JoinRequestsModel
    @State private var requestID: String?

    var body: some View {
        Form {
            if connection.config != nil || isDemoMode {
                waitingSection
                Section {
                    NavigationLink {
                        PairDeviceView(config: connection.config)
                    } label: {
                        Label("Pair another device", systemImage: "qrcode")
                    }
                    NavigationLink {
                        MacSigninView(config: connection.config, api: connection.makeAPI())
                    } label: {
                        Label("Sign in a Mac", systemImage: "laptopcomputer.and.iphone")
                    }
                }
                Section {
                    NavigationLink {
                        DeviceRequestsView(model: joinRequests)
                    } label: {
                        LabeledContent {
                            Text(verbatim: String(joinRequests.pendingCount))
                        } label: {
                            Label("Device Requests", systemImage: "desktopcomputer.and.arrow.down")
                        }
                    }
                    .accessibilityLabel("Device Requests")
                }
            }
            if let api = connection.makeAPI(), let config = connection.config {
                BossClientsSection(api: api, kind: .ios, deviceLabel: connection.deviceLabel) { token in
                    try connection.activateDeviceToken(token, replacing: config)
                }
                .id(connection.config?.bossToken)
            }
            if isDemoMode {
                BossClientsSection(api: DemoBossClientsAPI.shared, kind: .ios,
                                   deviceLabel: "This phone") { _ in
                    DemoBossClientsAPI.shared
                }
            }
            if connection.config == nil, !isDemoMode {
                Section { Text("Connect to a server before pairing another device.") }
            }
        }
        .formStyle(.grouped)
        .contentMargins(.horizontal, Space.m, for: .scrollContent)
        .navigationTitle("Devices")
        .settingsPage()
        .navigationDestination(item: $requestID) { id in
            JoinRequestReviewView(requestID: id, model: joinRequests, isSettingsPage: true)
        }
    }

    @ViewBuilder
    private var waitingSection: some View {
        if !joinRequests.requests.isEmpty {
            Section("Waiting to join") {
                ForEach(joinRequests.requests) { request in
                    Button {
                        requestID = request.id
                    } label: {
                        LabeledContent {
                            Text("Review").foregroundStyle(Theme.warn)
                        } label: {
                            Label {
                                VStack(alignment: .leading, spacing: Space.xxs) {
                                    Text(verbatim: request.deviceLabel)
                                    if let host = request.deviceHost {
                                        Text(verbatim: host).font(.caption).foregroundStyle(Theme.ink2)
                                    }
                                }
                            } icon: {
                                Image(systemName: "desktopcomputer.and.arrow.down")
                            }
                        }
                    }
                    .accessibilityIdentifier("settings-review-\(request.id)")
                }
            }
        }
    }
}
