// Pieces of BotEventRow: the description with shortened addresses, the one-tap actions, and the
// expanded field list (one per line on iPhone, three columns on Mac and iPad) with each repeat.
// Exports internal BotDescriptionText, BotRowActions, BotActionStyle, BotEventDetails, BotFieldValue.
// Dependencies: SwiftUI, BotEvent, BotAddress, AddressChip, BotFlowLayout, BotChannelPalette.

import SwiftUI

/// Markdown text in which every address reads `0x5EED…FEE1` in a monospaced chip; never truncated.
struct BotDescriptionText: View {
    let text: String
    let addresses: [BotAddress]
    let palette: BotChannelPalette

    init(_ text: String, addresses: [BotAddress], palette: BotChannelPalette) {
        self.text = text
        self.addresses = addresses
        self.palette = palette
    }

    var body: some View {
        Text(Self.attributed(text, addresses: addresses, chipFill: palette.chipFill))
            .font(.subheadline)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            .textSelection(.enabled)
    }

    static func attributed(_ text: String, addresses: [BotAddress], chipFill: Color) -> AttributedString {
        var result = MessageMarkdown.inline(text)
        for address in addresses {
            while let range = result.range(of: address.value) {
                var short = AttributedString(address.short)
                short.font = .subheadline.monospaced()
                short.backgroundColor = chipFill
                result.replaceSubrange(range, with: short)
            }
        }
        return result
    }
}

/// "Copy top-up address" (or "Copy address") and "Explorer"; Explorer is hidden without a URL.
struct BotRowActions: View {
    let event: BotEvent
    let explorerURL: URL?
    let prominent: Bool
    let palette: BotChannelPalette
    @Binding var copies: Int
    @Binding var copied: Bool
    @Environment(\.openURL) private var openURL
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let stack = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8)) : AnyLayout(HStackLayout(spacing: 8))
        stack {
            if let address = event.actionAddress {
                Button {
                    CopyableTextBlock.copy(address.value)
                    copied = true
                    copies += 1
                } label: {
                    Label(copied ? kitL("Copied") : copyTitle, systemImage: copied ? "checkmark" : "doc.on.doc")
                }
                .buttonStyle(BotActionStyle(fill: prominent ? palette.signal : palette.chipFill,
                                            text: prominent ? palette.onSignal : palette.live))
                .accessibilityIdentifier("bot-copy-address")
            }
            if let explorerURL {
                Button { openURL(explorerURL) } label: { Label(kitL("Explorer"), systemImage: "safari") }
                    .buttonStyle(BotActionStyle(fill: palette.chipFill, text: palette.live))
                    .accessibilityIdentifier("bot-explorer")
            }
        }
    }

    private var copyTitle: String {
        event.topUpAddress != nil ? kitL("Copy top-up address") : kitL("Copy address")
    }
}

/// A 34 pt visible button; on iOS the tap target grows to 44 pt.
struct BotActionStyle: ButtonStyle {
    let fill: Color
    let text: Color

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(text)
            .padding(.horizontal, 12)
            .frame(minHeight: 34)
            .background(fill, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            .opacity(configuration.isPressed ? 0.7 : 1)
        #if os(iOS)
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        #endif
    }
}

/// Every field as name/value, the footer and card time, and each folded repeat with what changed.
struct BotEventDetails: View {
    let group: BotFoldGroup
    let palette: BotChannelPalette
    let layout: BotRowLayout

