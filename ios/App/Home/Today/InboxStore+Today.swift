// Adapts InboxStore's connection evidence to the shared Today projection.
// Exports todaySnapshot and answerability; all ranking and session classification remain in HibossKit.
// Dependencies: InboxStore, TodaySnapshot, and TodayHealth.

import Foundation
import HibossKit

extension InboxStore {
    /// Called per row and per redraw, so it never builds the whole Today snapshot: only this
    /// message's entry in the server's open list goes through the shared ranking rule, which
    /// classifies each message on its own, so the answer equals membership in `decisions`.
    func answerability(for id: MessageID, now: Date = .now) -> DecisionAnswerability {
        if withdrawn.contains(id) || confirmedTimeouts.contains(id)
            || message(for: id)?.hasClosedDecisionStatus == true
            || settlement(for: id) != nil { return .closed }
        let candidate = requiredInputs.last { $0.id == id }.map { [$0] } ?? []
        let open = AttentionModel.items(from: candidate, now: now).map(\.id)
        return DecisionAnswerability(id: id, openIDs: Set(open), loaded: requiredInputLoaded)
    }

    func todaySnapshot(now: Date, coverageComplete: Bool? = nil) -> TodaySnapshot {
        let health: TodayHealth
        switch connectionState {
        case .connected: health = .live(checkedAt: historyCheckedAt ?? now)
        case .connecting: health = .connecting
        case .disconnected, .failed: health = .offline(since: now)
        }
        return TodaySnapshot(
            history: history, requiredInputs: requiredInputs,
            withdrawn: withdrawn.union(confirmedTimeouts), health: health,
            coverageComplete: coverageComplete ?? (hasCompleteRequiredInputs && didLoad
                && !isRefreshing && loadError == nil), now: now
        )
    }

    func expiredTodayTickets(now: Date) -> [AttentionItem] {
        requiredInputs.compactMap { message -> AttentionItem? in
            guard message.isDecision, let deadline = message.expirationDate, deadline <= now,
                  !withdrawn.contains(message.id), !confirmedTimeouts.contains(message.id),
                  !message.hasClosedDecisionStatus,
                  self.message(for: message.id, includingOpened: false)?.hasClosedDecisionStatus != true,
                  settlement(for: message.id) == nil else { return nil }
            return AttentionModel.items(from: [message], now: deadline.addingTimeInterval(-1)).first
        }.sorted {
            if $0.expiresAt != $1.expiresAt {
                return ($0.expiresAt ?? .distantFuture) < ($1.expiresAt ?? .distantFuture)
            }
            return $0.id.rawValue < $1.id.rawValue
        }
    }

    func missedTodayDecisions(now: Date) -> [HistoryMessage] {
        var seen: Set<MessageID> = []
        return (history + requiredInputs).filter { message in
            guard message.isDecision, MessagePriority(raw: message.priority) == .critical,
                  let deadline = message.expirationDate, deadline <= now,
                  !withdrawn.contains(message.id), message.status != "withdrawn",
                  self.message(for: message.id)?.status != "withdrawn" else { return false }
            let missed = settlement(for: message.id)?.isAutoDefault
                ?? (confirmedTimeouts.contains(message.id)
                    || message.metadata?.isExpired == true || message.status == "expired")
            return missed && seen.insert(message.id).inserted
        }
    }
}
