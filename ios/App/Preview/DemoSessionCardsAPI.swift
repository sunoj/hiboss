// Demo panel service for the session-card placement, selected by HIBOSS_DEMO_SESSION_CARDS=1:
// serves DemoSessionCards (3 live and 3 earlier cards on sess-deploy) and the test card's open
// question, accepts an answer and records acknowledge/seen preferences in memory.
// Exports: DemoSessionCardsAPI. Dependencies: HibossKit panel and questionnaire services, DemoSessionCards.

import Foundation
import HibossKit

actor DemoSessionCardsAPI: PanelsServing, QuestionnaireServing {
    nonisolated let questionnaireScope = "session-cards-demo-\(UUID().uuidString)"
    private var preferences: [String: PanelPreference] = [:]
    private var answered = false

    func fetchBossIdentity() async throws -> BossIdentity { BossIdentity(id: "demo-boss", role: "admin") }

    func fetchPanels() async throws -> [PanelMetadata] {
        try await DemoDelay.wait("PANELS")
        return try DemoSessionCards.cards.map { try DemoSessionCards.detail($0, preference: preferences[$0.id]).metadata }
    }

    func fetchPanel(_ panelID: String) async throws -> PanelDetail {
        guard let card = DemoSessionCards.card(panelID) else { throw HibossAPIError.invalidResponse }
        return try DemoSessionCards.detail(card, preference: preferences[panelID])
    }

    func fetchPanelState(_ panelID: String) async throws -> PanelRelaySnapshot {
        guard let card = DemoSessionCards.card(panelID) else { throw HibossAPIError.invalidResponse }
        return try DemoSessionCards.snapshot(card)
    }

    func updatePanelPreference(_ panelID: String, command: PanelPreferenceCommand) async throws
        -> PanelPreference
    {
        guard let card = DemoSessionCards.card(panelID) else { throw HibossAPIError.invalidResponse }
        var preference = try preferences[panelID]
            ?? DemoSessionCards.detail(card, preference: nil).metadata.preference
        preference.preferenceVersion = command.expectedPreferenceVersion + 1
        if let placement = command.placement { preference.placement = placement }
        if let seen = command.seenTerminalVersion { preference.seenTerminalVersion = seen }
        if let ack = command.acknowledgedTerminalVersion { preference.acknowledgedTerminalVersion = ack }
        preferences[panelID] = preference
        return preference
    }

    func fetchPendingQuestionnaires() async throws -> [PendingQuestionnaire] {
        try await DemoDelay.wait("QUESTIONNAIRES")
        guard !answered else { return [] }
        return [try decode("""
        {"requestId":"\(DemoSessionCards.questionID)","panelId":"demo-cards-tests","requestRevision":1,
         "title":"Retry the failed test against the sandbox gateway?","blocking":true,
         "createdAt":"\(Date().addingTimeInterval(-300).ISO8601Format())"}
        """)]
    }

    func fetchQuestionnaires(panelID: String) async throws -> [QuestionnaireRecord] {
        panelID == "demo-cards-tests" && !answered ? [try await fetchQuestionnaire(DemoSessionCards.questionID)] : []
    }

    func fetchQuestionnaire(_ id: String) async throws -> QuestionnaireRecord {
        guard id == DemoSessionCards.questionID else { throw HibossAPIError.invalidResponse }
        return try decode(DemoSessionCards.questionJSON)
    }

    func fetchQuestionnaireSubmission(requestID: String, submissionID: String) async throws
        -> QuestionnaireSubmission
    {
        throw HibossAPIError.requestFailed(status: 404, message: "Missing")
    }

    func submitQuestionnaire(_ request: QuestionnaireRecord, bossID: String,
                             submissionID: String, answers: PanelValue) async throws -> QuestionnaireReceipt {
        answered = true
        return try decode("""
        {"submissionId":"\(submissionID)","requestId":"\(DemoSessionCards.questionID)","requestRevision":1,
         "answers":{},"acceptedAt":"\(Date().ISO8601Format())","delivery":"pending"}
        """)
    }

    private func decode<T: Decodable>(_ json: String) throws -> T {
        try JSONDecoder().decode(T.self, from: Data(json.utf8))
    }
}
