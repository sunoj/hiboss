// Sends replies to history messages without applying outcomes from an old connection.
// Exports OptionFlowStore.answerHistory and dismissHistory; feedback stays owned by OptionFlowStore.
// Dependencies: BossServing, historyVersion, and the store's history synchronization helpers.

import Foundation

extension OptionFlowStore {
    /// For clients that already own their history sync and event stream.
    public convenience init(historyRepliesVia api: any BossServing) {
        self.init()
        self.api = api
    }

    /// Answers a past (history) option message by id, independent of the live `activeMessage`.
    /// `answers` is a form ask's structured answer; `choice` is then its readable summary.
    /// True only when the server accepted this reply; otherwise `replyFeedback[messageID]` says why.
    @discardableResult
    public func answerHistory(_ choice: String, answers: PanelValue? = nil, for messageID: MessageID) async -> Bool {
        await sendHistory(for: messageID) { api in
            guard let answers else { return try await api.reply(to: messageID, with: choice) }
            guard let forms = api as? any AskFormAnswering else { return nil }
            return try await forms.reply(to: messageID, with: choice, answers: answers)
        }
    }

    /// Closes an ask without choosing an option. True only when the server accepted it.
    @discardableResult
    public func dismissHistory(_ messageID: MessageID, reason: DismissReason) async -> Bool {
        await sendHistory(for: messageID) { api in
            guard let dismissing = api as? any AskDismissing else { return nil }
            return try await dismissing.dismiss(messageID, reason: reason)
        }
    }

    /// `call` returns nil when this connection cannot make the request.
    private func sendHistory(
        for messageID: MessageID,
        _ call: (any BossServing) async throws -> ReplyOutcome?
    ) async -> Bool {
        let version = historyVersion
        guard !Task.isCancelled else { return false }
        guard let api else {
            setHistoryReplyFeedback(.failed(kitL("Disconnected")), for: messageID)
            return false
        }
        setHistoryReplyFeedback(nil, for: messageID)
        do {
            guard let outcome = try await call(api) else {
                setHistoryReplyFeedback(.failed(kitL("Disconnected")), for: messageID)
                return false
            }
            guard version == historyVersion, !Task.isCancelled else { return false }
            switch outcome {
            case .accepted, .acceptedOn:
                refreshHistoryInBackground()
                return true
            case .alreadyResolved:
                await settleConflict(for: messageID)
                return false
            }
        } catch {
            guard version == historyVersion, !Task.isCancelled else { return false }
            if AccountAuthorization.shared.reject(error) { return false }
            setHistoryReplyFeedback(.failed(error.localizedDescription), for: messageID)
            return false
        }
    }
}
