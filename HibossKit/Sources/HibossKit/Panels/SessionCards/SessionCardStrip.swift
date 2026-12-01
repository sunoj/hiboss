// The card strip: a fixed-height band pinned under the title bar (Mac narrow, iPhone, iPad
// narrow). It pages horizontally; its height never depends on how many cards there are.
// A session with no cards shows nothing; with only earlier cards, the header line alone.
// Exports: SessionCardStrip (live, from SessionCardsModel) and SessionCardStripContainer (generic).
// Dependencies: SwiftUI, SessionCardsModel, SessionCardView, SessionCardsHeader, SessionCardPager.

import SwiftUI

public struct SessionCardStrip: View {
    @ObservedObject private var model: SessionCardsModel
    let palette: SessionCardPalette
    let cardsPerPage: Int?
    let compact: Bool
    let onAction: (String, SessionCardAction) -> Void
    let onEarlier: () -> Void
    let onSummary: () -> Void

    /// - Parameters:
    ///   - cardsPerPage: nil picks 2 at 560 pt and wider, else 1 with a peek of the next card.
    ///   - compact: the app's short-window signal (Mac < 520 pt tall, iPhone landscape); the strip
    ///     becomes the 44 pt summary row, as it does at accessibility text sizes.
    ///   - onSummary: opens the session's card list from the summary row.
    public init(model: SessionCardsModel, palette: SessionCardPalette, cardsPerPage: Int? = nil,
                compact: Bool = false, onAction: @escaping (String, SessionCardAction) -> Void,
                onEarlier: @escaping () -> Void, onSummary: @escaping () -> Void) {
        _model = ObservedObject(wrappedValue: model)
        self.palette = palette
        self.cardsPerPage = cardsPerPage
        self.compact = compact
        self.onAction = onAction
        self.onEarlier = onEarlier
        self.onSummary = onSummary
    }

    public var body: some View {
        SessionCardStripContainer(cards: model.cards, palette: palette, cardsPerPage: cardsPerPage,
                                  compact: compact, onEarlier: onEarlier, onSummary: onSummary) { slot in
            if let tile = model.tile(slot.id) {
                SessionCardView(tile: tile, model: model, density: .strip, palette: palette) { onAction(slot.id, $0) }
            }
        }
    }
}

public struct SessionCardStripContainer<Card: View>: View {
    let cards: SessionCardSet
    let palette: SessionCardPalette
    let cardsPerPage: Int?
    let compact: Bool
    let onEarlier: () -> Void
    let onSummary: () -> Void
    let card: (SessionCardSlot) -> Card
    @Environment(\.dynamicTypeSize) private var typeSize
    @ScaledMetric(relativeTo: .body) private var scale: CGFloat = 1
    @State private var pager = SessionCardPagerState()

    public init(cards: SessionCardSet, palette: SessionCardPalette, cardsPerPage: Int? = nil, compact: Bool = false,
                onEarlier: @escaping () -> Void, onSummary: @escaping () -> Void,
                @ViewBuilder card: @escaping (SessionCardSlot) -> Card) {
        self.cards = cards
        self.palette = palette
        self.cardsPerPage = cardsPerPage
        self.compact = compact
        self.onEarlier = onEarlier
        self.onSummary = onSummary
        self.card = card
    }

    /// The band's height for a text-size scale: header, cards and (iOS) the page indicator.
    public static func bandHeight(scale: CGFloat = 1, hasLiveCards: Bool = true) -> CGFloat {
        guard hasLiveCards else { return SessionCardMetrics.stripHeaderHeight }
        return SessionCardMetrics.stripHeaderHeight + SessionCardMetrics.stripHeight * scale + indicatorHeight
    }

    static var indicatorHeight: CGFloat {
        #if os(macOS)
        0
        #else
        SessionCardMetrics.pageIndicatorHeight
        #endif
    }

    public var body: some View {
        if cards.isEmpty {
            EmptyView()
        } else if compact || typeSize.isAccessibilitySize {
            SessionCardsSummaryRow(cards: cards, palette: palette, action: onSummary)
        } else {
            band
        }
    }

    private var band: some View {
        VStack(alignment: .leading, spacing: 0) {
            SessionCardsHeader(cards: cards, palette: palette, onNeedsYou: pageToNeeds, onEarlier: onEarlier) {
                #if os(macOS)
                SessionCardPageButtons(pager: $pager, count: cards.live.count)
                #endif
            }
            .padding(.horizontal, sessionCardStripInset)
            .frame(height: SessionCardMetrics.stripHeaderHeight)
            if !cards.live.isEmpty {
                SessionCardPagedTrack(cards: cards, pager: $pager, cardsPerPage: cardsPerPage,
                                      height: SessionCardMetrics.stripHeight * scale, card: card)
                #if !os(macOS)
                SessionCardPageDots(cards: cards, pager: pager, palette: palette)
                    .frame(height: Self.indicatorHeight)
                #endif
            }
        }
        .frame(height: Self.bandHeight(scale: scale, hasLiveCards: !cards.live.isEmpty), alignment: .top)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(Text(verbatim: accessibilityLabel))
    }

    private var pageToNeeds: (() -> Void)? {
        guard let index = cards.firstNeedingInput else { return nil }
        return { pager.show(index: index) }
    }

    private var accessibilityLabel: String {
        var parts = [kitL("Live cards"), cards.live.count.formatted()]
        if cards.needsYouCount > 0 { parts.append(kitL("\(cards.needsYouCount) needs you")) }
        return parts.joined(separator: ", ")
    }
}
