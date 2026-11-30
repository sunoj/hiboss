// Session cards on the Mac: the TodayStyle palette, one card visit per opened session, and where
// a card action leads (the detail sheet, the session's card list, or acknowledge in place).
// Exports: SessionCardPalette.mac, SessionCardsVisits, SessionCardRoute.
// Dependencies: SwiftUI, HibossKit SessionCardsModel and PanelsModel, TodayStyle.

import HibossKit
import SwiftUI

extension SessionCardPalette {
    /// TodayStyle tokens; failed uses the system red, as TodayWatchingTile does.
    static var mac: SessionCardPalette {
        SessionCardPalette(ink: TodayStyle.ink, secondary: TodayStyle.secondary, tertiary: TodayStyle.tertiary,
            surface: TodayStyle.surface, hairline: TodayStyle.hairline, idle: TodayStyle.tertiary.opacity(0.35),
            live: TodayStyle.live, settled: TodayStyle.settled, signal: TodayStyle.signal,
            signalSoft: TodayStyle.signalSoft, critical: .red, onSignal: .white)
    }
}

/// Keeps one SessionCardsModel per opened session. Switching to another session (or another
/// panels model after an account change) starts a new visit; finished cards a visit kept in
/// place leave with it.
@MainActor
final class SessionCardsVisits {
    private(set) var current: SessionCardsModel?

    /// - Parameter deviceNow: used only when no panel payload has carried a server time yet.
    func model(sessionID: String, panels: PanelsModel, deviceNow: () -> Date = Date.init) -> SessionCardsModel {
        if let current, current.sessionID == sessionID, current.panels === panels { return current }
        let next = SessionCardsModel(panels: panels, sessionID: sessionID,
                                     openedAt: panels.observedServerNow ?? deviceNow())
        current = next
        return next
    }
}

/// What a session card sheet shows: one card's detail (scrolled for the action), or every live card.
enum SessionCardRoute: Identifiable, Equatable {
    case card(String, SessionCardAction)
    case all

    var id: String {
        switch self {
        case let .card(id, action): "card.\(id).\(action.rawValue)"
        case .all: "all"
        }
    }

    /// The detail anchor the sheet scrolls to: the form for Answer, the content for the
    /// checklist's done and blocked rows, the top otherwise.
    var anchor: DashboardPanelDetail.Anchor? {
        guard case let .card(_, action) = self else { return nil }
        switch action {
        case .answer: return .questions
        case .openDone, .showBlocked: return .content
        case .open, .acknowledge: return nil
        }
    }

    /// Acknowledge happens in place; every other action opens a sheet.
    static func route(for action: SessionCardAction, card id: String) -> SessionCardRoute? {
        action == .acknowledge ? nil : .card(id, action)
    }
}
