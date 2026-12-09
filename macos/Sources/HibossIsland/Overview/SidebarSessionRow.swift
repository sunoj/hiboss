// Builds stable sidebar rows for saved pins followed by recent conversations.
// Search includes saved sessions even when their messages are outside the history window.

import Foundation
import HibossKit

struct SidebarSessionEntry: Identifiable, Equatable {
    let pin: PinnedSession
    let summary: TodaySession?
    var id: String { pin.id }

    func matches(_ query: String) -> Bool {
        [pin.label, pin.branch, summary?.agentName].compactMap { $0 }
            .contains { $0.localizedStandardContains(query) }
    }
}

enum SidebarSessionRow: Identifiable, Equatable {
    case pinnedHeader
    /// Heads the unpinned rows, so they do not read as part of the pinned group.
    case recentHeader
    case session(SidebarSessionEntry, pinned: Bool)

    var id: String {
        switch self {
        case .pinnedHeader: "header.pinned"
        case .recentHeader: "header.recent"
        case let .session(entry, _): "session.\(entry.id)"
        }
    }

    static func rows(_ recent: [TodaySession], pins: [PinnedSession], query: String,
                     label: (TodaySession) -> String) -> [Self] {
        let search = query.trimmingCharacters(in: .whitespacesAndNewlines)
        let pinnedIDs = Set(pins.map(\.id))
        var livePins: [String: SidebarSessionEntry] = [:]
        var rows: [Self] = []
        for session in recent {
            let pin = PinnedSession(id: session.id, label: label(session), branch: session.branch)
            let entry = SidebarSessionEntry(pin: pin, summary: session)
            if pinnedIDs.contains(pin.id) {
                livePins[pin.id] = entry
            } else if search.isEmpty || entry.matches(search) {
                rows.append(.session(entry, pinned: false))
            }
        }
        let pinned: [Self] = pins.compactMap { pin in
            let entry = livePins[pin.id] ?? SidebarSessionEntry(pin: pin, summary: nil)
            return search.isEmpty || entry.matches(search) ? .session(entry, pinned: true) : nil
        }
        guard !pinned.isEmpty else { return rows }
        return [.pinnedHeader] + pinned + (rows.isEmpty ? [] : [.recentHeader] + rows)
    }
}
