// The first section of a right column (Mac wide, iPad wide): the header line, up to three
// cards at column density in slot order, then one fixed "+n more live cards" row.
// No cards and nothing earlier: no section at all. A new card appends below, opacity only.
// Exports: SessionCardsColumnSection (live) and SessionCardsColumnContainer (generic).
// Dependencies: SwiftUI, SessionCardsModel, SessionCardView, SessionCardsHeader.

import SwiftUI

public struct SessionCardsColumnSection: View {
    @ObservedObject private var model: SessionCardsModel
    let palette: SessionCardPalette
    let onAction: (String, SessionCardAction) -> Void
    let onEarlier: () -> Void
    let onMore: () -> Void

    /// - Parameter onMore: opens the list of all the session's cards (a popover on Mac).
    public init(model: SessionCardsModel, palette: SessionCardPalette,
                onAction: @escaping (String, SessionCardAction) -> Void, onEarlier: @escaping () -> Void,
                onMore: @escaping () -> Void) {
        _model = ObservedObject(wrappedValue: model)
        self.palette = palette
        self.onAction = onAction
        self.onEarlier = onEarlier
        self.onMore = onMore
    }

    public var body: some View {
        SessionCardsColumnContainer(cards: model.cards, palette: palette, onEarlier: onEarlier, onMore: onMore) { slot in
            if let tile = model.tile(slot.id) {
                SessionCardView(tile: tile, model: model, density: .column, palette: palette) { onAction(slot.id, $0) }
            }
        }
    }
}

public struct SessionCardsColumnContainer<Card: View>: View {
    let cards: SessionCardSet
    let palette: SessionCardPalette
    let onEarlier: () -> Void
    let onMore: () -> Void
    let card: (SessionCardSlot) -> Card
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    public init(cards: SessionCardSet, palette: SessionCardPalette, onEarlier: @escaping () -> Void,
                onMore: @escaping () -> Void, @ViewBuilder card: @escaping (SessionCardSlot) -> Card) {
        self.cards = cards
        self.palette = palette
        self.onEarlier = onEarlier
        self.onMore = onMore
        self.card = card
    }

    public var body: some View {
        if cards.isEmpty {
            EmptyView()
        } else if cards.live.isEmpty {
            SessionCardsHeader(cards: cards, palette: palette, onEarlier: onEarlier)
                .padding(.horizontal, 12)
                .frame(height: SessionCardMetrics.emptyHeaderHeight)
                .background(palette.surface, in: RoundedRectangle(cornerRadius: SessionCardMetrics.cornerRadius))
        } else {
            section
        }
    }

    private var shown: ArraySlice<SessionCardSlot> { cards.live.prefix(SessionCardMetrics.columnCardLimit) }
    private var hidden: ArraySlice<SessionCardSlot> { cards.live.dropFirst(SessionCardMetrics.columnCardLimit) }

    private var section: some View {
        VStack(alignment: .leading, spacing: 10) {
            SessionCardsHeader(cards: cards, palette: palette, onEarlier: onEarlier)
            ForEach(shown) { slot in
                card(slot).transition(.opacity)
            }
            if !hidden.isEmpty { moreRow }
        }
        .animation(reduceMotion ? nil : .easeOut(duration: 0.2), value: cards.live.map(\.id))
        .accessibilityElement(children: .contain)
    }

    /// "+2 more live cards · 1 needs you ›", one fixed 36 pt row however many are hidden.
    private var moreRow: some View {
        let needs = hidden.filter(\.needsInput).count
        return Button(action: onMore) {
            HStack(spacing: 6) {
                Text(kitL("+\(hidden.count) more live cards")).foregroundStyle(palette.ink)
                if needs > 0 {
                    Text(kitL("· \(needs) needs you")).fontWeight(.semibold).foregroundStyle(palette.signal)
                }
                Spacer(minLength: 4)
                Image(systemName: "chevron.right").foregroundStyle(palette.tertiary).accessibilityHidden(true)
            }
            .font(.system(size: 12.5))
            .lineLimit(1)
            .padding(.horizontal, 12)
            .frame(height: SessionCardMetrics.moreRowHeight)
            .background(palette.surface, in: RoundedRectangle(cornerRadius: SessionCardMetrics.cornerRadius))
            .overlay(RoundedRectangle(cornerRadius: SessionCardMetrics.cornerRadius).strokeBorder(palette.hairline))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
    }
}
