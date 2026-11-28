// One notification overview: permission, current delivery rules, timing, privacy and decision alerts.
// Exports: SettingsNotificationsView, backed by the existing preference draft.
// Dependencies: SwiftUI, HibossKit, SettingsPermissionSection, PreferencesFeedbackSection, Theme.

import HibossKit
import SwiftUI

struct SettingsNotificationsView: View {
    @ObservedObject var store: PreferencesStore
    @ObservedObject var push: PushStatusStore
    let api: HibossAPI?
    let onDecisionAlertsChanged: (Bool) -> Void

    var body: some View {
        Form {
            SettingsPermissionSection(push: push)
            if store.hasLoaded {
                decisionSection
                PushTieringSection(store: store)
                Section {
                    NavigationLink {
                        SettingsQuietHoursView(store: store, api: api)
                    } label: {
                        LabeledContent("Quiet Hours") {
                            let hours = store.quietHours
                            if hours.enabled {
                                Text(verbatim: "\(hours.start)–\(hours.end)")
                            } else {
                                Text("Off")
                            }
                        }
                    }
                    .accessibilityIdentifier("settings-quiet-hours-link")
                    privacyRow
                }
            }
            PreferencesFeedbackSection(store: store, api: api)
        }
        .formStyle(.grouped)
        .contentMargins(.horizontal, Space.m, for: .scrollContent)
        .navigationTitle("Notifications")
        .settingsPage(preferences: store)
    }

    private var decisionSection: some View {
        Section {
            Toggle("Alert on decisions", isOn: Binding(
                get: { store.decisionAlerts },
                set: {
                    store.setDecisionAlerts($0)
                    onDecisionAlertsChanged($0)
                }
            ))
        } footer: {
            Text("Decisions can alert at normal priority, including on the lock screen and Dynamic Island.")
        }
    }

    private var privacyRow: some View {
        Toggle(isOn: Binding(get: { store.privatePush }, set: { store.setPrivatePush($0) })) {
            VStack(alignment: .leading, spacing: Space.xxs) {
                Text("Private Notifications")
                Text("Show a generic alert. Message content loads from your server when you open HiBoss.")
                    .font(.caption)
                    .foregroundStyle(Theme.ink2)
            }
        }
        .accessibilityIdentifier("settings-private-notifications")
    }
}

struct SettingsQuietHoursView: View {
    @ObservedObject var store: PreferencesStore
    let api: HibossAPI?

    var body: some View {
        Form {
            QuietHoursSection(store: store)
            PreferencesFeedbackSection(store: store, api: api)
        }
        .formStyle(.grouped)
        .contentMargins(.horizontal, Space.m, for: .scrollContent)
        .navigationTitle("Quiet Hours")
        .settingsPage(preferences: store)
    }
}
