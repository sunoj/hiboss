// Targeted notification-message loading and detail cache for InboxStore.
// Exports: MessageLoadResult and InboxStore message-detail accessors.
// Dependencies: HibossKit MessageDetail, HibossAPIError, and InboxStore state.

import Foundation
import HibossKit

enum MessageLoadResult: Equatable {
    case loaded
    case ignored
    case missing
    case failed(String)
}

extension InboxStore {
    func retainOpenMessage(_ message: HistoryMessage) {
        let replies = history.filter { $0.replyTo == message.id.rawValue }
        let detail = MessageDetail(message: message, replies: replies)
        if openedMessages[message.id] != detail { openedMessages[message.id] = detail }
    }

    func message(for id: MessageID, includingOpened: Bool = true) -> HistoryMessage? {
        history.first { $0.id == id } ?? requiredInputs.first { $0.id == id }
            ?? (includingOpened ? openedMessages[id]?.message : nil)
    }

    func reply(to id: MessageID) -> HistoryMessage? {
        history.first { $0.replyTo == id.rawValue }
            ?? openedMessages[id]?.replies.first
    }

    func loadMessage(_ id: MessageID) async -> MessageLoadResult {
        guard let api else {
            return .failed(String(localized: "Connection isn't ready."))
        }
        let version = historyVersion
        do {
            let detail = try await api.fetchMessage(id)
            guard version == historyVersion, !Task.isCancelled else { return .ignored }
            guard detail.message.id == id else {
                return .failed(String(localized: "The server returned the wrong message."))
            }
            openedMessages[id] = detail
            return .loaded
        } catch let error as HibossAPIError {
            guard version == historyVersion, !Task.isCancelled else { return .ignored }
            if error.isAuthFailure { rejectAuthorization(error) }
            if case .requestFailed(status: 404, message: _) = error {
                openedMessages[id] = nil
                return .missing
            }
            return .failed(error.localizedDescription)
        } catch {
            guard version == historyVersion, !Task.isCancelled else { return .ignored }
            return .failed(error.localizedDescription)
        }
    }
}
