// Where a session's own cards sit: the first section of the inspector (wide) or a fixed band
// pinned above the conversation (narrow). A session with no cards renders nothing at all.
// Owns the session's card sheets (detail, all cards) and the Earlier popover.
// Exports: SessionCardsPlacement. Dependencies: SwiftUI, HibossKit session cards, SessionCardRoute.

import HibossKit
import SwiftUI

struct SessionCardsPlacement: View {
    enum Place: Equatable {
        /// Inspector section at column density.
        case column
        /// Band under the title; `compact` is a window shorter than 520 pt (one summary row).
        case strip(cardsPerPage: Int, compact: Bool)
    }

    @ObservedObject var model: SessionCardsModel
    let place: Place
    @State private var route: SessionCardRoute?
    @State private var showsEarlier = false

    var body: some View {
        if !model.cards.isEmpty {
            placed
                .popover(isPresented: $showsEarlier, attachmentAnchor: .point(.topTrailing), arrowEdge: .top) {
                    SessionEarlierCardsList(model: model, palette: .mac) { id in
                        showsEarlier = false
                        route = .card(id, .open)
                    }
                    .frame(width: 340)
                }
                .sheet(item: $route) { route in
                    SessionCardSheet(route: route, model: model, onRoute: { self.route = $0 })
                }
        }
    }

    @ViewBuilder private var placed: some View {
        switch place {
        case .column:
            SessionCardsColumnSection(model: model, palette: .mac, onAction: perform,
                onEarlier: { showsEarlier = true }, onMore: { route = .all })
                .layoutProbe("session.cards.column")
                .accessibilityIdentifier("session.cards.column")
        case let .strip(cardsPerPage, compact):
            VStack(spacing: 0) {
                SessionCardStrip(model: model, palette: .mac, cardsPerPage: cardsPerPage, compact: compact,
                    onAction: perform, onEarlier: { showsEarlier = true }, onSummary: { route = .all })
                    .padding(.horizontal, compact ? 20 : 0)
                    .padding(.vertical, 10)
                Divider()
            }
            .background(TodayStyle.ground)
            .layoutProbe("session.cards.strip")
            .accessibilityIdentifier("session.cards.strip")
        }
    }

    private func perform(_ id: String, _ action: SessionCardAction) {
        if let next = SessionCardRoute.route(for: action, card: id) {
            route = next
        } else if let tile = model.tile(id) {
            Task { await model.panels.setPreference(tile, acknowledge: true) }
        }
    }
}
