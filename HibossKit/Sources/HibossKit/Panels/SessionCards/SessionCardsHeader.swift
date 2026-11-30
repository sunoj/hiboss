// The one-line header shared by the card strip and the column section:
// "Live cards 3 · 1 needs you            Earlier (3)". It always exists while the session has
// cards, so a count change never moves anything. Also the 44 pt summary row for tight spaces.
// Exports: SessionCardsHeader, SessionCardsSummaryRow. Dependencies: SwiftUI, SessionCardSet.

import SwiftUI

public struct SessionCardsHeader<Trailing: View>: View {
    let cards: SessionCardSet
    let palette: SessionCardPalette
    let onNeedsYou: (() -> Void)?
    let onEarlier: () -> Void
    let trailing: Trailing

    public init(cards: SessionCardSet, palette: SessionCardPalette, onNeedsYou: (() -> Void)? = nil,
                onEarlier: @escaping () -> Void, @ViewBuilder trailing: () -> Trailing) {
        self.cards = cards
        self.palette = palette
        self.onNeedsYou = onNeedsYou
        self.onEarlier = onEarlier
        self.trailing = trailing()
    }

    public var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Text(kitL("Live cards")).font(.system(size: 14, weight: .semibold)).foregroundStyle(palette.ink)
                .accessibilityAddTraits(.isHeader)
            if cards.live.isEmpty {
                Text(kitL("No live cards")).font(.system(size: 12)).foregroundStyle(palette.tertiary)
            } else {
                Text(verbatim: cards.live.count.formatted()).font(.system(size: 13).monospacedDigit())
                    .foregroundStyle(palette.tertiary)
            }
            if cards.needsYouCount > 0 { needsYou }
            Spacer(minLength: 8)
            if cards.earlierCount > 0 {
                Button(action: onEarlier) {
                    Text(kitL("Earlier (\(cards.earlierCount))")).font(.system(size: 12.5)).foregroundStyle(palette.live)
                }
                .buttonStyle(.plain)
                .accessibilityHint(kitL("Shows this session's finished cards"))
            }
            trailing
        }
        .lineLimit(1)
    }

    @ViewBuilder private var needsYou: some View {
        let label = Text(kitL("· \(cards.needsYouCount) needs you")).font(.system(size: 12.5, weight: .semibold))
            .foregroundStyle(palette.signal)
        if let onNeedsYou {
            Button(action: onNeedsYou) { label }.buttonStyle(.plain)
        } else {
            label
        }
    }
}

extension SessionCardsHeader where Trailing == EmptyView {
    public init(cards: SessionCardSet, palette: SessionCardPalette, onNeedsYou: (() -> Void)? = nil,
                onEarlier: @escaping () -> Void) {
        self.init(cards: cards, palette: palette, onNeedsYou: onNeedsYou, onEarlier: onEarlier) { EmptyView() }
    }
}

/// "3 live cards · 1 needs you ›" in one 44 pt row: replaces the strip at accessibility text
/// sizes and in short windows, still pinned, never collapsed.
public struct SessionCardsSummaryRow: View {
    let cards: SessionCardSet
    let palette: SessionCardPalette
    let action: () -> Void

    public init(cards: SessionCardSet, palette: SessionCardPalette, action: @escaping () -> Void) {
        self.cards = cards
        self.palette = palette
        self.action = action
    }

    public var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Text(cards.live.isEmpty ? kitL("No live cards") : kitL("\(cards.live.count) live cards"))
                    .font(.body.weight(.semibold)).foregroundStyle(palette.ink)
                if cards.needsYouCount > 0 {
                    Text(kitL("· \(cards.needsYouCount) needs you")).font(.body.weight(.semibold))
                        .foregroundStyle(palette.signal)
                }
                Spacer(minLength: 4)
                Image(systemName: "chevron.right").foregroundStyle(palette.tertiary).accessibilityHidden(true)
            }
            .lineLimit(1)
            .padding(.horizontal, 12)
            .frame(minHeight: SessionCardMetrics.summaryRowHeight)
            .background(palette.surface, in: RoundedRectangle(cornerRadius: SessionCardMetrics.cornerRadius))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityHint(kitL("Opens this session's cards"))
    }
}
