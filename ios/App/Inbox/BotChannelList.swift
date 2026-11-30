// The bot-channel list body: the category filter and the day-grouped event rows.
// Exports BotChannelFilterBar and BotChannelSections. Expanded state is kept by row id in the
// screen, so a row stays open while it scrolls away and back.
// Dependencies: SwiftUI, HibossKit bot-channel rows and grouping, Theme.

import HibossKit
import SwiftUI

/// All · Alerts · Fills · Status with counts. Fills appears only for a channel that has had fills.
struct BotChannelFilterBar: View {
    let counts: BotFilterCounts
    let showsFills: Bool
    @Binding var selection: BotFilter

    private var segments: [BotFilter] {
        BotFilter.allCases.filter { $0 != .fills || showsFills }
    }

    var body: some View {
        Picker(selection: $selection) {
            ForEach(segments, id: \.self) { filter in
                Text(verbatim: label(filter)).monospacedDigit().tag(filter)
            }
        } label: {
            Text("Show")
        }
        .pickerStyle(.segmented)
        .accessibilityIdentifier("bot-filter")
    }

    private func label(_ filter: BotFilter) -> String {
        let count = counts[filter]
        switch filter {
        case .all: return String(localized: "All \(count)")
        case .alerts: return String(localized: "Alerts \(count)")
        case .fills: return String(localized: "Fills \(count)")
        case .status: return String(localized: "Status \(count)")
        }
    }
}

struct BotChannelSections: View {
    let sections: [BotDaySection]
    let layout: BotRowLayout
    let palette: BotChannelPalette
    @Binding var expanded: Set<MessageID>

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
            BotEventRow(group: group, palette: palette, layout: layout, isExpanded: binding(item.id))
        case let .fills(group):
            BotFillsGroupRow(group: group, palette: palette, layout: layout, isExpanded: binding(item.id))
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
