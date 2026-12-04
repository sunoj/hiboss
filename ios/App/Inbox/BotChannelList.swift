// The bot-channel list body: the category filter and the day-grouped event and record rows.
// Exports BotChannelFilterBar and BotChannelSections. Expanded state is kept by row id in the
// screen, so a row stays open while it scrolls away and back. Alert rows carry the Handled control
// from the account's ChannelAlertsStore.
// Dependencies: SwiftUI, HibossKit bot-channel rows and grouping, Theme.

import HibossKit
import SwiftUI

/// All · one segment per active template · Alerts · Status, each with its count. Up to four
/// segments fit a segmented control; more scroll sideways as chips, so no name is cut short.
struct BotChannelFilterBar: View {
    let filters: [BotFilter]
    let title: (BotFilter) -> String
    @Binding var selection: BotFilter

    var body: some View {
        if filters.count > 4 {
            chips
        } else {
            Picker(selection: $selection) {
                ForEach(filters, id: \.self) { filter in
                    Text(verbatim: title(filter)).monospacedDigit().tag(filter)
                }
            } label: {
                Text("Show")
            }
            .pickerStyle(.segmented)
            .accessibilityIdentifier("bot-filter")
        }
    }

    private var chips: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: Space.xs) {
                ForEach(filters, id: \.self) { filter in
                    let selected = filter == selection
                    Button { selection = filter } label: {
                        Text(verbatim: title(filter)).font(.footnote.weight(.semibold)).monospacedDigit()
                            .lineLimit(1).fixedSize()
                            .foregroundStyle(selected ? Theme.live : Theme.ink2)
                            .padding(.horizontal, Space.s)
                            .frame(minHeight: 32)
                            .background(selected ? Theme.liveSoft : Theme.surface2, in: Capsule())
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(selected ? .isSelected : [])
                }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("bot-filter")
    }
}

struct BotChannelSections: View {
    let sessionID: String
    let sections: [BotDaySection]
    let layout: BotRowLayout
    let palette: BotChannelPalette
    @Binding var expanded: Set<MessageID>
    /// Record lines opened to their full message, by record id.
    @Binding var expandedRecords: Set<String>
    @Environment(\.channelAlerts) private var alerts

    var body: some View {
        ForEach(sections) { section in
            Text(verbatim: Self.dayTitle(section.day))
                .hbSectionHeader()
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.top, Space.s)
                .padding(.bottom, Space.xxs)
                .padding(.horizontal, Space.xxs)
            ForEach(section.items) { item in
                row(item)
                    .id(item.id)
                    .padding(.bottom, Space.xs)
            }
        }
    }

    @ViewBuilder private func row(_ item: BotChannelItem) -> some View {
        switch item {
        case let .event(group):
            BotEventRow(group: group, palette: palette, layout: layout, isExpanded: binding(item.id),
                        handling: alerts?.handling(for: group, sessionID: sessionID))
        case let .records(group):
            BotRecordsGroupRow(group: group, palette: palette, layout: layout, isExpanded: binding(item.id),
                               expandedRecords: $expandedRecords.animation(.snappy(duration: 0.2)))
        }
    }

    private func binding(_ id: MessageID) -> Binding<Bool> {
        Binding(get: { expanded.contains(id) }, set: { open in
            withAnimation(.snappy(duration: 0.2)) {
                if open { expanded.insert(id) } else { expanded.remove(id) }
            }
        })
    }

    /// "Today", "Yesterday", then the date.
    static func dayTitle(_ day: Date, calendar: Calendar = .current) -> String {
        if calendar.isDateInToday(day) { return String(localized: "Today") }
        if calendar.isDateInYesterday(day) { return String(localized: "Yesterday") }
        return day.formatted(.dateTime.weekday(.wide).month(.abbreviated).day())
    }
}
