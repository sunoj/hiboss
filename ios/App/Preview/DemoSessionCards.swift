// Synthetic cards for one demo session (sess-deploy, "prod-release"): three live cards (a 31-item
// checklist, a test suite asking a question, a monitor) and three earlier finished ones. Each
// card is a catalog example from panel-runtime/fixtures/examples (bundled by project.yml) with
// demo state. Every other demo session has no cards. Synthetic data only.
// Exports: DemoSessionCards. Dependencies: Foundation, HibossKit PanelDetail and PanelRelaySnapshot.

import Foundation
import HibossKit

enum DemoSessionCards {
    static let sessionID = "sess-deploy"
    static let questionID = "demo-cards-retry"

    struct Card {
        let id: String
        let example: String
        let title: String
        let state: String
        let order: Int
        /// Minutes since the card ended; nil while it runs.
        var endedMinutesAgo: Double?
        var task: [String: Any]?
    }

    static var cards: [Card] { [
        Card(id: "demo-cards-checklist", example: "todo", title: "Release checklist", state: "running", order: 0,
             task: checklistTask),
        Card(id: "demo-cards-tests", example: "e2e-test-run", title: "Checkout journey tests", state: "running",
             order: 1, task: testsTask),
        Card(id: "demo-cards-monitor", example: "service-monitor", title: "Image API monitor", state: "running",
             order: 2),
        Card(id: "demo-cards-bench", example: "benchmark-sweep", title: "Image pipeline benchmark",
             state: "completed", order: 3, endedMinutesAgo: 95),
        Card(id: "demo-cards-smoke", example: "e2e-test-run", title: "Staging smoke tests", state: "failed",
             order: 4, endedMinutesAgo: 180),
        Card(id: "demo-cards-assets", example: "download-progress", title: "Asset bundle download",
             state: "cancelled", order: 5, endedMinutesAgo: 240),
    ] }

    /// 31 items: 21 done, 2 in progress, 3 blocked (with the reason) and 5 pending.
    static var checklistTask: [String: Any] {
        let done = (1...21).map { ["title": "Release step \($0)", "status": "Done"] }
        let progress = ["Write release notes", "Run the iPad UI test pass"].map { ["title": $0, "status": "In progress"] }
        let blocked = [("Notarize the release build", "Signing certificate renewal pending"),
                       ("Upload debug symbols", "Symbol server returns 503"),
                       ("Publish the appcast", "Needs release notes first")]
            .map { ["title": $0.0, "status": "Blocked", "note": $0.1] }
        let pending = ["Tag the release", "Update the changelog", "Post the announcement", "Archive the build logs",
                       "Close the milestone"].map { ["title": $0, "status": "Pending"] }
        return ["fraction": 21.0 / 31.0, "items": done + progress + blocked + pending]
    }

    /// 28 tests: 18 passed, 1 failed, 3 running and 6 pending.
    static var testsTask: [String: Any] {
        let passed = (1...18).map { ["test": "Checkout journey \($0)", "status": "passed", "duration": "\(30 + $0)s"] }
        let failed = [["test": "Declined card recovery", "status": "failed", "duration": "19s"]]
        let running = ["Refund confirmation", "Gift card split payment", "Address autocomplete"]
            .map { ["test": $0, "status": "running", "duration": "—"] }
        let pending = (1...6).map { ["test": "Recovery journey \($0)", "status": "pending", "duration": "—"] }
        return ["stage": "Running checkout and recovery journeys", "passed": 18, "failed": 1, "running": 3,
                "total": 28, "tests": passed + failed + running + pending]
    }

    static func card(_ id: String) -> Card? { cards.first { $0.id == id } }

