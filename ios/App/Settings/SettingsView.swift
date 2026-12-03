// Settings root: five summary rows with native navigation to connection, devices and notifications.
// Exports: SettingsView bound to the ConnectionStore, rendered as a native Form.
// Dependencies: SwiftUI, HibossKit, Push/Preferences stores.

import HibossKit
import SwiftUI

struct SettingsView: View {
    @ObservedObject var connection: ConnectionStore
    /// Live stream state, so Status reflects the real connection — not just that
    /// credentials exist (a revoked token used to still read "Connected").
    let connectionState: ConnectionState
    @ObservedObject var prefs: PreferencesStore
    @ObservedObject var joinRequests: JoinRequestsModel
    @ObservedObject var proLicense: ProLicenseStore
    @ObservedObject var proPurchase: ProPurchaseManager
    /// Re-attaches the stream with the existing token (transient failures / a
    /// recovered server), without wiping credentials like Sign Out does.
    var onReconnect: () -> Void = {}
    var onDecisionAlertsChanged: (Bool) -> Void = { _ in }
    var listWidth: CGFloat?
    @Environment(\.dismiss) private var dismiss
    @State private var selectedPage: SettingsDestination?
    @StateObject private var push = PushStatusStore()
    @State private var deviceCount: Int?
    @State private var confirmsSignOut = false
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.exitDemo) private var exitDemo

    var body: some View {
        TwoColumnSplit(listWidth: listWidth) {
            NavigationStack {
                settingsList
                    .navigationDestination(isPresented: compactPage) {
                        if let selectedPage { destination(selectedPage) }
                    }
                    .toolbar {
                        ToolbarItem(placement: .topBarLeading) {
                            Button("Close", systemImage: "xmark") { dismiss() }
                                .accessibilityIdentifier("settings-close")
                        }
                        if listWidth == nil {
                            ToolbarItem(placement: .topBarTrailing) { ShellConnectionSymbol() }
                        }
                    }
            }
        } detail: {
            NavigationStack { destination(selectedPage ?? .connection) }
                .id(selectedPage ?? .connection)
        }
    }

    private var compactPage: Binding<Bool> {
        Binding(get: { listWidth == nil && selectedPage != nil },
                set: { if !$0 && listWidth == nil { selectedPage = nil } })
    }

    @ViewBuilder private func destination(_ page: SettingsDestination) -> some View {
        switch page {
        case .connection:
            SettingsConnectionView(connection: connection, connectionState: connectionState,
                                   onReconnect: onReconnect, showsBack: listWidth == nil)
        case .devices:
            SettingsDevicesView(connection: connection, joinRequests: joinRequests, showsBack: listWidth == nil)
        case .notifications:
            SettingsNotificationsView(store: prefs, push: push, api: connection.makeAPI(),
                                      onDecisionAlertsChanged: onDecisionAlertsChanged, showsBack: listWidth == nil)
        case .about:
            SettingsAboutView(
                serverAddress: serverHost ?? "—",
                proLicense: proLicense,
                proPurchase: proPurchase,
                api: isDemoMode ? nil : connection.makeAPI(),
                showsBack: listWidth == nil
            )
        }
    }

    private func pageButton<Label: View>(_ page: SettingsDestination,
                                          @ViewBuilder label: () -> Label) -> some View {
        Button { selectedPage = page } label: {
            HStack {
                label()
                if listWidth == nil {
                    Image(systemName: "chevron.forward").font(.footnote).foregroundStyle(.tertiary)
                }
            }
            .contentShape(Rectangle())
        }
        .foregroundStyle(Theme.ink)
        .accessibilityAddTraits(listWidth != nil && (selectedPage ?? .connection) == page ? .isSelected : [])
    }

    private var settingsList: some View {
        Form {
            Section {
                connectionLink
                devicesLink
                notificationsLink
            }
            Section {
                pageButton(.about) {
                    SettingsSummaryRow(title: "About", icon: "info.circle") {
                        HStack(spacing: Space.xs) {
                            if proLicense.isPro {
                                ProIconBadge(isLit: true, compact: true)
                            }
                            let info = Bundle.main.infoDictionary
                            let version = info?["CFBundleShortVersionString"] as? String ?? "—"
                            let build = info?["CFBundleVersion"] as? String ?? "—"
                            Text(verbatim: "\(version) (\(build))")
                        }
                    }
                }
                .accessibilityIdentifier("settings-about")
            }

            if let exitDemo {
                Section {
                    Button("Exit demo", role: .destructive, action: exitDemo)
                        .frame(maxWidth: .infinity)
                        .accessibilityIdentifier("settings-exit-demo")
                }
            } else {
                signOutSection
            }
        }
        .formStyle(.grouped)
        .settingsContentWidth()
        .navigationTitle("Settings")
        .navigationBarTitleDisplayMode(.inline)
        .background { SettingsSafeAreaProbe() }
        .task { await updateDeviceCount() }
        .task {
            await push.refresh()
            if case .idle = prefs.state {
                if isDemoMode { prefs.loadDemo() } else { await prefs.load(api: connection.makeAPI()) }
                onDecisionAlertsChanged(prefs.decisionAlerts)
            }
        }
        .onChange(of: scenePhase) { _, phase in
            guard phase == .active else { return }
            Task {
                await push.refresh()
                if case .failed = prefs.state, !prefs.isDirty, !isDemoMode {
                    await prefs.load(api: connection.makeAPI())
                    onDecisionAlertsChanged(prefs.decisionAlerts)
                }
            }
        }
    }

    private var signOutSection: some View {
        Section {
            Button("Sign Out", role: .destructive) { confirmsSignOut = true }
                .frame(maxWidth: .infinity)
                .accessibilityIdentifier("settings-sign-out")
                // Signing out deletes this phone's token; returning needs another device or a Boss Token.
                .confirmationDialog("Sign out of HiBoss?", isPresented: $confirmsSignOut,
                                    titleVisibility: .visible) {
                    Button("Sign Out", role: .destructive) { connection.signOut() }
                } message: {
                    Text("This iPhone forgets its device token and signing key.")
                        + Text(" To sign in again, pair it from another device or enter a Boss Token.")
                }
        }
    }

    private var serverHost: String? {
        connection.config?.serverURL.host() ?? (isDemoMode ? DemoDevices.serverURL.host() : nil)
    }

    private var connectionLink: some View {
        pageButton(.connection) {
            SettingsSummaryRow(title: "Connection", icon: "dot.radiowaves.left.and.right",
                               detail: serverHost ?? String(localized: "Sign in to connect")) {
                let status = SettingsConnectionStatus(state: connectionState,
                                                      configured: connection.isConfigured || isDemoMode)
                Text(verbatim: status.title).foregroundStyle(status.color)
            }
        }
        .accessibilityIdentifier("settings-connection")
    }

    private var devicesLink: some View {
        pageButton(.devices) {
            SettingsSummaryRow(title: "Devices", icon: "laptopcomputer.and.iphone") {
                if joinRequests.pendingCount > 0 {
                    Text("\(joinRequests.pendingCount) pending").foregroundStyle(Theme.warn)
                } else if let deviceCount {
                    Text(deviceCount, format: .number)
                }
            }
        }
        .accessibilityIdentifier("settings-devices")
    }

    private func updateDeviceCount() async {
        let api: (any BossClientsServing)? = isDemoMode ? DemoBossClientsAPI.shared : connection.makeAPI()
        guard let clients = try? await api?.listClients() else { return }
        deviceCount = clients.count(where: { $0.revokedAt == nil })
    }

    private var notificationsLink: some View {
        pageButton(.notifications) {
            SettingsSummaryRow(title: "Notifications", icon: "bell", detail: quietHoursSummary) {
                Text(verbatim: prefs.isDirty ? String(localized: "Unsaved changes") : push.label)
            }
        }
        .accessibilityIdentifier("settings-notifications")
    }

    private var quietHoursSummary: String? {
        guard prefs.hasLoaded, prefs.quietHours.enabled else { return nil }
        return String(localized: "Quiet hours \(prefs.quietHours.start)–\(prefs.quietHours.end)")
    }
}

private enum SettingsDestination: Hashable { case connection, devices, notifications, about }

private struct SettingsSummaryRow<Value: View>: View {
    let title: LocalizedStringResource
    let icon: String
    var detail: String?
    @ViewBuilder let value: Value

    var body: some View {
        HStack(spacing: Space.xs) {
            Image(systemName: icon)
                .foregroundStyle(Theme.ink2)
                .frame(width: AvatarSize.inline)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: Space.xxs) {
                Text(verbatim: String(localized: title))
                if let detail {
                    Text(verbatim: detail).font(.caption).foregroundStyle(Theme.ink2)
                }
            }
            Spacer(minLength: Space.xs)
            value.font(.subheadline).foregroundStyle(Theme.ink2)
        }
    }
}
