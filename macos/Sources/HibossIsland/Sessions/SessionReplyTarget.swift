// Which agent message the session composer replies to, pinned while a draft exists.
// Exports: SessionReplyTarget.
// Dependencies: HibossKit and SessionContext.

import HibossKit

struct SessionReplyTarget {
    private(set) var pinnedID: MessageID?

    init(pinnedID: MessageID? = nil) { self.pinnedID = pinnedID }

    func message(in context: SessionContext) -> HistoryMessage? {
        guard let pinnedID else { return context.newestAgentMessage }
        return context.replyTarget(id: pinnedID)
    }

    func newerMessage(in context: SessionContext) -> HistoryMessage? {
        guard let pinnedID, let newest = context.newestAgentMessage, newest.id != pinnedID else { return nil }
        return newest
    }

    mutating func edit(_ text: String, for message: HistoryMessage) {
        pinnedID = text.isEmpty ? nil : message.id
    }

    mutating func clearIfEmpty(drafts: [MessageID: String]) {
        if let pinnedID, drafts[pinnedID, default: ""].isEmpty { self.pinnedID = nil }
    }

    mutating func retarget(to message: HistoryMessage, drafts: inout [MessageID: String]) {
        let text = pinnedID.flatMap { drafts.removeValue(forKey: $0) } ?? ""
        drafts[message.id] = text
        edit(text, for: message)
    }

    mutating func discard(drafts: inout [MessageID: String]) {
        if let pinnedID { drafts.removeValue(forKey: pinnedID) }
        pinnedID = nil
    }
}