    private var event: BotEvent { group.latest }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if !event.fields.isEmpty { fieldList }
            if let line = footerLine {
                Text(verbatim: line).font(.caption).foregroundStyle(palette.tertiary)
            }
            if group.count > 1 { repeats }
        }
        .padding(.top, 4)
    }

    @ViewBuilder private var fieldList: some View {
        let fields = Array(event.fields.enumerated())
        if layout == .wide {
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), alignment: .topLeading), count: 3),
                      alignment: .leading, spacing: 8) {
                ForEach(fields, id: \.offset) { _, field in
                    VStack(alignment: .leading, spacing: 2) {
                        name(field)
                        BotFieldValue(value: field.value, event: event, palette: palette)
                    }
                }
            }
        } else {
            VStack(alignment: .leading, spacing: 0) {
                ForEach(fields, id: \.offset) { _, field in
                    HStack(alignment: .firstTextBaseline, spacing: 12) {
                        name(field)
                        Spacer(minLength: 8)
                        BotFieldValue(value: field.value, event: event, palette: palette)
                            .multilineTextAlignment(.trailing)
                    }
                    .padding(.vertical, 6)
                    .overlay(alignment: .top) { Rectangle().fill(palette.hairline).frame(height: 0.5) }
                }
            }
        }
    }

    private func name(_ field: MessageEmbed.Field) -> some View {
        Text(MessageMarkdown.inline(field.name)).font(.caption).foregroundStyle(palette.secondary)
    }

    private var footerLine: String? {
        let parts = [event.footer.map(BotFormat.plain),
                     event.cardTime?.formatted(date: .abbreviated, time: .shortened)].compactMap { $0 }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    private var repeats: some View {
        VStack(alignment: .leading, spacing: 4) {
            ForEach(Array(group.events.enumerated()), id: \.element.id) { index, member in
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(verbatim: BotFormat.time(member.time)).font(.caption).monospacedDigit()
                        .foregroundStyle(palette.tertiary)
                    Text(change(at: index)).font(.caption).foregroundStyle(palette.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }

    /// What differs from the next older repeat: changed fields, else the description.
    private func change(at index: Int) -> AttributedString {
        let member = group.events[index]
        guard index + 1 < group.events.count else { return AttributedString(kitL("First")) }
        let older = group.events[index + 1]
        let changed = member.fields.filter { field in
            older.fields.first { $0.name == field.name }?.value != field.value
        }
        if !changed.isEmpty {
            let text = changed.map { "\(BotFormat.plain($0.name)) \(BotFormat.plain($0.value))" }.joined(separator: " · ")
            return BotDescriptionText.attributed(text, addresses: member.addresses, chipFill: palette.chipFill)
        }
        if let description = member.description, description != older.description {
            return BotDescriptionText.attributed(description, addresses: member.addresses, chipFill: palette.chipFill)
        }
        return AttributedString(kitL("No changes"))
    }
}

/// A field value; addresses and hashes inside it become tappable AddressChips.
struct BotFieldValue: View {
    let value: String
    let event: BotEvent
    let palette: BotChannelPalette

    var body: some View {
        let plain = BotFormat.plain(value)
        let matches = BotAddress.matches(in: plain)
        if matches.isEmpty {
            Text(MessageMarkdown.inline(value)).font(.subheadline).textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)
        } else {
            BotFlowLayout(spacing: 4) {
                ForEach(Array(segments(plain, matches).enumerated()), id: \.offset) { _, segment in
                    switch segment {
                    case let .text(text): Text(verbatim: text).font(.subheadline)
                    case let .address(address):
                        AddressChip(address, explorerURL: event.explorerURL(for: address), palette: palette)
                    }
                }
            }
        }
    }

    private enum Segment { case text(String), address(BotAddress) }

    private func segments(_ plain: String, _ matches: [BotAddress.Match]) -> [Segment] {
        var result: [Segment] = []
        var cursor = plain.startIndex
        for match in matches {
            let before = plain[cursor..<match.range.lowerBound].trimmingCharacters(in: .whitespaces)
            if !before.isEmpty { result.append(.text(before)) }
            result.append(.address(match.address))
            cursor = match.range.upperBound
        }
        let rest = plain[cursor...].trimmingCharacters(in: .whitespaces)
        if !rest.isEmpty { result.append(.text(rest)) }
        return result
    }
}
