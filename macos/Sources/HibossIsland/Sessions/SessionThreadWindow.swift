// The part of a long session conversation the thread draws: its newest messages, and earlier ones
// a page at a time on request. Drawing every row it shows keeps the scroll offsets exact.
// Exports: SessionThreadWindow and SessionConversationCard.members.
// Dependencies: HibossKit message models and SessionConversationCard.

import HibossKit

extension SessionConversationCard {
    /// The messages the card shows, oldest first.
    var members: [HistoryMessage] { isContinuation ? entries : threads.map(\.message) + entries }
}

/// Where a session's drawn conversation starts. A thread fixes it when it opens, so messages that
/// arrive later join the end without pushing older ones out above the reader.
struct SessionThreadWindow: Equatable {
    /// Messages drawn when a thread opens, and added by each request for earlier ones.
    static let page = 30

    let session: String
    /// The oldest message drawn; nil draws the whole conversation.
    var first: MessageID?

    /// The window a thread opens on: its newest `page` messages.
    static func opening(_ session: String, cards: [SessionConversationCard]) -> SessionThreadWindow {
        SessionThreadWindow(session: session, first: start(of: cards, newest: page))
    }

    /// The same window with one more page of earlier messages.
    func earlier(in cards: [SessionConversationCard]) -> SessionThreadWindow {
        let all = cards.flatMap(\.members)
        guard let first, let index = all.firstIndex(where: { $0.id == first }) else { return self }
        return SessionThreadWindow(session: session, first: all[max(0, index - Self.page)].id)
    }

    /// The message where the newest `count` begin; nil when the conversation has no more.
    static func start(of cards: [SessionConversationCard], newest count: Int) -> MessageID? {
        let all = cards.flatMap(\.members)
        return all.count > count ? all[all.count - count].id : nil
    }

    /// The cards from `first` on, and how many earlier messages are left out. A card that starts
    /// before `first` keeps its later messages; one cut inside its replies becomes a continuation.
    func cards(_ cards: [SessionConversationCard]) -> (shown: [SessionConversationCard], hidden: Int) {
        guard let first else { return (cards, 0) }
        var hidden = 0
        for (index, card) in cards.enumerated() {
            let members = card.members
            guard let cut = members.firstIndex(where: { $0.id == first }) else {
                hidden += members.count
                continue
            }
            return ([Self.trim(card, at: cut)] + cards[(index + 1)...], hidden + cut)
        }
        // The first message left the conversation (it is pinned now): draw the newest page.
        guard let newest = Self.start(of: cards, newest: Self.page) else { return (cards, 0) }
        return SessionThreadWindow(session: session, first: newest).cards(cards)
    }

    private static func trim(_ card: SessionConversationCard, at cut: Int) -> SessionConversationCard {
        guard cut > 0 else { return card }
        if card.isContinuation {
            return SessionConversationCard(threads: card.threads, entries: Array(card.entries[cut...]),
                                           isContinuation: true)
        }
        if cut < card.threads.count {
            return SessionConversationCard(threads: Array(card.threads[cut...]), entries: card.entries)
        }
        return SessionConversationCard(threads: [card.threads[0]],
            entries: Array(card.entries[(cut - card.threads.count)...]), isContinuation: true)
    }
}
