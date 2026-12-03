// Orders sidebar conversations by the most recent message across all session states.
// Depends on SessionDirectory for status and TodaySession for stable row identity.

import Foundation
import HibossKit

enum SidebarSessionList {
    static func ordered(_ directory: SessionDirectory, threads: [MessageThread]) -> [TodaySession] {
        // The transcript displays a reply in its root's conversation, including legacy unscoped replies.
        var latest: [String: Date] = [:]
        for thread in threads {
            let session = SessionGrouping.sessionKey(for: thread.message)
            let date = ([thread.message] + thread.entries).compactMap { ISODate.parse($0.createdAt) }.max()
            latest[session] = max(latest[session] ?? .distantPast, date ?? .distantPast)
        }
        let sessions = directory.needsYou + directory.working + directory.idle
        return sessions.filter { latest[$0.id] != nil }.sorted {
            let left = latest[$0.id] ?? .distantPast
            let right = latest[$1.id] ?? .distantPast
            return left == right ? $0.id < $1.id : left > right
        }
    }

    static func matching(_ sessions: [TodaySession], query: String,
                         label: (TodaySession) -> String) -> [TodaySession] {
        let query = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return sessions }
        return sessions.filter {
            label($0).localizedStandardContains(query)
                || ($0.agentName?.localizedStandardContains(query) ?? false)
                || ($0.branch?.localizedStandardContains(query) ?? false)
        }
    }
}
