// Which panels Today must hear from before it may say "Nothing needs you".
// Exports TodayPanelCoverage. Only a panel holding a pending questionnaire can change that verdict
// (its terminal state and server clock filter the questionnaire); waiting for every running panel's
// live connection made startup sit on "Checking coverage" for a long time.
// Dependencies: Foundation only.

import Foundation

enum TodayPanelCoverage {
    /// True while a panel that holds a pending questionnaire has not reported its live state yet.
    static func isPending(panelIDs: [String], questionnairePanelIDs: Set<String>,
                          covered: (String) -> Bool) -> Bool {
        panelIDs.contains { questionnairePanelIDs.contains($0) && !covered($0) }
    }
}
