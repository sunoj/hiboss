// Phone permission and registration are distinct, with local recovery actions and delayed progress.
// Exports: SettingsPermissionSection, embedded by SettingsNotificationsView.
// Dependencies: SwiftUI, PushStatusStore, PushManager, SettingsWaitView, Theme.

import SwiftUI

struct SettingsPermissionSection: View {
    @ObservedObject var push: PushStatusStore
    @ObservedObject private var manager = PushManager.shared
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        Section {
            if manager.pushMode == .unavailable {
                Label("Push unavailable for this server", systemImage: "bell.slash")
                    .foregroundStyle(Theme.ink2)
                    .accessibilityIdentifier("settings-push-unavailable")
            } else {
                VStack(alignment: .leading, spacing: Space.xs) {
                    permissionRows
                }
                .buttonStyle(.borderless)
            }
        } header: {
            Text("This phone")
        } footer: {
            switch manager.pushMode {
            case .unavailable:
                Text("This server has no Apple push key and its operator turned off the HiBoss push relay. New requests appear when you open HiBoss.")
            case .relay:
                Text("This server sends notifications through the HiBoss push relay, encrypted for this iPhone. Live Activities update only while HiBoss is open.")
                    .accessibilityIdentifier("settings-push-relay")
            case .direct, nil:
                EmptyView()
            }
        }
        .task { await manager.refreshPushMode() }
    }

    @ViewBuilder
    private var permissionRows: some View {
        LabeledContent("Notifications") { Text(verbatim: push.label) }
        if push.isEnabled {
            deviceStatus
            Button("Notification settings") { push.openSystemSettings() }
        } else {
            Button {
                if push.mustOpenSystemSettings { push.openSystemSettings() } else { push.request() }
            } label: {
                if push.mustOpenSystemSettings {
                    Text("Open Settings to Enable")
                } else {
                    Text("Enable Notifications")
                }
            }
            .disabled(push.isRequesting || !push.hasLoaded)
        }
        if push.isWaitingForPermission {
            SettingsWaitView(title: "Waiting for notification permission…", actionTitle: "Check again") {
                Task { await push.refresh() }
            }
        }
        if let failure = push.failureMessage {
            Label { Text(verbatim: failure) } icon: { Image(systemName: "exclamationmark.triangle") }
                .foregroundStyle(Theme.negative)
        }
    }

    @ViewBuilder
    private var deviceStatus: some View {
        switch manager.registration {
        case .idle:
            Text("Not registered").foregroundStyle(Theme.ink2)
            retryRegistration
        case .registering:
            SettingsWaitView(title: "Registering this phone…", actionTitle: "Go Back") { dismiss() }
        case .registered:
            Label("Registered", systemImage: "checkmark.circle.fill").foregroundStyle(Theme.positive)
        case let .failed(message):
            Label { Text(verbatim: message) } icon: { Image(systemName: "exclamationmark.triangle") }
                .foregroundStyle(Theme.negative)
            retryRegistration
        }
    }

    private var retryRegistration: some View {
        Button("Register this phone") { Task { await manager.registerIfAuthorized() } }
    }
}
