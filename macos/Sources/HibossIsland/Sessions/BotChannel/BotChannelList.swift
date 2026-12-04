// Day-grouped bot-channel rows, newest first: fold groups as BotEventRow, record runs as
// BotRecordsGroupRow. Expanded state lives in the model per row id, so it survives scrolling and updates.
// Alert rows carry the Handled control from the account's ChannelAlertsStore.
// Exports BotChannelList. Dependencies: SwiftUI, HibossKit bot-channel rows, BotChannelModel.

import HibossKit
import SwiftUI

struct BotChannelList: View {
    @ObservedObject var model: BotChannelModel
    let palette: BotChannelPalette
    let now: Date
    @Environment(\.channelAlerts) private var alerts

    var body: some View {
        LazyVStack(alignment: .leading, spacing: 8) {
            BotEarlierAlerts(sessionID: model.sessionID, events: model.timeline.events, palette: palette)
            ForEach(model.sections) { section in
                Text(SessionThreadLogic.dayTitle(section.day, now: now))
                    .font(.subheadline.weight(.semibold)).foregroundStyle(TodayStyle.secondary)
                    .padding(.top, 8)
                    .accessibilityAddTraits(.isHeader)
                ForEach(section.items) { item in row(item) }
            }
        }
        .accessibilityIdentifier("bot-channel.list")
    }

    @ViewBuilder private func row(_ item: BotChannelItem) -> some View {
        let expanded = Binding(get: { model.isExpanded(item.id) }, set: { model.setExpanded(item.id, $0) })
        switch item {
        case let .event(group):
            BotEventRow(group: group, palette: palette, layout: .wide, isExpanded: expanded,
                        handling: alerts?.handling(for: group, sessionID: model.sessionID))
                .overlay { RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(palette.hairline) }
        case let .records(group):
            BotRecordsGroupRow(group: group, palette: palette, layout: .wide, isExpanded: expanded,
                               expandedRecords: Binding(get: { model.expandedRecords }, set: { model.expandedRecords = $0 }))
                .overlay { RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(palette.hairline) }
        }
    }
}
