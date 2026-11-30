// One status or alert row (a ×N fold group) on the bot-channel screen, collapsed or expanded.
// Exports BotEventRow. Warnings and criticals always show the full description and the two
// actions; status rows show them only when expanded. Expanded state belongs to the caller.
// Dependencies: SwiftUI, BotFoldGroup, BotChannelPalette, BotEventSpeech, the detail and action views.

import SwiftUI

public struct BotEventRow: View {
    private let group: BotFoldGroup
    private let palette: BotChannelPalette
    private let layout: BotRowLayout
    @Binding private var isExpanded: Bool
    @Environment(\.openURL) private var openURL
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var copies = 0
    @State private var copied = false

    public init(group: BotFoldGroup, palette: BotChannelPalette, layout: BotRowLayout = .compact,
                isExpanded: Binding<Bool>) {
        self.group = group
        self.palette = palette
        self.layout = layout
        _isExpanded = isExpanded
    }

    private var event: BotEvent { group.latest }
    private var isAlert: Bool { event.kind == .alert }
    private var canExpand: Bool { event.hasDetails || group.count > 1 || (!isAlert && event.actionAddress != nil) }
    private var explorerURL: URL? { event.actionAddress.flatMap(event.explorerURL(for:)) }

    public var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            header
            Group {
                chips
                if isAlert || isExpanded, let description = event.description {
                    BotDescriptionText(description, addresses: event.addresses, palette: palette)
                }
                if (isAlert || isExpanded), event.actionAddress != nil || explorerURL != nil {
                    BotRowActions(event: event, explorerURL: explorerURL, prominent: isAlert, palette: palette,
                                  copies: $copies, copied: $copied)
                }
                if isExpanded {
                    BotEventDetails(group: group, palette: palette, layout: layout)
                }
            }
            .padding(.leading, 24)
        }
        .padding(.vertical, 10)
        .padding(.horizontal, 12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(palette.soft(for: event))
        .overlay(alignment: .leading) { Rectangle().fill(palette.edge(for: event)).frame(width: 4) }
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .contentShape(Rectangle())
        .onTapGesture { if canExpand { isExpanded.toggle() } }
        .copyFeedback(copies: copies, copied: $copied)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(BotEventSpeech.label(for: group))
        .accessibilityHint(BotEventSpeech.hint(for: group) ?? "")
        .accessibilityValue(copied ? kitL("Copied") : "")
        .accessibilityActions { accessibilityActions }
        .accessibilityIdentifier("bot-event-row")
    }

    private var header: some View {
        let title = Text(MessageMarkdown.inline(event.title)).font(.headline)
            .lineLimit(isExpanded || typeSize.isAccessibilitySize ? nil : 1)
        let time = Text(verbatim: BotFormat.time(event.time)).font(.caption).monospacedDigit()
            .foregroundStyle(palette.tertiary)
        return HStack(alignment: .firstTextBaseline, spacing: 8) {
            Image(systemName: BotFormat.glyph(for: event)).foregroundStyle(palette.tint(for: event))
                .frame(width: 16)
            if typeSize.isAccessibilitySize {
                VStack(alignment: .leading, spacing: 2) { title; time }
                Spacer(minLength: 0)
            } else {
                title
                Spacer(minLength: 4)
                time
            }
            if canExpand {
                Image(systemName: "chevron.down").font(.caption.weight(.semibold))
                    .foregroundStyle(palette.tertiary)
                    .rotationEffect(.degrees(isExpanded ? 180 : 0))
            }
        }
    }

    @ViewBuilder private var chips: some View {
        if !event.keyFields.isEmpty || group.count > 1 {
            BotFlowLayout {
                ForEach(event.keyFields, id: \.self) { field in
                    BotChip(text: field.value, tag: field.isTag, palette: palette)
                }
                if group.count > 1 {
                    Text(verbatim: "×\(group.count)").font(.caption.weight(.bold))
                        .foregroundStyle(palette.tint(for: event))
                        .padding(.horizontal, 8).padding(.vertical, 2)
                        .background(isAlert ? palette.soft(for: event) : palette.chipFill, in: Capsule())
                        .overlay(Capsule().strokeBorder(palette.tint(for: event).opacity(0.35)))
                        .accessibilityIdentifier("bot-event-repeat")
                    Text(verbatim: BotFormat.span(group.timeSpan)).font(.caption).monospacedDigit()
                        .foregroundStyle(palette.tertiary)
                }
            }
        }
    }

    @ViewBuilder private var accessibilityActions: some View {
        if let address = event.actionAddress {
            Button(event.topUpAddress != nil ? kitL("Copy top-up address") : kitL("Copy address")) {
                CopyableTextBlock.copy(address.value)
                copied = true
                copies += 1
            }
        }
        if let explorerURL {
            Button(kitL("Open in explorer")) { openURL(explorerURL) }
        }
        if canExpand {
            Button(isExpanded ? kitL("Hide details") : kitL("Show details")) { isExpanded.toggle() }
        }
    }
}

/// A key-field value: the coloured discriminator tag, or a neutral chip.
struct BotChip: View {
    let text: String
    let tag: Bool
    let palette: BotChannelPalette
    var small = false

    var body: some View {
        Text(verbatim: text)
            .font(small ? .caption2.weight(.semibold) : .caption.weight(.semibold))
            .foregroundStyle(tag ? palette.live : palette.secondary)
            .padding(.horizontal, small ? 6 : 8)
            .padding(.vertical, small ? 1 : 3)
            .background(tag ? palette.liveSoft : palette.chipFill,
                        in: RoundedRectangle(cornerRadius: 6, style: .continuous))
    }
}
