// Synchronizes option-flow history and session inventory for native clients.
// Exports OptionFlowStore history operations and typed authorization handling.
// Dependencies: HistorySync, BossServing and SessionsServing.

import Foundation

extension OptionFlowStore {
    public func refreshHistory() async {
        guard let historySync else { return }
        let version = historyVersion
        isRefreshingHistory = true
        defer { if version == historyVersion { isRefreshingHistory = false } }
        if case .failed = historyState {} else { historyState = .loading }
        await historySync.synchronize(forceFull: true)
    }

    /// Applies the session changes since the last read; an unchanged inventory publishes nothing.
    private func refreshProjectSessions() async {
        guard let sessionsAPI = api as? any SessionsServing else { return }
        _ = try? await sessionsAPI.sessionInventory()
    }

    func configureHistorySync(_ api: any BossServing) {
        let version = historyVersion
        historySync = HistorySync(api: api) { [weak self] messages, error in
            guard let self, version == self.historyVersion else { return }
            if case let .authorization(rejection) = error {
                AccountAuthorization.shared.reject(rejection)
                return
            }
            if let messages {
                self.historyMessages = messages
                self.channelAlerts.noteMessages(messages)
                self.reconcileActiveAgainstHistory()
            }
            let state: HistoryState = error.map { .failed($0.localizedDescription) } ?? .loaded
            if error == nil { self.historyLoadedAt = .now }
            if self.historyState != state { self.historyState = state }
            if error == nil { await self.refreshProjectSessions() }
        }
    }

    /// Coalesces stream invalidations into an incremental history fetch.
    public func refreshHistoryInBackground(debounced: Bool = true) {
        guard let historySync else { return }
        historyTask = Task { await historySync.synchronize(debounced: debounced) }
    }
}
