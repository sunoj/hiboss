// The session's card sheets on iOS: one card's detail (iPad; iPhone pushes the same view), every
// live card at column density (the summary row and "+n more"), and the session's earlier
// (finished) cards in a .medium sheet. Opening a finished card records that it was seen.
// Exports: SessionCardDetail, SessionCardSheet.
// Dependencies: SwiftUI, HibossKit session cards, HomePanelDetail, SessionCardsRouting.

import HibossKit
import SwiftUI

/// The existing panel detail for one session card, scrolled for the action that opened it.
struct SessionCardDetail: View {
    let destination: SessionCardDestination
    @ObservedObject var model: SessionCardsModel
    let inSheet: Bool
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        Group {
            if let tile = model.tile(destination.cardID) {
                HomePanelDetail(tile: tile, model: model.panels, anchor: destination.anchor, showsOpenSession: false)
                    .task(id: tile.id) { await model.markSeen(tile) }
            } else {
                ContentUnavailableView("This card is no longer available.",
                                       systemImage: "rectangle.on.rectangle.slash")
            }
        }
        .toolbar {
            if inSheet { SheetCloseItem { dismiss() } }
        }
        .accessibilityIdentifier("session-card-detail")
    }
}

struct SessionCardSheet: View {
    let route: SessionCardSheetRoute
    @ObservedObject var model: SessionCardsModel
    /// Closes this sheet, then opens the card (pushed on iPhone, a new sheet on iPad).
    let onOpen: (SessionCardDestination) -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        switch route {
        case let .card(destination):
            NavigationStack {
                SessionCardDetail(destination: destination, model: model, inSheet: true)
            }
            .presentationDetents([.large])
        case .all:
            NavigationStack { all }
        case .earlier:
            NavigationStack { earlier }
                .presentationDetents([.medium])
        }
    }

    private var all: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: Space.s) {
                ForEach(model.liveTiles) { tile in
                    SessionCardView(tile: tile, model: model, density: .column, palette: .ios) { action in
                        perform(tile.id, action)
                    }
                }
            }
            .padding(Space.m)
        }
        .background(Theme.paper)
        .navigationTitle("Live cards")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { SheetCloseItem { dismiss() } }
        .accessibilityIdentifier("session-cards-all")
    }

    private var earlier: some View {
        ScrollView {
            SessionEarlierCardsList(model: model, palette: .ios) { id in
                onOpen(SessionCardDestination(cardID: id, action: .open))
            }
            .padding(.horizontal, Space.xxs)
        }
        .background(Theme.paper)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { SheetCloseItem { dismiss() } }
        .accessibilityIdentifier("session-cards-earlier")
    }

    private func perform(_ id: String, _ action: SessionCardAction) {
        if let destination = SessionCardDestination.route(for: action, card: id) {
            onOpen(destination)
        } else if let tile = model.tile(id) {
            Task { await model.panels.setPreference(tile, acknowledge: true) }
        }
    }
}