    /// The server-shaped panel (metadata plus definition) for one card.
    static func detail(_ card: Card, preference: PanelPreference?, now: Date = Date()) throws -> PanelDetail {
        let example = try fixture(card.example)
        let ended = card.endedMinutesAgo.map { now.addingTimeInterval(-$0 * 60).ISO8601Format() }
        var lifecycle: [String: Any] = ["taskState": card.state, "mode": "run", "expectedUpdateIntervalSeconds": 15,
                                        "lastObservedAt": now.addingTimeInterval(-12).ISO8601Format()]
        lifecycle["terminalAt"] = ended
        let created = now.addingTimeInterval(-3 * 3600).ISO8601Format()
        let initialState = card.task.map { ["task": $0] } ?? example["initialState"] ?? ["task": [:]]
        let object: [String: Any] = [
            "panelId": card.id, "agentId": "demo-agent", "agentName": "release-agent", "targetBossId": "demo-boss",
            "taskKey": card.id, "sessionId": sessionID, "sessionLabel": "prod-release", "title": card.title,
            "catalogId": "hiboss.panel", "catalogVersion": 1, "definitionRevision": 1, "metadataVersion": 1,
            "summary": [:], "createdAt": created, "serverTime": Int64(now.timeIntervalSince1970 * 1000),
            "lifecycle": lifecycle, "preference": try preference.map(preferenceObject) ?? defaultPreference(card),
            "definition": ["definitionRevision": 1, "protocolVersion": 2, "catalogId": "hiboss.panel",
                           "catalogVersion": 1, "stateSchema": example["stateSchema"] ?? [:],
                           "initialState": initialState, "createdAt": created, "spec": example["spec"] ?? [:]],
        ]
        return try JSONDecoder().decode(PanelDetail.self, from: JSONSerialization.data(withJSONObject: object))
    }

    static func snapshot(_ card: Card, now: Date = Date()) throws -> PanelRelaySnapshot {
        let initial = try fixture(card.example)["initialState"] as? [String: Any]
        let task = card.task ?? initial?["task"] as? [String: Any] ?? [:]
        let value = try JSONDecoder().decode(PanelValue.self, from: JSONSerialization.data(withJSONObject: task))
        return PanelRelaySnapshot(panelID: card.id, definitionRevision: 1, epoch: "demo", sequence: 1, task: value,
                                  lastObservedAt: now.addingTimeInterval(-12).ISO8601Format())
    }

    /// The failed card was acknowledged, so it waits under Earlier; the benchmark result is unread.
    static func defaultPreference(_ card: Card) -> [String: Any] {
        var preference: [String: Any] = ["preferenceVersion": 1, "placement": "automatic"]
        if card.state == "cancelled" { preference["seenTerminalVersion"] = 1 }
        if card.state == "failed" { preference["acknowledgedTerminalVersion"] = 1 }
        return preference
    }

    private static func preferenceObject(_ preference: PanelPreference) throws -> Any {
        try JSONSerialization.jsonObject(with: JSONEncoder().encode(preference))
    }

    private static func fixture(_ name: String) throws -> [String: Any] {
        guard let url = Bundle.main.url(forResource: name, withExtension: "json"),
              let object = try JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: Any]
        else { throw HibossAPIError.invalidResponse }
        return object
    }

    static let questionJSON = """
    {"requestId":"\(questionID)","panelId":"demo-cards-tests","requestRevision":1,
     "definitionRevision":1,"state":"open","definition":{"title":"Retry the failed test against the sandbox gateway?",
      "kind":"intake","blocking":true,"answerSchema":{},"defaults":{"policy":"Sandbox gateway"},
      "context":{},"formSpec":{"root":"form","elements":{
       "form":{"type":"Stack","props":{},"children":["policy","note","submit"]},
       "policy":{"type":"TextInput","props":{"label":"Retry policy",
        "value":{"$bindState":"/form/policy"}},"children":[]},
       "note":{"type":"TextInput","props":{"label":"Note for the agent",
        "value":{"$bindState":"/form/note"}},"children":[]},
       "submit":{"type":"Button","props":{"label":"Send answer"},
        "children":[],"on":{"press":{"action":"submitRequest"}}}}}}}
    """
}
