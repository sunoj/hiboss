// Which panels Today must hear from before it may say "Nothing needs you".
// Exports TodayPanelCoverage. Only a panel holding a pending questionnaire can change that verdict
// (its terminal state and server clock filter the questionnaire); waiting for every running panel's
// live connection made startup sit on "Checking coverage" for a long time.
// Dependencies: Foundation only.

import Foundation

enum TodayPanelCoverage {
    /// "Nothing needs you": settled now, or settled once and still empty — but never while a
    /// questionnaire check is outstanding, since a new blocking questionnaire is only seen once fetched.
    static func showsAllClear(settledNow: Bool, settledBefore: Bool, noDecisions: Bool,
                              questionnairesChecked: Bool, questionnairesPending: Bool,
                              connectionLost: Bool) -> Bool {
        (settledNow || (settledBefore && noDecisions && questionnairesChecked))
            && !questionnairesPending && !connectionLost
    }

    /// True while a panel that holds a pending questionnaire has not reported its live state yet.
    static func isPending(panelIDs: [String], questionnairePanelIDs: Set<String>,
                          covered: (String) -> Bool) -> Bool {
        panelIDs.contains { questionnairePanelIDs.contains($0) && !covered($0) }
    }
}
