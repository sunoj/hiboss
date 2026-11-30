// Consecutive fills as one row: "3 orders filled", the net sum, then one line per fill with
// network, pair, provider, net and time. On iPhone the tx and order appear only when expanded;
// wide layouts show the tx always. Exports BotFillsGroupRow.
// Dependencies: SwiftUI, BotFillsGroup, BotFill, AddressChip, BotChip, BotChannelPalette.

import SwiftUI

public struct BotFillsGroupRow: View {
    private let group: BotFillsGroup
    private let palette: BotChannelPalette
    private let layout: BotRowLayout
    @Binding private var isExpanded: Bool
    @Environment(\.dynamicTypeSize) private var typeSize

    public init(group: BotFillsGroup, palette: BotChannelPalette, layout: BotRowLayout = .compact,
                isExpanded: Binding<Bool>) {
        self.group = group
        self.palette = palette
        self.layout = layout
        _isExpanded = isExpanded
    }

    private var canExpand: Bool { group.fills.contains { $0.tx != nil || $0.order != nil } }

    public var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            header
            VStack(alignment: .leading, spacing: 0) {
                ForEach(group.fills) { fill in line(fill) }
            }
            .padding(.leading, 24)
        }
        .padding(.vertical, 10)
        .padding(.horizontal, 12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(palette.surface)
        .overlay(alignment: .leading) { Rectangle().fill(palette.settled).frame(width: 4) }
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .contentShape(Rectangle())
        .onTapGesture { if canExpand { isExpanded.toggle() } }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(BotEventSpeech.label(for: group))
        .accessibilityHint(BotEventSpeech.hint(for: group))
        .accessibilityActions {
            if canExpand {
                Button(isExpanded ? kitL("Hide details") : kitL("Show details")) { isExpanded.toggle() }
            }
        }
        .accessibilityIdentifier("bot-fills-group")
    }

    private var header: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Image(systemName: "checkmark.circle.fill").foregroundStyle(palette.settled).frame(width: 16)
            Text(kitL("\(group.fills.count) orders filled")).font(.headline)
            Spacer(minLength: 4)
            Text(verbatim: BotFormat.money(units: group.netUnits)).font(.subheadline.weight(.semibold))
                .monospacedDigit().foregroundStyle(group.netUnits > 0 ? palette.settled : .primary)
            if canExpand {
                Image(systemName: "chevron.down").font(.caption.weight(.semibold))
                    .foregroundStyle(palette.tertiary).rotationEffect(.degrees(isExpanded ? 180 : 0))
            }
        }
    }

    private func line(_ fill: BotFill) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            if typeSize.isAccessibilitySize {
                HStack(spacing: 6) { network(fill); pair(fill) }
                HStack(spacing: 8) { provider(fill); Spacer(minLength: 4); net(fill); time(fill) }
            } else {
                HStack(spacing: 8) {
                    network(fill)
                    pair(fill)
                    provider(fill)
                    if layout == .wide, let tx = fill.tx { AddressChip(tx, explorerURL: fill.txURL, palette: palette) }
                    Spacer(minLength: 4)
                    net(fill)
                    time(fill)
                }
            }
            if isExpanded { references(fill) }
        }
        .padding(.vertical, 5)
        .overlay(alignment: .top) { Rectangle().fill(palette.hairline).frame(height: 0.5) }
    }

    @ViewBuilder private func network(_ fill: BotFill) -> some View {
        if let network = fill.network { BotChip(text: network, tag: true, palette: palette, small: true) }
    }

    @ViewBuilder private func pair(_ fill: BotFill) -> some View {
        if let pair = fill.pair { Text(MessageMarkdown.inline(pair)).font(.subheadline).lineLimit(1) }
    }

    @ViewBuilder private func provider(_ fill: BotFill) -> some View {
        if let provider = fill.provider {
            Text(verbatim: provider).font(.caption).foregroundStyle(palette.tertiary).lineLimit(1)
        }
    }

    private func net(_ fill: BotFill) -> some View {
        let positive = (fill.netUnits ?? 0) > 0
        let text = fill.netUnits.map { BotFormat.money(units: $0) } ?? fill.net ?? "—"
        // The amount and time never wrap; the pair and provider truncate first.
        return Text(verbatim: text).font(.subheadline.weight(.semibold)).monospacedDigit()
            .foregroundStyle(positive ? palette.settled : .primary).lineLimit(1).fixedSize()
    }

    private func time(_ fill: BotFill) -> some View {
        Text(verbatim: BotFormat.time(fill.time)).font(.caption).monospacedDigit().foregroundStyle(palette.tertiary).lineLimit(1).fixedSize()
    }

    /// The tx (only here on iPhone; inline on wide layouts) and the order.
    @ViewBuilder private func references(_ fill: BotFill) -> some View {
        BotFlowLayout {
            if layout == .compact, let tx = fill.tx {
                Text(kitL("tx")).font(.caption).foregroundStyle(palette.secondary)
                AddressChip(tx, explorerURL: fill.txURL, palette: palette)
            }
            if let order = fill.order {
                Text(kitL("order")).font(.caption).foregroundStyle(palette.secondary)
                AddressChip(order, explorerURL: nil, palette: palette)
            }
        }
    }
}
