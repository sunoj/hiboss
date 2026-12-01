// Where a session's own cards sit on iOS: a fixed-height strip pinned under the navigation bar
// above the transcript (iPhone, iPad narrow), or a 320 pt trailing column with the cards first
// (detail pane >= 820 pt) with the session facts below them. A session with no cards renders
// nothing at all: no header, no band, no column.
// The thread keeps one structural identity across both placements, so drafts and scroll survive.
// Exports: SessionCardsPlacement. Dependencies: SwiftUI, HibossKit session cards, SessionCardSheets,
// SessionFactsStore and SessionCardsColumnFacts.

import HibossKit
import SwiftUI

struct SessionCardsPlacement<Thread: View>: View {
    @StateObject private var model: SessionCardsModel
    @ObservedObject private var facts: SessionFactsStore
    private let sessionID: String
    private let thread: Thread
    @State private var width: CGFloat = 0
    @State private var pushed: SessionCardDestination?
    @State private var sheet: SessionCardSheetRoute?
    /// A card opened from a sheet, shown once that sheet has gone.
    @State private var afterSheet: SessionCardDestination?
    @Environment(\.horizontalSizeClass) private var widthClass
    @Environment(\.verticalSizeClass) private var heightClass

    /// One visit per session view: finished cards keep their slot until the boss leaves.
    init(panels: PanelsModel, sessionID: String, facts: SessionFactsStore, @ViewBuilder thread: () -> Thread) {
        _model = StateObject(wrappedValue: SessionCardsModel(
            panels: panels, sessionID: sessionID, openedAt: panels.observedServerNow ?? Date()))
        self.facts = facts
        self.sessionID = sessionID
        self.thread = thread()
    }

    private var hasCards: Bool { !model.cards.isEmpty }
    private var showsColumn: Bool { hasCards && SessionCardsSizing.showsColumn(width: width) }

    var body: some View {
        HStack(spacing: 0) {
            VStack(spacing: 0) {
                if hasCards && !showsColumn { strip }
                thread
            }
            if showsColumn {
                Divider()
                column
            }
        }
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
        .task { await model.panels.loadIfNeeded() }
        .navigationDestination(item: $pushed) { destination in
            SessionCardDetail(destination: destination, model: model, inSheet: false)
        }
        .sheet(item: $sheet, onDismiss: openAfterSheet) { route in
            SessionCardSheet(route: route, model: model, onOpen: { destination in
                afterSheet = destination
                sheet = nil
            })
        }
        .closesOnRouteTakeover {
            pushed = nil
            sheet = nil
            afterSheet = nil
        }
    }

    private var strip: some View {
        VStack(spacing: 0) {
            SessionCardStripContainer(cards: model.cards, palette: .ios,
                cardsPerPage: SessionCardsSizing.cardsPerPage(widthClass), compact: heightClass == .compact,
                onEarlier: { sheet = .earlier }, onSummary: { sheet = .all }) { slot in
                card(slot, density: .strip)
            }
            .padding(.horizontal, heightClass == .compact ? Space.m : 0)
            .padding(.vertical, Space.xs)
            Divider()
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("session-cards-strip")
    }

    private var column: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Space.xl) {
                SessionCardsColumnContainer(cards: model.cards, palette: .ios, onEarlier: { sheet = .earlier },
                    onMore: { sheet = .all }) { slot in
                    card(slot, density: .column)
                }
                SessionCardsColumnFacts(session: facts.session(for: sessionID))
            }
            .padding(Space.m)
        }
        .frame(width: SessionCardsSizing.columnWidth)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("session-cards-column")
    }

    @ViewBuilder private func card(_ slot: SessionCardSlot, density: SessionCardDensity) -> some View {
        if let tile = model.tile(slot.id) {
            SessionCardView(tile: tile, model: model, density: density, palette: .ios) { perform(slot.id, $0) }
                .accessibilityIdentifier("session-card-\(slot.id)")
                .contextMenu { PanelLifecycleMenu(tile: tile, model: model.panels) }
        }
    }

    private func perform(_ id: String, _ action: SessionCardAction) {
        if let destination = SessionCardDestination.route(for: action, card: id) {
            open(destination)
        } else if let tile = model.tile(id) {
            Task { await model.panels.setPreference(tile, acknowledge: true) }
        }
    }

    private func open(_ destination: SessionCardDestination) {
        if SessionCardsSizing.pushesDetail(widthClass) {
            pushed = destination
        } else {
            sheet = .card(destination)
        }
    }

    private func openAfterSheet() {
        guard let destination = afterSheet else { return }
        afterSheet = nil
        open(destination)
    }
}
