// Session cards on iOS: the Theme palette, where a card action leads (the panel detail, pushed
// on iPhone or in a sheet on iPad, scrolled for the action), and the session's card sheets.
// The selection is session-local, so nothing leaks into the Watching wall's selection.
// Exports: SessionCardPalette.ios, SessionCardDestination, SessionCardSheetRoute, SessionCardsSizing.
// Dependencies: SwiftUI, HibossKit session cards, Theme, PanelDetailAnchor.

import HibossKit
import SwiftUI

extension SessionCardPalette {
    /// Theme tokens; the asset colours carry the light and dark variants.
    static var ios: SessionCardPalette {
        SessionCardPalette(ink: Theme.ink, secondary: Theme.ink2, tertiary: Theme.ink3, surface: Theme.surface,
            hairline: Theme.line, idle: Theme.ink3.opacity(0.35), live: Theme.live, settled: Theme.positive,
            signal: Theme.warn, signalSoft: Theme.signalSoft, critical: Theme.negative, onSignal: Theme.onAccent)
    }
}

/// One card's detail, opened for an action (Answer scrolls to the form).
struct SessionCardDestination: Hashable, Identifiable {
    let cardID: String
    let action: SessionCardAction

    var id: String { "\(cardID).\(action.rawValue)" }

    /// The form for Answer, the content for the checklist's done and blocked rows, the top otherwise.
    var anchor: PanelDetailAnchor? {
        switch action {
        case .answer: .questions
        case .openDone, .showBlocked: .content
        case .open, .acknowledge: nil
        }
    }

    /// Acknowledge happens in place; every other action opens the detail.
    static func route(for action: SessionCardAction, card id: String) -> SessionCardDestination? {
        action == .acknowledge ? nil : SessionCardDestination(cardID: id, action: action)
    }
}

/// The session's card sheets: the detail (iPad), every live card, or the earlier (finished) cards.
enum SessionCardSheetRoute: Identifiable, Equatable {
    case card(SessionCardDestination)
    case all
    case earlier

    var id: String {
        switch self {
        case let .card(destination): "card.\(destination.id)"
        case .all: "all"
        case .earlier: "earlier"
        }
    }
}

/// Which placement a session gets from its width and size classes.
enum SessionCardsSizing {
    /// The detail pane width from which cards move into a trailing column (iPad landscape).
    static let columnThreshold: CGFloat = 820
    static let columnWidth: CGFloat = 320

    static func showsColumn(width: CGFloat) -> Bool { width >= columnThreshold }

    /// iPhone: one card per page with a peek of the next; iPad narrow (regular width): two.
    static func cardsPerPage(_ sizeClass: UserInterfaceSizeClass?) -> Int { sizeClass == .regular ? 2 : 1 }

    /// iPhone pushes the detail; iPad shows it in a sheet so the conversation stays in view.
    static func pushesDetail(_ sizeClass: UserInterfaceSizeClass?) -> Bool { sizeClass != .regular }
}
