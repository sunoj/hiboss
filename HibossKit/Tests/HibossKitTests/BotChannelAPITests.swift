// Bot-channel API contract: per-channel notify level GET/PUT, the agent `kind`, and the fill
// chart's `last_fill_at` with the "never filled" rule. No live server; URLProtocol answers.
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
        let bot = try JSONDecoder().decode(BossAgent.self, from: Data(#"{"id":"b","name":"px-filler","kind":"integration"}"#.utf8))
        XCTAssertTrue(bot.isIntegration)
        let agent = try JSONDecoder().decode(BossAgent.self, from: Data(#"{"id":"a","name":"Build","kind":"agent"}"#.utf8))
        XCTAssertFalse(agent.isIntegration)
        let old = try JSONDecoder().decode(BossAgent.self, from: Data(#"{"id":"a","name":"Build"}"#.utf8))
        XCTAssertNil(old.kind)
        XCTAssertFalse(old.isIntegration)
    }

    func testFillChartLastFillAtAndTheNeverFilledRule() throws {
        func decode(_ last: String, fills: Int) throws -> FillChart {
            let text = #"{"buckets":[{"hour":"2026-11-30T13","fills":\#(fills),"priced":\#(fills),"net_units":619}],"providers":[],"last_fill_at":\#(last)}"#
            return try JSONDecoder().decode(FillChart.self, from: Data(text.utf8))
        }
        let never = try decode("null", fills: 0)
        XCTAssertNil(never.lastFillAt)
        XCTAssertFalse(never.showsCard)
        let quiet = try decode(#""2026-11-27T09:00:00Z""#, fills: 0)
        XCTAssertEqual(quiet.lastFillAt, ISO8601DateFormatter().date(from: "2026-11-27T09:00:00Z"))
        XCTAssertTrue(quiet.showsCard)
        XCTAssertTrue(quiet.isQuiet)
        let busy = try decode(#""2026-11-30T13:00:00Z""#, fills: 2)
        XCTAssertTrue(busy.showsCard)
        XCTAssertFalse(busy.isQuiet)
        XCTAssertEqual(busy.netUnits, 619)
        let older = try JSONDecoder().decode(FillChart.self, from: Data(#"{"buckets":[],"providers":[]}"#.utf8))
        XCTAssertNil(older.lastFillAt, "servers before last_fill_at still decode")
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
            let level = request.httpMethod == "PUT" ? "off" : "alerts"
            return (try XCTUnwrap(HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil)),
                    Data(#"{"level":"\#(level)"}"#.utf8))
        }
    }
}
