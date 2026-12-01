// Navigation value for drilling from a message or list into a session's messages.
// Exports: SessionRoute.
// Dependencies: HibossKit HistoryMessage and SessionGrouping.

import Foundation
import HibossKit

/// Navigation value for drilling into a session's messages.
struct SessionRoute: Hashable {
    let id: String
    let label: String
    let focusedMessage: MessageID?

    init(id: String, label: String, focusedMessage: MessageID? = nil) {
        self.id = id
        self.label = label
        self.focusedMessage = focusedMessage
    }

    init(message: HistoryMessage, focus: Bool = false) {
        let id = SessionGrouping.sessionKey(for: message)
        let session = message.sessionLabel?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let label = session.isEmpty
            ? (id == SessionGrouping.directSessionID ? message.displayName : String(id.prefix(8)))
            : session
        self.init(id: id, label: label, focusedMessage: focus ? message.id : nil)
    }
}
