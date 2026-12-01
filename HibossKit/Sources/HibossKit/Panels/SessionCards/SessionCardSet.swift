// Which cards one session shows, in a stable order, for the length of one visit.
// Pure: a visit remembers the slot order and every card it showed live, so an update never
// reorders, a new card appends, and a card that finishes keeps its slot until the boss leaves.
// Exports: SessionCardInput, SessionCardVisit, SessionCardSet, SessionCardSlot, SessionEarlierCard.
// Dependencies: Foundation and PanelTaskState.

import Foundation

/// What the selector needs to know about one panel; built from a PanelTile by SessionCardsModel.
public struct SessionCardInput: Equatable, Sendable {
    public let id: String
    public let sessionID: String
    public let state: PanelTaskState
    public let isArchived: Bool
    public let needsAcknowledgement: Bool
    /// When the task ended (terminal or lost), if it has.
    public let endedAt: Date?
    /// Publish order on the wall; only used to order the cards present when a visit begins.
    public let order: Int
    public let pendingCount: Int
    public let hasUnreadResult: Bool

    public init(id: String, sessionID: String, state: PanelTaskState, isArchived: Bool = false,
                needsAcknowledgement: Bool = false, endedAt: Date? = nil, order: Int, pendingCount: Int = 0,
                hasUnreadResult: Bool = false) {
        self.id = id
        self.sessionID = sessionID
        self.state = state
        self.isArchived = isArchived
        self.needsAcknowledgement = needsAcknowledgement
        self.endedAt = endedAt
        self.order = order
        self.pendingCount = pendingCount
        self.hasUnreadResult = hasUnreadResult
    }
}

public struct SessionCardSlot: Equatable, Identifiable, Sendable {
    public let id: String
    public let state: PanelTaskState
    public let pendingCount: Int
    public var needsInput: Bool { pendingCount > 0 }
    /// Failed or lost and not yet acknowledged: the card face offers Acknowledge.
    public let needsAcknowledgement: Bool
}

public struct SessionEarlierCard: Equatable, Identifiable, Sendable {
    public let id: String
    public let state: PanelTaskState
    public let endedAt: Date?
    public let hasUnreadResult: Bool
}

public struct SessionCardSet: Equatable, Sendable {
    /// The cards on the face of the session, in slot order.
    public let live: [SessionCardSlot]
    /// This session's finished cards, newest first.
    public let earlier: [SessionEarlierCard]

    public init(live: [SessionCardSlot] = [], earlier: [SessionEarlierCard] = []) {
        self.live = live
        self.earlier = earlier
    }

    public static let empty = SessionCardSet()
    public var needsYouCount: Int { live.filter(\.needsInput).count }
    public var earlierCount: Int { earlier.count }
    /// No live and no earlier card: the session shows nothing at all.
    public var isEmpty: Bool { live.isEmpty && earlier.isEmpty }
    /// The index of the first card that needs an answer, if any.
    public var firstNeedingInput: Int? { live.firstIndex(where: \.needsInput) }
}

public struct SessionCardVisit: Sendable {
    public let sessionID: String
    public let openedAt: Date
    /// Every card this visit has shown live, in slot order. A card never leaves this list.
    public private(set) var slotOrder: [String] = []

    public init(sessionID: String, openedAt: Date) {
        self.sessionID = sessionID
        self.openedAt = openedAt
    }

    /// Folds the current panels into the visit and returns what the session shows now.
    public mutating func observe(_ inputs: [SessionCardInput]) -> SessionCardSet {
        let mine = inputs.filter { $0.sessionID == sessionID && !$0.isArchived }
        let known = Set(slotOrder)
        let arriving = mine.filter { !known.contains($0.id) && qualifiesLive($0) }
            .sorted { ($0.order, $0.id) < ($1.order, $1.id) }
        slotOrder.append(contentsOf: arriving.map(\.id))
        let byID = Dictionary(mine.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let live = slotOrder.compactMap { id in
            byID[id].map { SessionCardSlot(id: id, state: $0.state, pendingCount: $0.pendingCount,
                                           needsAcknowledgement: $0.needsAcknowledgement) }
        }
        let shown = Set(slotOrder)
        let earlier = mine.filter { !shown.contains($0.id) && $0.state.isEnded }
            .sorted { lhs, rhs in
                let left = lhs.endedAt ?? .distantPast, right = rhs.endedAt ?? .distantPast
                return left != right ? left > right : lhs.order > rhs.order
            }
            .map { SessionEarlierCard(id: $0.id, state: $0.state, endedAt: $0.endedAt,
                                      hasUnreadResult: $0.hasUnreadResult) }
        return SessionCardSet(live: live, earlier: earlier)
    }

    /// Running, paused, unacknowledged lost, asking a question, or finished since the visit began.
    private func qualifiesLive(_ input: SessionCardInput) -> Bool {
        if !input.state.isEnded || input.pendingCount > 0 { return true }
        if input.state == .lost && input.needsAcknowledgement { return true }
        guard let endedAt = input.endedAt else { return false }
        return endedAt >= openedAt
    }
}
