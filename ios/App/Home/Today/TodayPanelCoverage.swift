// Which panels Today must hear from before it may say "Nothing needs you".
// Exports TodayPanelCoverage. Only a panel holding a pending questionnaire can change that verdict
// (its terminal state and server clock filter the questionnaire); waiting for every running panel's
// live connection made startup sit on "Checking coverage" for a long time.
// Dependencies: Foundation only.

import Foundation

enum TodayPanelCoverage {
    /// "Nothing needs you" only while both sources of questions are current and empty: the
    /// required-input stream (decisions) and the questionnaire check. No "settled once" shortcut:
    /// it hid reconnect and invalidation gaps; the checking row of the same height covers them.
    /// Panel metadata comes first: without it a questionnaire's expiry is judged by the device clock.
    static func showsAllClear(noDecisions: Bool, requiredInputsCurrent: Bool, questionnairesCurrent: Bool,
                              panelsLoaded: Bool, questionnairesPending: Bool, connectionLost: Bool) -> Bool {
        noDecisions && requiredInputsCurrent && questionnairesCurrent && panelsLoaded
            && !questionnairesPending && !connectionLost
    }

    /// True while a panel that holds a pending questionnaire has not reported its live state yet.
    static func isPending(panelIDs: [String], questionnairePanelIDs: Set<String>,
                          covered: (String) -> Bool) -> Bool {
        panelIDs.contains { questionnairePanelIDs.contains($0) && !covered($0) }
    }
}
