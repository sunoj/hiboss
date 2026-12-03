// Coverage for the boss panel list/detail endpoints and typed JSON values.
// Exports: PanelsAPITests verifying paths, authorization, and wire decoding.
// Dependencies: XCTest, Foundation URLProtocol, and HibossKit panel contracts.

import Foundation
import XCTest
@testable import HibossKit

final class PanelsAPITests: XCTestCase {
    override func tearDown() {
        PanelsURLProtocol.handler = nil
        super.tearDown()
    }

    func testFetchPanelsDecodesListShape() async throws {
        PanelsURLProtocol.handler = { request in
            XCTAssertEqual(request.url?.path, "/api/panels")
            XCTAssertEqual(request.value(forHTTPHeaderField: "Authorization"), "Bearer test-token")
            return try Self.response(for: request, json: #"{"panels":[{"panelId":"panel_1","agentId":"agent_1","agentName":"Build Agent","targetBossId":"boss_1","taskKey":"build","sessionId":"session_1","sessionLabel":"checkout/main","title":"Build","catalogId":"hiboss.panel","catalogVersion":1,"definitionRevision":1,"metadataVersion":1,"serverTime":1788828000000,"lifecycle":{"taskState":"running","mode":"run","expectedUpdateIntervalSeconds":15,"terminalAt":null,"dismissAt":null,"dismissalPolicy":null,"result":null},"preference":{"preferenceVersion":0,"placement":"automatic","seenTerminalVersion":null,"acknowledgedTerminalVersion":null},"finalSnapshot":null,"supersedesPanelId":null,"summary":{"stage":"Running"},"createdAt":"2026-09-07T10:00:00Z"}],"nextCursor":null}"#)
        }
        let panels = try await HibossAPI(config: config(),
            session: HTTPTestSupport.session(for: PanelsURLProtocol.self)).fetchPanels()

        XCTAssertEqual(panels.count, 1)
        XCTAssertEqual(panels[0].id, "panel_1")
        XCTAssertEqual(panels[0].agentName, "Build Agent")
        XCTAssertEqual(panels[0].sessionLabel, "checkout/main")
        XCTAssertEqual(panels[0].summary, .object(["stage": .string("Running")]))
    }

    func testActiveFilterSurvivesPaginationAndOlderWorkersIgnoringIt() async throws {
        PanelsURLProtocol.handler = { request in
            let url = try XCTUnwrap(request.url)
            let query = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
            XCTAssertTrue(query.contains(URLQueryItem(name: "active", value: "true")))
            let second = query.contains(URLQueryItem(name: "cursor", value: "next"))
            let panel: [String: Any] = [
                "panelId": second ? "live" : "ended", "taskKey": "task", "title": "Task", "agentId": "agent",
                "targetBossId": "boss", "sessionId": "session", "catalogId": "hiboss.panel", "catalogVersion": 1,
                "metadataVersion": 1, "definitionRevision": 1, "serverTime": 1, "createdAt": "2026-12-01",
                "summary": [:], "preference": ["preferenceVersion": 0, "placement": "automatic"],
                "lifecycle": ["taskState": second ? "running" : "completed", "mode": "run",
                              "expectedUpdateIntervalSeconds": 30]
            ]
            var page: [String: Any] = ["panels": [panel]]
            if !second { page["nextCursor"] = "next" }
            let data = try JSONSerialization.data(withJSONObject: page)
            return try Self.response(for: request, json: String(decoding: data, as: UTF8.self))
        }
        let api = try HibossAPI(config: config(), session: HTTPTestSupport.session(for: PanelsURLProtocol.self))
        let panels = try await api.fetchPanels(activeOnly: true)
        XCTAssertEqual(panels.map(\.id), ["live"])
    }

    func testFetchPanelDecodesFlattenedMetadataAndDefinition() async throws {
        PanelsURLProtocol.handler = { request in
            XCTAssertEqual(request.url?.path, "/api/panels/panel_1")
            return try Self.response(for: request, json: #"{"panelId":"panel_1","agentId":"agent_1","agentName":"Build Agent","targetBossId":"boss_1","taskKey":"build","sessionId":"session_1","sessionLabel":"checkout/main","title":"Build","catalogId":"hiboss.panel","catalogVersion":1,"definitionRevision":1,"metadataVersion":1,"serverTime":1788828000000,"lifecycle":{"taskState":"running","mode":"run","expectedUpdateIntervalSeconds":15,"terminalAt":null,"dismissAt":null,"dismissalPolicy":null,"result":null},"preference":{"preferenceVersion":0,"placement":"automatic","seenTerminalVersion":null,"acknowledgedTerminalVersion":null},"finalSnapshot":null,"supersedesPanelId":null,"summary":{"stage":"Running"},"createdAt":"2026-09-07T10:00:00Z","definition":{"definitionRevision":1,"protocolVersion":2,"catalogId":"hiboss.panel","catalogVersion":1,"spec":{"root":"main","elements":{"main":{"type":"Stack","props":{"direction":"vertical"},"children":["metric"]},"metric":{"type":"Metric","props":{"label":"Completed","value":{"$state":"/task/completed"}},"children":[]}}},"stateSchema":{"type":"object"},"initialState":{"task":{"completed":4}},"createdAt":"2026-09-07T10:00:00Z"}}"#)
        }
        let detail = try await HibossAPI(config: config(),
            session: HTTPTestSupport.session(for: PanelsURLProtocol.self)).fetchPanel("panel_1")

        XCTAssertEqual(detail.metadata.title, "Build")
        XCTAssertEqual(detail.metadata.agentName, "Build Agent")
        XCTAssertEqual(detail.metadata.sessionLabel, "checkout/main")
        XCTAssertEqual(detail.definition.spec.root, "main")
        XCTAssertEqual(detail.definition.spec.elements["metric"]?.type, "Metric")
        XCTAssertEqual(detail.definition.initialState, .object(["task": .object(["completed": .number(4)])]))
    }

    func testIssuesSingleUseSubscriberTicket() async throws {
        PanelsURLProtocol.handler = { request in
            XCTAssertEqual(request.url?.path, "/api/panel-connections")
            XCTAssertEqual(request.httpMethod, "POST")
            XCTAssertEqual(request.value(forHTTPHeaderField: "Authorization"), "Bearer test-token")
            return try Self.response(for: request, json: #"{"ticket":"ticket-1","roomId":"boss-1","panelId":"panel-1","expiresAt":1788782400000}"#)
        }

        let ticket = try await HibossAPI(config: config(),
            session: HTTPTestSupport.session(for: PanelsURLProtocol.self))
            .issuePanelConnectionTicket(panelID: "panel-1")

        XCTAssertEqual(ticket.ticket, "ticket-1")
        XCTAssertEqual(ticket.roomID, "boss-1")
        XCTAssertEqual(ticket.panelID, "panel-1")
    }

    private func config() throws -> ConnectionConfig {
        ConnectionConfig(serverURL: try XCTUnwrap(URL(string: "https://hiboss.example")), bossToken: "test-token")
    }

    private static func response(for request: URLRequest, json: String) throws -> (HTTPURLResponse, Data) {
        let response = try XCTUnwrap(HTTPURLResponse(url: try XCTUnwrap(request.url), statusCode: 200, httpVersion: nil, headerFields: nil))
        return (response, Data(json.utf8))
    }
}

private final class PanelsURLProtocol: HTTPTestProtocol, @unchecked Sendable {
    nonisolated(unsafe) static var handler: Handler?

    override func startLoading() {
        complete(using: Self.handler)
    }
}

extension PanelsAPITests {
    /// Pins the base path. Reusing the boss-scoped apiURL asked for /api/panels,
    /// which the server does not serve; it fell through to boss auth and reported the
    /// token as rejected, so the symptom pointed at credentials rather than the URL.
    func testPanelsAreRequestedUnderApiAndNotUnderApiBoss() throws {
        let api = HibossAPI(config: .init(
            serverURL: try XCTUnwrap(URL(string: "https://example.test")),
            bossToken: "hb_boss_test"
        ))
        let url = api.panelsURL.absoluteString
        XCTAssertEqual(url, "https://example.test/api/panels")
        XCTAssertFalse(url.contains("/api/boss/"), "panels must not be requested under the boss scope: \(url)")
    }
}

extension PanelsAPITests {
    /// A client must not fail a whole list because one display field is absent. The server
    /// gained agentName after the deployed worker was built; requiring it turned every
    /// panel into "Couldn't read panel list".
    func testPanelListDecodesFromAServerThatSendsNoAgentName() throws {
        let json = """
        {"panels":[{"panelId":"panel_1","agentId":"agent_1","targetBossId":"boss_1",
        "taskKey":"t","sessionId":"s","title":"Older server","catalogId":"hiboss.panel",
        "catalogVersion":1,"definitionRevision":1,"metadataVersion":1,"serverTime":1788828000000,"lifecycle":{"taskState":"running","mode":"run","expectedUpdateIntervalSeconds":15,"terminalAt":null,"dismissAt":null,"dismissalPolicy":null,"result":null},"preference":{"preferenceVersion":0,"placement":"automatic","seenTerminalVersion":null,"acknowledgedTerminalVersion":null},"finalSnapshot":null,"supersedesPanelId":null,
        "summary":{"stage":"Running"},"createdAt":"2026-09-07T12:00:00Z"}]}
        """
        let page = try JSONDecoder().decode(PanelListPage.self, from: Data(json.utf8))
        XCTAssertEqual(page.panels.count, 1)
        XCTAssertNil(page.panels[0].agentName)
        XCTAssertEqual(page.panels[0].agentId, "agent_1")
    }
}
