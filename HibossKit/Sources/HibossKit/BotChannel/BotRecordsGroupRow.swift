// Consecutive records of one template as one row: "3 × Deploys", the group total when the template
// has a number, then one line per record (BotRecordLine). The group has its own collapse: folded,
// it shows the latest three lines and "Show all N"; open, every line. Each line opens in place to
// its full embed; which lines are open is kept per record id by the caller.
// Exports BotRecordsGroupRow. Dependencies: SwiftUI, BotRecordsGroup, BotRecordLine, RecordFormat.

import SwiftUI

public struct BotRecordsGroupRow: View {
    /// Lines a folded group shows.
    public static let preview = 3

    private let group: BotRecordsGroup
    private let palette: BotChannelPalette
    private let layout: BotRowLayout
    @Binding private var isExpanded: Bool
    @Binding private var expandedRecords: Set<String>

    /// `isExpanded` is the group's own collapse; `expandedRecords` holds the open lines' record ids.
    public init(group: BotRecordsGroup, palette: BotChannelPalette, layout: BotRowLayout = .compact,
                isExpanded: Binding<Bool>, expandedRecords: Binding<Set<String>>) {
        self.group = group
        self.palette = palette
        self.layout = layout
        _isExpanded = isExpanded
        _expandedRecords = expandedRecords
    }

    private var records: [BotRecord] { group.records }
    private var canFold: Bool { records.count > Self.preview }
    private var shown: [BotRecord] { canFold && !isExpanded ? Array(records.prefix(Self.preview)) : records }

    public var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            header
            VStack(alignment: .leading, spacing: 0) {
                ForEach(shown) { record in
                    BotRecordLine(record: record, event: group.event(for: record), card: group.card(for: record),
                                  template: group.template, palette: palette, layout: layout,
                                  isExpanded: lineBinding(record.id))
                }
                if canFold, !isExpanded {
                    Button(kitL("Show all \(records.count)")) { isExpanded = true }
                        .font(.caption.weight(.semibold)).foregroundStyle(palette.live).buttonStyle(.plain)
                        .padding(.vertical, 5)
                        .accessibilityIdentifier("bot-records-show-all")
                }
            }
            .padding(.leading, 24)
        }
        .padding(.vertical, 10)
        .padding(.horizontal, 12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(palette.surface)
        .overlay(alignment: .leading) { Rectangle().fill(palette.settled).frame(width: 4) }
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("bot-records-group")
    }

    private var header: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Image(systemName: "checkmark.circle.fill").foregroundStyle(palette.settled).frame(width: 16)
            Text(verbatim: RecordFormat.times(records.count, group.name)).font(.headline).lineLimit(1)
            Spacer(minLength: 4)
            if let total = group.totalUnits, let template = group.template {
                Text(verbatim: template.format(units: total)).font(.subheadline.weight(.semibold))
                    .monospacedDigit().lineLimit(1).fixedSize()
            }
            if canFold {
                Image(systemName: "chevron.down").font(.caption.weight(.semibold))
                    .foregroundStyle(palette.tertiary).rotationEffect(.degrees(isExpanded ? 180 : 0))
            }
        }
        .contentShape(Rectangle())
        .onTapGesture { if canFold { isExpanded.toggle() } }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(BotEventSpeech.label(for: group))
        .accessibilityHint(BotEventSpeech.hint(for: group))
        .accessibilityAddTraits(.isHeader)
        .accessibilityActions {
            if canFold {
                Button(isExpanded ? kitL("Hide details") : kitL("Show details")) { isExpanded.toggle() }
            }
        }
    }

    private func lineBinding(_ id: String) -> Binding<Bool> {
        Binding(get: { expandedRecords.contains(id) }, set: { open in
            if open { expandedRecords.insert(id) } else { expandedRecords.remove(id) }
        })
    }
}
