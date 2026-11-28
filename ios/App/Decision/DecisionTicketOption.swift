// Equal-styled ticket actions and their alphabetic keys.
// Dependencies: SwiftUI and the shared semantic foreground colors.

import SwiftUI

struct DecisionTicketOption: View {
    let key: String
    let option: String
    let detail: String?
    let isDefault: Bool
    let submitting: Bool
    let onChoose: () -> Void

    var body: some View {
        Button(action: onChoose) {
            HStack(spacing: 10) {
                Text(verbatim: key).font(.caption.weight(.semibold))
                    .padding(4)
                    .frame(minWidth: 22, minHeight: 22)
                    .overlay { RoundedRectangle(cornerRadius: 6).strokeBorder(Color.secondary.opacity(0.5)) }
                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: option).font(.subheadline.weight(.semibold))
                    OptionDescriptionText(text: detail)
                }
                .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
                if submitting { DelayedProgressView(tint: Theme.ink) }
            }
            .padding(.horizontal, 12).padding(.vertical, 8)
            .frame(minHeight: 58, maxHeight: .infinity)
            .foregroundStyle(Theme.ink)
            .background(.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 14))
            .overlay { RoundedRectangle(cornerRadius: 14).strokeBorder(.primary.opacity(0.22)) }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier(option)
        .accessibilityLabel(Text(verbatim: [key, option, detail].compactMap { $0 }.joined(separator: ". ")))
        .accessibilityValue(isDefault ? Text("Default") : Text(verbatim: ""))
        .accessibilityHint(isDefault ? Text("Selected automatically when time runs out") : Text(verbatim: ""))
    }

    static func key(at index: Int) -> String {
        let alphabet = Array("ABCDEFGHIJKLMNOPQRSTUVWXYZ")
        let letter = String(alphabet[index % alphabet.count])
        return index < alphabet.count ? letter : key(at: index / alphabet.count - 1) + letter
    }
}

struct DecisionTicketOptionStack: Layout {
    private let spacing: CGFloat = 8

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let sizes = subviews.map { $0.sizeThatFits(ProposedViewSize(width: proposal.width, height: nil)) }
        let width = proposal.width ?? sizes.map(\.width).max() ?? 0
        let height = (sizes.map(\.height).max() ?? 0) * CGFloat(sizes.count)
            + spacing * CGFloat(max(0, sizes.count - 1))
        return CGSize(width: width, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        guard !subviews.isEmpty else { return }
        let spacingHeight = spacing * CGFloat(subviews.count - 1)
        let tileHeight = max(0, (bounds.height - spacingHeight) / CGFloat(subviews.count))
        let size = ProposedViewSize(width: bounds.width, height: tileHeight)
        for (index, tile) in subviews.enumerated() {
            let y = bounds.minY + CGFloat(index) * (tileHeight + spacing)
            tile.place(at: CGPoint(x: bounds.minX, y: y), anchor: .topLeading, proposal: size)
        }
    }
}
