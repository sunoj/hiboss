// One session's cards over one visit, kept current from the shared PanelsModel.
// Create one per session view (keyed by the session id) and drop it when the boss leaves:
// the visit, and with it every finished card it kept in place, ends with the object.
// Exports: SessionCardsModel and SessionCardNeeds. Dependencies: PanelsModel, SessionCardVisit, Combine.

import Combine
import Foundation

/// An open request on a card: how many, the first question and whether it blocks the task.
public struct SessionCardNeeds: Equatable, Sendable {
    public let count: Int
    public let question: String?
    public let blocking: Bool

    public init(count: Int, question: String?, blocking: Bool) {
        self.count = count
        self.question = question
        self.blocking = blocking
    }
}

@MainActor
public final class SessionCardsModel: ObservableObject {
    public let panels: PanelsModel
    public let sessionID: String
    @Published public private(set) var cards: SessionCardSet = .empty
    private var visit: SessionCardVisit
    private var observation: AnyCancellable?

    public init(panels: PanelsModel, sessionID: String, openedAt: Date = Date()) {
        self.panels = panels
        self.sessionID = sessionID
        visit = SessionCardVisit(sessionID: sessionID, openedAt: openedAt)
        refresh()
        // objectWillChange fires before the change lands; reading on the next main turn sees it.
        observation = panels.objectWillChange
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.refresh() }
    }

    /// Re-reads the panels. Called automatically on every PanelsModel change.
    public func refresh() {
        let next = visit.observe(panels.tiles.compactMap(input))
        if next != cards { cards = next }
    }

    public func tile(_ id: String) -> PanelTile? { panels.tiles.first { $0.id == id } }

    public var liveTiles: [PanelTile] { cards.live.compactMap { tile($0.id) } }

    public var earlierTiles: [PanelTile] { cards.earlier.compactMap { tile($0.id) } }

    public func freshness(for tile: PanelTile) -> PanelFreshnessPhrase { panels.freshness(for: tile) }

    public func now(for tile: PanelTile) -> Date { panels.serverNow(for: tile.id) }

    /// The open request on a card, blocking questions first; nil when it asks nothing.
    public func needs(for tile: PanelTile) -> SessionCardNeeds? {
        let count = panels.pendingCount(for: tile)
        guard count > 0 else { return nil }
        let requests = panels.pendingQuestionnaires.filter { $0.panelId == tile.id }
        let first = requests.first(where: \.blocking) ?? requests.first
        return SessionCardNeeds(count: count, question: first?.title, blocking: first?.blocking ?? false)
    }

    /// Records that the boss opened a finished card, as the wall does.
    public func markSeen(_ tile: PanelTile) async { await panels.markSeen(tile) }

    private func input(_ tile: PanelTile) -> SessionCardInput? {
        guard let metadata = tile.metadata else { return nil }
        return SessionCardInput(
            id: tile.id, sessionID: metadata.sessionId, state: tile.lifecycle.taskState,
            isArchived: tile.preference.placement == .archived, needsAcknowledgement: tile.needsAcknowledgement,
            endedAt: tile.lifecycle.endingDate, order: tile.order, pendingCount: panels.pendingCount(for: tile),
            hasUnreadResult: tile.hasUnreadResult)
    }
}
