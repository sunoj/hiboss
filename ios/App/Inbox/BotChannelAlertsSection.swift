// "Mark all handled" in the bot channel's info sheet: every alert that has arrived becomes handled on all
// of the boss's devices (display state only; notifications never change). Disabled, not hidden, when
// nothing is unhandled, so the sheet never shifts. Exports BotChannelAlertsSection.
// Dependencies: SwiftUI, HibossKit ChannelAlertsStore and BotEvent, Theme.

import HibossKit
import SwiftUI

struct BotChannelAlertsSection: View {
    let sessionID: String
    /// The channel's loaded events, so an older unhandled alert also counts.
    let events: [BotEvent]
    @Environment(\.channelAlerts) private var alerts

    var body: some View {
        if let alerts, alerts.isAvailable {
            Section {
                Button {
                    Task { await alerts.markAll(sessionID: sessionID) }
                } label: {
                    Label("Mark all handled", systemImage: "checkmark.circle")
                }
                .disabled(!alerts.hasUnhandled(sessionID: sessionID, events: events))
                .accessibilityIdentifier("channel-info-mark-all-handled")
                if let error = alerts.writeError {
                    Text(verbatim: error).font(.footnote).foregroundStyle(Theme.negative)
                }
            } header: {
                Text("Alerts")
            } footer: {
                Text("Mark every alert in this channel handled on all your devices")
            }
        }
    }
}
