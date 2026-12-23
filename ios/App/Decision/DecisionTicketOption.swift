// Equal-styled ticket actions and their alphabetic keys.
// Dependencies: SwiftUI and the shared semantic foreground colors.

import SwiftUI

struct DecisionTicketOption: View {
    let key: String
    let option: String
    let detail: String?
    let isDefault: Bool
    let submitting: Bool
    var compactTile = false
    let onChoose: () -> Void
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.dynamicTypeSize) private var textSize

    var body: some View {
        Button(action: onChoose) {
            HStack(alignment: textSize.isAccessibilitySize ? .top : .center, spacing: 10) {
                if compactTile {
                    VStack(alignment: .leading, spacing: 4) {
                        HStack(spacing: 6) {
                            keycap
                            title
                        }
                        OptionDescriptionText(text: detail)
                    }
                } else {
                    keycap
                    VStack(alignment: .leading, spacing: 2) {
                        title
                        OptionDescriptionText(text: detail)
                    }
                }
                Spacer(minLength: 0)
                if submitting { DelayedProgressView(tint: Theme.ink) }
            }
            .fixedSize(horizontal: false, vertical: true)
            .padding(.horizontal, 12).padding(.vertical, 8)
            .frame(minHeight: 58, maxHeight: .infinity)
            .foregroundStyle(Theme.ink)
            .background(fill, in: shape)
            .overlay { shape.strokeBorder(.primary.opacity(0.22)) }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier(option)
        .accessibilityLabel(Text(verbatim: [key, option, detail].compactMap { $0 }.joined(separator: ". ")))
        .accessibilityValue(isDefault ? Text("Default") : Text(verbatim: ""))
        .accessibilityHint(isDefault ? Text("Selected automatically when time runs out") : Text(verbatim: ""))
    }

    private var shape: RoundedRectangle { RoundedRectangle(cornerRadius: Radius.medium, style: .continuous) }

    /// A choice that can be tapped stands on its own surface; a grey wash would read as disabled.
    private var fill: Color {
        guard isEnabled else { return Theme.surface2 }
        return colorScheme == .dark ? Color.white.opacity(0.08) : Theme.surface
    }

    private var title: some View {
        Text(verbatim: option).font(.subheadline.weight(.semibold))
    }

    private var keycap: some View {
        Text(verbatim: key).font(.caption.weight(.semibold))
            .padding(4)
            .frame(minWidth: 22, minHeight: 22)
            .overlay { RoundedRectangle(cornerRadius: 6).strokeBorder(Color.secondary.opacity(0.5)) }
    }

    static func key(at index: Int) -> String {
        let alphabet = Array("ABCDEFGHIJKLMNOPQRSTUVWXYZ")
        let letter = String(alphabet[index % alphabet.count])
        return index < alphabet.count ? letter : key(at: index / alphabet.count - 1) + letter
    }
}

struct DecisionTicketOptionStack: Layout {
    var sideBySide = false
    private let spacing: CGFloat = 8

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let count = CGFloat(subviews.count)
        guard count > 0 else { return .zero }
        let gaps = spacing * (count - 1)
        let width = sideBySide ? proposal.width.map { max(0, ($0 - gaps) / count) } : proposal.width
        let sizes = subviews.map { $0.sizeThatFits(ProposedViewSize(width: width, height: nil)) }
        let tileWidth = width ?? sizes.map(\.width).max() ?? 0
        let tileHeight = sizes.map(\.height).max() ?? 0
        return sideBySide ? CGSize(width: tileWidth * count + gaps, height: tileHeight)
            : CGSize(width: tileWidth, height: tileHeight * count + gaps)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        guard !subviews.isEmpty else { return }
        let count = CGFloat(subviews.count)
        let gaps = spacing * (count - 1)
        let width = sideBySide ? max(0, (bounds.width - gaps) / count) : bounds.width
        let height = sideBySide ? bounds.height : max(0, (bounds.height - gaps) / count)
        let size = ProposedViewSize(width: width, height: height)
        for (index, tile) in subviews.enumerated() {
            let x = bounds.minX + (sideBySide ? CGFloat(index) * (width + spacing) : 0)
            let y = bounds.minY + (sideBySide ? 0 : CGFloat(index) * (height + spacing))
            tile.place(at: CGPoint(x: x, y: y), anchor: .topLeading, proposal: size)
        }
    }
}
