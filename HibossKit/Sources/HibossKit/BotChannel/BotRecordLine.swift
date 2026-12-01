// One record in a grouped row: its columns in order and the time. A split-by value is a tag;
// numbers align right with tabular digits and never truncate; text columns truncate. Tapping the
// line opens it in place to the full embed (description, every field with address chips and
// links, footer and the embed's time, the card link); a second tap closes it. On the Mac the
// line's context menu copies the message text. Exports internal BotRecordLine and BotEmbedDetails.
// Dependencies: SwiftUI, BotRecord, BotEvent, MessageEmbed, BotFieldList, BotChip, CopyableTextBlock.

import SwiftUI

struct BotRecordLine: View {
    let record: BotRecord
    let event: BotEvent?
    let card: MessageEmbed?
    let template: BotRecordTemplate?
    let palette: BotChannelPalette
    let layout: BotRowLayout
    @Binding var isExpanded: Bool
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            summary
                .contentShape(Rectangle())
                .onTapGesture { isExpanded.toggle() }
                .accessibilityElement(children: .combine)
                .accessibilityAddTraits(.isButton)
                .accessibilityHint(isExpanded ? kitL("Hide details") : kitL("Show details"))
                .accessibilityAction { isExpanded.toggle() }
                .accessibilityIdentifier("bot-record-line")
            if isExpanded, let event {
                BotEmbedDetails(card: card, event: event, time: record.time, palette: palette, layout: layout)
                    .padding(.bottom, 4)
                    .accessibilityIdentifier("bot-record-details")
            }
        }
        .padding(.vertical, 5)
        .overlay(alignment: .top) { Rectangle().fill(palette.hairline).frame(height: 0.5) }
        #if os(macOS)
        .contextMenu {
            if let event {
                Button(kitL("Copy message text")) { CopyableTextBlock.copy(event.messageText) }
            }
        }
        #endif
    }

    @ViewBuilder private var summary: some View {
        let columns = record.columns(orderedBy: template?.columns).filter { !$0.value.isEmpty }
        let texts = Array(columns.filter { !$0.isNumber }.enumerated())
        let numbers = columns.filter(\.isNumber)
        if typeSize.isAccessibilitySize {
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) { ForEach(texts, id: \.element) { text($1, first: $0 == 0) } }
                HStack(spacing: 8) { Spacer(minLength: 4); ForEach(numbers, id: \.self, content: number); time }
            }
        } else {
            HStack(spacing: 8) {
                ForEach(texts, id: \.element) { text($1, first: $0 == 0) }
                Spacer(minLength: 4)
                ForEach(numbers, id: \.self, content: number)
                time
                Image(systemName: "chevron.down").font(.caption2.weight(.semibold)).foregroundStyle(palette.tertiary)
                    .rotationEffect(.degrees(isExpanded ? 180 : 0)).accessibilityHidden(true)
            }
        }
    }

    /// A split-by value is a tag; the first text column reads as the line's subject.
    @ViewBuilder private func text(_ column: BotRecordColumn, first: Bool) -> some View {
        if template?.seriesNames.contains(column.value) == true {
            BotChip(text: column.value, tag: true, palette: palette, small: true).lineLimit(1)
        } else {
            Text(verbatim: column.value).font(.subheadline).lineLimit(1)
                .foregroundStyle(first ? Color.primary : palette.secondary)
        }
    }

    /// The amount and time never wrap; text columns truncate first.
    private func number(_ column: BotRecordColumn) -> some View {
        Text(verbatim: column.value).font(.subheadline.weight(.semibold)).monospacedDigit()
            .lineLimit(1).fixedSize()
    }

    private var time: some View {
        Text(verbatim: BotFormat.time(record.time)).font(.caption).monospacedDigit()
            .foregroundStyle(palette.tertiary).lineLimit(1).fixedSize()
    }
}

/// The full embed behind a record: what an expanded status row shows, for this one card.
struct BotEmbedDetails: View {
    let card: MessageEmbed?
    let event: BotEvent
    let time: Date
    let palette: BotChannelPalette
    let layout: BotRowLayout
    @Environment(\.openURL) private var openURL

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let description = card?.description ?? (card == nil ? event.description : nil) {
                BotDescriptionText(description, addresses: event.addresses, palette: palette)
            }
            let fields = card?.fields ?? event.fields
            if !fields.isEmpty { BotFieldList(fields: fields, event: event, palette: palette, layout: layout) }
            Text(verbatim: footerLine).font(.caption).foregroundStyle(palette.tertiary)
            if let url = card?.url {
                Button { openURL(url) } label: {
                    Label { Text(verbatim: url.host() ?? url.absoluteString) } icon: { Image(systemName: "link") }
                }
                .font(.caption.weight(.semibold)).foregroundStyle(palette.live).buttonStyle(.plain)
            }
        }
    }

    /// The footer and the embed's own time (else when the message arrived).
    private var footerLine: String {
        let stamp = (card?.timestamp ?? time).formatted(date: .abbreviated, time: .shortened)
        return [card?.footer.map(BotFormat.plain), stamp].compactMap { $0 }.joined(separator: " · ")
    }
}
