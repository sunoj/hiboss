// Server-shaped demo panel and durable questionnaire for held native loading/action states.
// Exports DemoPanelServices (which also picks the metric and session-card demos) and
// DemoNativePanelAPI, selected only by HIBOSS_DEMO_NATIVE_PANEL;
// HIBOSS_DEMO_QUESTIONNAIRE_STEPS swaps in the ten-question stepped intake.
// Dependencies: HibossKit, DemoDelay and small synthetic wire fixtures.

import Foundation
import HibossKit

enum DemoPanelServices {
    static func make() -> any PanelsServing {
        if ProcessInfo.processInfo.environment["HIBOSS_DEMO_METRIC_PANEL"] == "1" {
            return DemoMetricPanelAPI()
        }
        if ProcessInfo.processInfo.environment["HIBOSS_DEMO_SESSION_CARDS"] == "1" {
            return DemoSessionCardsAPI()
        }
        return ProcessInfo.processInfo.environment["HIBOSS_DEMO_NATIVE_PANEL"] == "1"
            ? DemoNativePanelAPI() : DemoHomePanelsAPI()
    }
}

actor DemoNativePanelAPI: PanelsServing, QuestionnaireServing {
    nonisolated let questionnaireScope = "native-demo-\(UUID().uuidString)"
    func fetchBossIdentity() async throws -> BossIdentity { BossIdentity(id: "demo-boss", role: "admin") }
    private var submission: QuestionnaireSubmission?
    private let started = Date()
    private var questionReads = 0
    private var preferences: [String: PanelPreference] = [:]

    init() {
        let delay = ProcessInfo.processInfo.environment["HIBOSS_DEMO_RECOVERY_DELAY_MS"] ?? ""
        guard (Int(delay) ?? 0) > 0 else { return }
        let key = "hiboss.questionnaire.\(questionnaireScope).demo-boss.demo-intake.1"
        let draft = Data("{\"answers\":{\"target\":\"Beta channel\"},\"submissionID\":\"demo-pending\"}".utf8)
        UserDefaults.standard.set(draft, forKey: key)
    }

    func fetchPanels() async throws -> [PanelMetadata] {
        if Date().timeIntervalSince(started) > 5 { try await DemoDelay.wait("REFRESH") }
        try await DemoDelay.wait("PANELS")
        var metadata: PanelMetadata = try decode(Self.panelJSON)
        metadata.preference = preferences[metadata.id] ?? metadata.preference
        guard ProcessInfo.processInfo.environment["HIBOSS_DEMO_PANEL_ENDINGS"] == "1" else { return [metadata] }
        return [metadata] + (try ["lost", "failed"].map { state in
            var ending: PanelMetadata = try decode(endingJSON(state))
            ending.preference = preferences[state] ?? ending.preference
            return ending
        })
    }

    func fetchPanel(_ panelID: String) async throws -> PanelDetail {
        try decode(panelID == "demo-panel" ? Self.panelJSON : endingJSON(panelID))
    }

    private func endingJSON(_ state: String) -> String {
        Self.panelJSON.replacingOccurrences(of: "demo-panel", with: state)
            .replacingOccurrences(of: "Release checklist", with: state == "lost" ? "Build monitor" : "Release tests")
            .replacingOccurrences(of: #""taskState":"running""#, with: """
                "taskState":"\(state)","terminalAt":"2026-10-07T11:58:00Z",
                "lostReason":"session_ended","lostAt":"2026-10-07T11:58:00Z"
                """)
    }

    func fetchPanelState(_ panelID: String) async throws -> PanelRelaySnapshot {
        PanelRelaySnapshot(panelID: panelID, definitionRevision: 1, epoch: "demo", sequence: 1,
                           task: .object([:]), lastObservedAt: Date().ISO8601Format())
    }

    func updatePanelPreference(_ panelID: String, command: PanelPreferenceCommand) async throws
        -> PanelPreference
    {
        try await DemoDelay.wait("PREFERENCE")
        var preference = preferences[panelID] ?? .automatic
        preference.preferenceVersion = command.expectedPreferenceVersion + 1
        if let placement = command.placement { preference.placement = placement }
        if let seen = command.seenTerminalVersion { preference.seenTerminalVersion = seen }
        if let ack = command.acknowledgedTerminalVersion { preference.acknowledgedTerminalVersion = ack }
        preferences[panelID] = preference
        return preference
    }

    func fetchPendingQuestionnaires() async throws -> [PendingQuestionnaire] {
        try await DemoDelay.wait("QUESTIONNAIRES")
        guard submission == nil,
              ProcessInfo.processInfo.environment["HIBOSS_DEMO_REQUESTS_EMPTY"] != "1" else { return [] }
        return [try decode("""
        {"requestId":"demo-intake","panelId":"demo-panel","requestRevision":1,
         "title":"\(questionnaireTitle)","blocking":true,"createdAt":"2026-10-07T00:00:00Z"}
        """)]
    }

    func fetchQuestionnaires(panelID: String) async throws -> [QuestionnaireRecord] {
        questionReads += 1
        if questionReads > 1 { try await DemoDelay.wait("REFRESH") }
        try await DemoDelay.wait("QUESTIONS")
        return [try await fetchQuestionnaire("demo-intake")]
    }

    func fetchQuestionnaire(_ id: String) async throws -> QuestionnaireRecord {
        guard
            var object = try JSONSerialization.jsonObject(with: Data(questionJSON.utf8))
                as? [String: Any]
        else { throw HibossAPIError.invalidResponse }
        if let submission {
            object["state"] = "accepted"
            object["submission"] = try JSONSerialization.jsonObject(with: JSONEncoder().encode(submission))
        }
        return try JSONDecoder().decode(
            QuestionnaireRecord.self, from: JSONSerialization.data(withJSONObject: object))
    }

    func fetchQuestionnaireSubmission(requestID: String, submissionID: String) async throws
        -> QuestionnaireSubmission
    {
        try await DemoDelay.wait("RECOVERY")
        guard let submission else { throw HibossAPIError.requestFailed(status: 404, message: "Missing") }
        return submission
    }

    func submitQuestionnaire(_ request: QuestionnaireRecord, bossID: String,
                             submissionID: String, answers: PanelValue) async throws -> QuestionnaireReceipt {
        try await DemoDelay.wait("SUBMISSION")
        let json = """
        {"submissionId":"\(submissionID)","requestId":"demo-intake","requestRevision":1,
         "answers":{},"acceptedAt":"2026-10-07T00:00:00Z","delivery":"pending"}
        """
        guard var object = try JSONSerialization.jsonObject(with: Data(json.utf8)) as? [String: Any]
        else { throw HibossAPIError.invalidResponse }
        object["answers"] = try JSONSerialization.jsonObject(with: JSONEncoder().encode(answers))
        submission = try JSONDecoder().decode(QuestionnaireSubmission.self,
                                               from: JSONSerialization.data(withJSONObject: object))
        return try decode(json)
    }

    private var questionnaireTitle: String {
        DemoStepQuestionnaire.isEnabled ? DemoStepQuestionnaire.title : "Release checklist"
    }

    private var questionJSON: String { DemoStepQuestionnaire.isEnabled ? DemoStepQuestionnaire.json : Self.questionJSON }

    private func decode<T: Decodable>(_ json: String) throws -> T {
        try JSONDecoder().decode(T.self, from: Data(json.utf8))
    }

    private static var panelJSON: String {
        """
        {"panelId":"demo-panel","agentId":"demo-agent","agentName":"release-agent",
         "targetBossId":"demo-boss","taskKey":"release","sessionId":"sess-deploy",
         "sessionLabel":"Release","title":"Release checklist","catalogId":"native-demo",
         "catalogVersion":1,"definitionRevision":1,"metadataVersion":1,"summary":{},
         "createdAt":"2026-10-07T00:00:00Z","serverTime":\(Int64(Date().timeIntervalSince1970 * 1000)),
         "lifecycle":{"taskState":"running","mode":"run","expectedUpdateIntervalSeconds":15},
         "preference":{"preferenceVersion":1,"placement":"automatic"},
         "definition":{"definitionRevision":1,"protocolVersion":2,"catalogId":"native-demo",
          "catalogVersion":1,"stateSchema":{},"initialState":{"task":{},"form":{}},
          "createdAt":"2026-10-07T00:00:00Z","spec":{"root":"summary","elements":{
           "summary":{"type":"Text","props":{"text":"Preparing the release"},"children":[]}}}}}
        """
    }

    private static let questionJSON = """
    {"requestId":"demo-intake","panelId":"demo-panel","requestRevision":1,
     "definitionRevision":1,"state":"open","definition":{"title":"Release checklist",
      "kind":"intake","blocking":true,"answerSchema":{},"defaults":{"target":"Beta channel"},
      "context":{},"formSpec":{"root":"form","elements":{
       "form":{"type":"Stack","props":{},"children":["target","notes","submit"]},
       "target":{"type":"TextInput","props":{"label":"Release target",
        "value":{"$bindState":"/form/target"}},"children":[]},
       "notes":{"type":"TextInput","props":{"label":"Release note",
        "value":{"$bindState":"/form/note"}},"children":[]},
       "submit":{"type":"Button","props":{"label":"Submit checklist"},
        "children":[],"on":{"press":{"action":"submitRequest"}}}}}}}
    """
}
