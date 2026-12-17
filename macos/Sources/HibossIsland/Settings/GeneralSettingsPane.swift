// General pane for this Mac's startup, Dock, menu bar and notch drop target preferences.
// Exports: GeneralSettingsPane.
// Dependencies: AppKit, SwiftUI, AppSettings, LaunchAtLoginController and IslandDropToggle.

import AppKit
import SwiftUI

struct GeneralSettingsPane: View {
    @ObservedObject var settings: AppSettings
    @ObservedObject var launchAtLogin: LaunchAtLoginController

    var body: some View {
        Form {
            Section {
                // Never gated on status: SMAppService reports .notFound for a
                // bundle Launch Services has not caught up with, and greying the
                // toggle out then hides a switch that would have worked.
                Toggle(
                    L("Open at login"),
                    isOn: Binding(
                        get: { launchAtLogin.isEnabled },
                        set: { launchAtLogin.setEnabled($0) }
                    )
                )
            } header: {
                Text(L("Startup"))
            } footer: {
                Text(launchAtLogin.explanation)
                    .foregroundStyle(.secondary)
            }
            Section {
                Toggle(L("Show in Dock"), isOn: $settings.showsInDock)
                    .disabled(!settings.showsStatusItem)
                Toggle(L("Show menu bar icon"), isOn: $settings.showsStatusItem)
                    .disabled(!settings.showsInDock)
            } footer: {
                Text(L("HiBoss stays reachable from the Dock or the menu bar, so one of them stays on."))
                    .foregroundStyle(.secondary)
            }
            Section {
                IslandDropToggle(preference: settings.islandDrop)
            } footer: {
                Text(L("Rest the pointer on the middle of the notch for a second to show a target for dropping files into the Box."))
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            launchAtLogin.refresh()
        }
    }
}
