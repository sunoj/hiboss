// The session's card sheets: one card's detail (the wall's DashboardPanelDetail, scrolled to the
// form for Answer), or every live card of the session at column density ("+n more", summary row).
// The selection is session-local, so nothing leaks into the Watching wall's selection.
// Exports: SessionCardSheet. Dependencies: SwiftUI, HibossKit, DashboardPanelDetail, SessionCardRoute.

import HibossKit
import SwiftUI

struct SessionCardSheet: View {
    let route: SessionCardRoute
    @ObservedObject var model: SessionCardsModel
    let onRoute: (SessionCardRoute?) -> Void

    var body: some View {
        switch route {
        case let .card(id, _):
            if let tile = model.tile(id) {
                detail(tile)
            } else {
                ContentUnavailableView(L("This card is no longer available."), systemImage: "rectangle.on.rectangle.slash")
                    .frame(minWidth: 420, minHeight: 240)
                    .overlay(alignment: .topTrailing) { done }
            }
        case .all:
            all
        }
    }

    private var done: some View {
        Button(L("Done")) { onRoute(nil) }.keyboardShortcut(.cancelAction).padding(12)
    }

    private func detail(_ tile: PanelTile) -> some View {
        ScrollViewReader { reader in
            ScrollView {
                DashboardPanelDetail(tile: tile, model: model.panels, onClose: { onRoute(nil) }).padding(20)
            }
            .task(id: tile.id) {
                await model.markSeen(tile)
                guard let anchor = route.anchor else { return }
                // Let the questionnaire and renderer lay out before scrolling to them.
                try? await Task.sleep(for: .milliseconds(150))
                reader.scrollTo(anchor, anchor: .top)
            }
        }
        .background(TodayStyle.surface)
        .frame(minWidth: 520, idealWidth: 640, minHeight: 420, idealHeight: 720)
        .onExitCommand { onRoute(nil) }
        .accessibilityIdentifier("session.cards.detail")
    }

    private var all: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text(L("Live cards")).font(.headline)
                Text(verbatim: model.cards.live.count.formatted()).foregroundStyle(TodayStyle.secondary)
                Spacer()
                done
            }
            .padding(.leading, 20)
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 10) {
                    ForEach(model.liveTiles) { tile in
                        SessionCardView(tile: tile, model: model, density: .column, palette: .mac) { action in
                            open(tile.id, action)
                        }
                    }
                }
                .padding([.horizontal, .bottom], 20)
            }
        }
        .background(TodayStyle.ground)
        .frame(minWidth: 380, idealWidth: 420, minHeight: 420, idealHeight: 640)
        .accessibilityIdentifier("session.cards.all")
    }

    private func open(_ id: String, _ action: SessionCardAction) {
        if let next = SessionCardRoute.route(for: action, card: id) {
            onRoute(next)
        } else if let tile = model.tile(id) {
            Task { await model.panels.setPreference(tile, acknowledge: true) }
        }
    }
}
