// Withdraws a decision's system notification once the decision is no longer open.
// Exports: AppDelegate.observeDecisionNotices.
// Dependencies: Combine, OverviewStore snapshots, and MessageNotificationStore.

import Combine
import HibossKit

extension AppDelegate {
    /// Only a loaded snapshot says which decisions are open; a loading one would withdraw them all.
    func observeDecisionNotices() {
        overview.$snapshot
            .filter { $0.answerability.isLoaded }
            .map { Set($0.today.decisions.map(\.id)) }
            .removeDuplicates()
            .sink { [weak self] open in self?.notifications.settle(openDecisions: open) }
            .store(in: &cancellables)
    }
}
