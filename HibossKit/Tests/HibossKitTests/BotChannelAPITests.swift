// Bot-channel API contract: per-channel notify level GET/PUT, the agent `kind`, and GET /records
// (one chart per active template, `last_record_at` and the "never recorded" rule). No live
// server; URLProtocol answers.
// Dependencies: XCTest, URLProtocol test support, HibossKit.

import XCTest
@testable import HibossKit

final class BotChannelAPITests: XCTestCase {
    private func api() throws -> (HibossAPI, URLSession) {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [NotifyURLProtocol.self]
        let session = URLSession(configuration: configuration)
        let api = HibossAPI(config: ConnectionConfig(serverURL: try XCTUnwrap(URL(string: "https://hiboss.example")),
                                                     bossToken: "test-token"), session: session)
        return (api, session)
    }

    func testNotifyLevelReadsAndWritesTheSessionEndpoint() async throws {
        let (api, session) = try api()
        defer { session.invalidateAndCancel() }
        NotifyURLProtocol.requests = []
        let level = try await api.channelNotifyLevel(sessionID: "bot session")
        XCTAssertEqual(level, .alerts)
        let stored = try await api.setChannelNotifyLevel(.off, sessionID: "bot session")
        XCTAssertEqual(stored, .off)
        let requests = NotifyURLProtocol.requests
        XCTAssertEqual(requests.map(\.method), ["GET", "PUT"])
        XCTAssertEqual(requests.map(\.path), ["/api/sessions/bot session/notify", "/api/sessions/bot session/notify"])
        XCTAssertEqual(requests.last?.body, #"{"level":"off"}"#)
        XCTAssertEqual(requests.first?.authorization, "Bearer test-token")
        XCTAssertEqual(ChannelNotifyLevel.default, .alerts)
    }

    func testNotifyLevelOnAnAgentSessionIsA404() async throws {
        let (api, session) = try api()
        defer { session.invalidateAndCancel() }
        do {
            _ = try await api.channelNotifyLevel(sessionID: "agent-session")
            XCTFail("expected a 404")
        } catch let HibossAPIError.requestFailed(status, _) {
            XCTAssertEqual(status, 404)
        }
    }

    func testAgentKindDecodesAndOlderServersHaveNone() throws {
        let bot = try JSONDecoder().decode(BossAgent.self, from: Data(#"{"id":"b","name":"billing-bot","kind":"integration"}"#.utf8))
        XCTAssertTrue(bot.isIntegration)
        let agent = try JSONDecoder().decode(BossAgent.self, from: Data(#"{"id":"a","name":"Build","kind":"agent"}"#.utf8))
        XCTAssertFalse(agent.isIntegration)
        let old = try JSONDecoder().decode(BossAgent.self, from: Data(#"{"id":"a","name":"Build"}"#.utf8))
        XCTAssertNil(old.kind)
        XCTAssertFalse(old.isIntegration)
    }

    func testRecordChartsReadTheSessionEndpointInServerOrder() async throws {
        let (api, session) = try api()
        defer { session.invalidateAndCancel() }
        NotifyURLProtocol.requests = []
        let charts = try await api.recordCharts(sessionID: "bot-session")
        XCTAssertEqual(NotifyURLProtocol.requests.last?.path, "/api/sessions/bot-session/records")
        XCTAssertEqual(NotifyURLProtocol.requests.last?.method, "GET")
        XCTAssertEqual(charts.map(\.name), ["Deploys", "Failed deploys"])
        XCTAssertEqual(charts[0].unit, "s")
        XCTAssertTrue(charts[0].hasValue)
        XCTAssertEqual(charts[0].valueUnits, 131)
        XCTAssertEqual(charts[0].series.map(\.series), ["api"])
        XCTAssertFalse(charts[1].hasValue)
    }

    func testChartLastRecordAtAndTheNeverRecordedRule() throws {
        func decode(_ last: String, events: Int) throws -> RecordChart {
            let text = #"{"template_id":"t","name":"Invoices","unit":"$","decimals":2,"has_value":true,"buckets":[{"hour":"2026-11-30T13","events":\#(events),"valued":\#(events),"value_units":4900}],"series":[],"last_record_at":\#(last)}"#
            return try JSONDecoder().decode(RecordChart.self, from: Data(text.utf8))
        }
        let never = try decode("null", events: 0)
        XCTAssertNil(never.lastRecordAt)
        XCTAssertFalse(never.showsCard)
        let quiet = try decode(#""2026-11-27T09:00:00Z""#, events: 0)
        XCTAssertEqual(quiet.lastRecordAt, ISO8601DateFormatter().date(from: "2026-11-27T09:00:00Z"))
        XCTAssertTrue(quiet.showsCard)
        XCTAssertTrue(quiet.isQuiet)
        let busy = try decode(#""2026-11-30T13:00:00Z""#, events: 2)
        XCTAssertTrue(busy.showsCard)
        XCTAssertFalse(busy.isQuiet)
        XCTAssertEqual(busy.format(units: busy.valueUnits), RecordFormat.value(units: 4_900, unit: "$", decimals: 2))
        let again = try JSONDecoder().decode(RecordChart.self, from: JSONEncoder().encode(busy))
        XCTAssertEqual(again, busy, "a cached chart reads back through the server decoder")
        XCTAssertEqual(RecordChartLoadState.loaded([never, busy]).visibleCharts, [busy])
        XCTAssertNil(RecordChartLoadState.failed.templates)
    }
}

private final class NotifyURLProtocol: HTTPTestProtocol, @unchecked Sendable {
    struct Seen: Sendable {
        let method: String
        let path: String
        let body: String?
        let authorization: String?
    }

    nonisolated(unsafe) static var requests: [Seen] = []
    static let records = #"{"charts":[{"template_id":"tpl-deploys","name":"Deploys","unit":"s","decimals":0,"has_value":true,"buckets":[{"hour":"2026-11-30T13","events":2,"valued":2,"value_units":89},{"hour":"2026-11-30T14","events":1,"valued":1,"value_units":42}],"series":[{"series":"api","events":3,"valued":3,"value_units":131}],"last_record_at":"2026-11-30T14:00:00Z"},{"template_id":"tpl-failed","name":"Failed deploys","unit":"","decimals":0,"has_value":false,"buckets":[],"series":[],"last_record_at":null}]}"#

    override func startLoading() {
        let body = request.httpBodyStream.map { stream -> String in
            stream.open()
            defer { stream.close() }
            var data = Data()
            var buffer = [UInt8](repeating: 0, count: 1024)
            while stream.hasBytesAvailable {
                let count = stream.read(&buffer, maxLength: buffer.count)
                if count <= 0 { break }
                data.append(buffer, count: count)
            }
            return String(decoding: data, as: UTF8.self)
        } ?? request.httpBody.map { String(decoding: $0, as: UTF8.self) }
        let path = request.url?.path(percentEncoded: false) ?? ""
        Self.requests.append(Seen(method: request.httpMethod ?? "", path: path, body: body,
                                  authorization: request.value(forHTTPHeaderField: "Authorization")))
        complete {
            let url = try XCTUnwrap(request.url)
            if path.contains("agent-session") {
                return (try XCTUnwrap(HTTPURLResponse(url: url, statusCode: 404, httpVersion: nil, headerFields: nil)),
                        Data("not found".utf8))
            }
            if path.hasSuffix("/records") {
                return (try XCTUnwrap(HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil)),
                        Data(Self.records.utf8))
            }
            let level = request.httpMethod == "PUT" ? "off" : "alerts"
            return (try XCTUnwrap(HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil)),
                    Data(#"{"level":"\#(level)"}"#.utf8))
        }
    }
}
