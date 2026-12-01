// A middle-truncated address or transaction hash (`0x5EED…FEE1`) that copies its full value on tap.
// Exports AddressChip. Long-press or right-click offers Copy, Open in explorer and Share; on the
// Mac, hovering shows the full value. VoiceOver reads "Address ending FEE1", never every character.
// Dependencies: SwiftUI, BotAddress, CopyableTextBlock's pasteboard and copy feedback.

import SwiftUI

public struct AddressChip: View {
    private let address: BotAddress
    private let explorerURL: URL?
    private let palette: BotChannelPalette
    @Environment(\.openURL) private var openURL
    @State private var copies = 0
    @State private var copied = false

    public init(_ address: BotAddress, explorerURL: URL?, palette: BotChannelPalette) {
        self.address = address
        self.explorerURL = explorerURL
        self.palette = palette
    }

    public var body: some View {
        Button(action: copy) {
            HStack(spacing: 4) {
                Text(verbatim: address.short).font(.footnote.monospaced())
                Image(systemName: copied ? "checkmark" : "doc.on.doc")
                    .font(.caption2).foregroundStyle(copied ? palette.settled : palette.tertiary)
                    .accessibilityHidden(true)
            }
            .foregroundStyle(.primary)
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(palette.chipFill, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .fixedSize()
        .help(address.value)
        .contextMenu { menu }
        .copyFeedback(copies: copies, copied: $copied)
        .accessibilityLabel(address.accessibilityLabel)
        .accessibilityValue(copied ? kitL("Copied") : "")
        .accessibilityHint(kitL("Copies the full value"))
        .accessibilityIdentifier("bot-address-chip")
    }

    @ViewBuilder private var menu: some View {
        Button(action: copy) { Label(kitL("Copy"), systemImage: "doc.on.doc") }
        if let explorerURL {
            Button { openURL(explorerURL) } label: { Label(kitL("Open in explorer"), systemImage: "safari") }
        }
        ShareLink(item: address.value) { Label(kitL("Share"), systemImage: "square.and.arrow.up") }
    }

    private func copy() {
        CopyableTextBlock.copy(address.value)
        copied = true
        copies += 1
    }
}
