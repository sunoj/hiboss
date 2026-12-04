// History refresh operations retain cached rows and expose refresh progress.
// Exports InboxStore history loading helpers backed by the shared incremental sync actor.
// Dependencies: Foundation, HibossKit and required-input reconciliation.

import Foundation
import HibossKit

extension InboxStore {
    func configureHistorySync(_ api: any BossServing) {
        let version = historyVersion
        historySync = HistorySync(api: api) { [weak self] messages, error in
            guard let self, version == self.historyVersion else { return }
            if case let .authorization(rejected) = error {
                self.rejectAuthorization(rejected)
                return
            }
            if let messages {
                self.applyHistory(messages)
                await self.syncDecisionActivity()
            }
            guard version == self.historyVersion else { return }
            let description = error?.localizedDescription
            if self.loadError != description { self.loadError = description }
            if error == nil {
                if !self.didLoad { self.didLoad = true }
                self.historyCheckedAt = .now
                StartupLog.record("history loaded", count: self.history.count)
            }
        }
    }

    private func connectedHistorySync() -> HistorySync? {
        if historySync == nil, let api { configureHistorySync(api) }
        return historySync
    }

    func requestHistorySync(forceFull: Bool = false, debounced: Bool = false) {
        guard let historySync = connectedHistorySync() else { return }
        let version = historyVersion
        historyRequestsInFlight += 1
        historyTask = Task {
            defer {
                if version == historyVersion { historyRequestsInFlight -= 1 }
            }
            await historySync.synchronize(forceFull: forceFull, debounced: debounced)
        }
    }

    /// Also reloads the handled state of bot-channel alerts: the app calls this on activation.
    func refreshHistory() {
        channelAlerts.refresh()
        if historyRequestsInFlight == 0, !isRefreshing { requestHistorySync(forceFull: true) }
        if !requiredInputRefreshing { Task { await refreshRequiredInputs() } }
    }

    /// Awaitable full reconciliation for pull-to-refresh.
    func refresh() async {
        guard let historySync = connectedHistorySync() else { return }
        let version = historyVersion
        isRefreshing = true
        defer { if version == historyVersion { isRefreshing = false } }
        async let inputRefresh: Void = refreshRequiredInputs()
        await historySync.synchronize(forceFull: true)
        await inputRefresh
    }

    /// Commit a fresh history snapshot and re-arm all derived state.
    private func applyHistory(_ messages: [HistoryMessage]) {
        history = messages
        channelAlerts.noteMessages(messages)
        if loadError != nil { loadError = nil }
        if !didLoad { didLoad = true }
        historyCheckedAt = .now
        adoptHistoryReplies()
        rescheduleExpiries()
    }

}
