// Paging for the card strip: the horizontal track, the Mac page buttons ("1–2 of 4" ‹ ›) and
// the iOS page dots, where a page holding a card that needs input or failed shows that colour.
// Exports (internal): SessionCardPagerState, SessionCardPagedTrack, SessionCardPageButtons,
// SessionCardPageDots. Dependencies: SwiftUI, SessionCardSet, SessionCardPalette.

import SwiftUI

struct SessionCardPagerState: Equatable {
    /// Index of the first visible card.
    var first = 0
    var perPage = 1

    func pageCount(_ count: Int) -> Int { max(1, (count + perPage - 1) / max(1, perPage)) }
    var page: Int { (first + perPage - 1) / max(1, perPage) }

    mutating func show(index: Int) { first = (index / max(1, perPage)) * max(1, perPage) }
    mutating func next(_ count: Int) { show(index: min(count - 1, (page + 1) * perPage)) }
    mutating func previous() { show(index: max(0, (page - 1) * perPage)) }
}

/// Horizontal inset of the band's header and track.
var sessionCardStripInset: CGFloat {
    #if os(macOS)
    20
    #else
    16
    #endif
}

struct SessionCardPagedTrack<Card: View>: View {
    let cards: SessionCardSet
    @Binding var pager: SessionCardPagerState
    let cardsPerPage: Int?
    let height: CGFloat
    let card: (SessionCardSlot) -> Card
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        GeometryReader { proxy in
            let width = proxy.size.width - 2 * sessionCardStripInset
            let perPage = cardsPerPage ?? (width >= 560 ? 2 : 1)
            if cards.live.count <= perPage {
                // Everything fits on one page: no scrolling, no paging.
                HStack(spacing: gap) {
                    ForEach(cards.live) { slot in card(slot).frame(width: cardWidth(width, perPage: perPage), height: height) }
                }
                .padding(.horizontal, sessionCardStripInset)
                .onAppear { pager = SessionCardPagerState(first: 0, perPage: perPage) }
            } else {
                scroller(width: width, perPage: perPage)
            }
        }
        .frame(height: height)
        .accessibilityScrollAction { edge in move(edge == .leading || edge == .top ? -1 : 1) }
        .onKeyPress(.leftArrow) { move(-1); return .handled }
        .onKeyPress(.rightArrow) { move(1); return .handled }
    }

    private func scroller(width: CGFloat, perPage: Int) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            LazyHStack(spacing: gap) {
                ForEach(Array(cards.live.enumerated()), id: \.element.id) { index, slot in
                    card(slot).frame(width: cardWidth(width, perPage: perPage), height: height).id(index)
                }
            }
            .scrollTargetLayout()
        }
        .contentMargins(.horizontal, sessionCardStripInset, for: .scrollContent)
        .scrollTargetBehavior(.viewAligned)
        .scrollPosition(id: position)
        .onAppear { pager.perPage = perPage }
        .onChange(of: perPage) { _, value in pager.perPage = value }
    }

    private var gap: CGFloat {
        #if os(macOS)
        12
        #else
        8
        #endif
    }

    private var position: Binding<Int?> {
        Binding(get: { pager.first }, set: { pager.first = $0 ?? 0 })
    }

    /// One card fills the width (Mac caps it at 560 pt); several share a page, or on a one-card
    /// page leave a 16 pt peek of the next so the boss sees there is more.
    private func cardWidth(_ width: CGFloat, perPage: Int) -> CGFloat {
        if cards.live.count == 1 {
            #if os(macOS)
            return min(width, 560)
            #else
            return width
            #endif
        }
        if perPage >= 2 { return (width - gap * CGFloat(perPage - 1)) / CGFloat(perPage) }
        return width - 16 - gap
    }

    private func move(_ direction: Int) {
        var next = pager
        if direction < 0 { next.previous() } else { next.next(cards.live.count) }
        withAnimation(reduceMotion ? nil : .easeOut(duration: 0.2)) { pager = next }
    }
}

struct SessionCardPageButtons: View {
    @Binding var pager: SessionCardPagerState
    let count: Int
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        if count > pager.perPage {
            HStack(spacing: 6) {
                Text(verbatim: range).font(.system(size: 12).monospacedDigit()).foregroundStyle(.secondary)
                button("chevron.left", kitL("Previous cards"), enabled: pager.first > 0) { pager.previous() }
                button("chevron.right", kitL("Next cards"), enabled: pager.first + pager.perPage < count) {
                    pager.next(count)
                }
            }
            .padding(.leading, 6)
        }
    }

    /// "1–2 of 4".
    private var range: String {
        let last = min(count, pager.first + pager.perPage)
        let span = last > pager.first + 1 ? "\(pager.first + 1)–\(last)" : "\(pager.first + 1)"
        return kitL("\(span) of \(count)")
    }

    private func button(_ glyph: String, _ label: String, enabled: Bool, action: @escaping () -> Void) -> some View {
        Button {
            withAnimation(reduceMotion ? nil : .easeOut(duration: 0.2)) { action() }
        } label: {
            Image(systemName: glyph).font(.system(size: 10, weight: .semibold)).frame(width: 22, height: 20)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
        .accessibilityLabel(Text(verbatim: label))
    }
}

struct SessionCardPageDots: View {
    let cards: SessionCardSet
    let pager: SessionCardPagerState
    let palette: SessionCardPalette

    var body: some View {
        let pages = pager.pageCount(cards.live.count)
        HStack(spacing: 6) {
            if pages > 1 {
                ForEach(0..<pages, id: \.self) { page in
                    Circle().fill(color(page)).frame(width: page == pager.page ? 8 : 6, height: page == pager.page ? 8 : 6)
                }
            }
        }
        .frame(maxWidth: .infinity)
        .accessibilityHidden(true)
    }

    private func color(_ page: Int) -> Color {
        let slots = cards.live.dropFirst(page * pager.perPage).prefix(pager.perPage)
        if slots.contains(where: \.needsInput) { return palette.signal }
        if slots.contains(where: { $0.state == .failed }) { return palette.critical }
        return page == pager.page ? palette.ink : palette.idle
    }
}
