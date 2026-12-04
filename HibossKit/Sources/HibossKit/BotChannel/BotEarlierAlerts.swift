// The line above a bot channel's events when unhandled alerts sit below the loaded page: how many,
// and "Mark all handled", so an alert nobody can see never keeps the sidebar warning alive.
// Exports BotEarlierAlerts. Dependencies: SwiftUI, ChannelAlertsStore, ActionRow, BotChannelPalette.

import SwiftUI

public struct BotEarlierAlerts: View {
    private let sessionID: String
    private let events: [BotEvent]
    private let palette: BotChannelPalette
    @Environment(\.channelAlerts) private var alerts

    public init(sessionID: String, events: [BotEvent], palette: BotChannelPalette) {
        self.sessionID = sessionID
        self.events = events
        self.palette = palette
    }

    public var body: some View {
        if let alerts, alerts.hasLoaded, case let count = alerts.earlierUnhandled(sessionID: sessionID, loaded: events),
           count > 0 {
            ActionRow(spacing: 8) {
                Label(kitL("\(count) earlier unhandled alerts"), systemImage: "exclamationmark.triangle")
                    .font(.subheadline).foregroundStyle(palette.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            } trailing: {
                Button(kitL("Mark all handled")) { Task { await alerts.markAll(sessionID: sessionID) } }
                    .buttonStyle(BotQuietButtonStyle(fill: palette.chipFill, text: palette.live))
                    .help(kitL("Mark every alert in this channel handled on all your devices"))
                    .accessibilityIdentifier("bot-earlier-alerts.mark-all")
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .background(palette.surface, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay { RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(palette.hairline) }
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("bot-earlier-alerts")
        }
    }
}
