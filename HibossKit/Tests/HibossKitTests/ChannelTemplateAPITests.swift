// Tracked-event endpoints against the fixed contract: paths and methods under
// /api/sessions/:id/templates, the PUT body with `if_updated_at` echoed verbatim, and each failure
// read as a typed error by status and `reason`. No live server; URLProtocol answers.
// Dependencies: XCTest, HTTPTestProtocol, HibossKit fixtures.

import XCTest
@testable import HibossKit

final class ChannelTemplateAPITests: XCTestCase {
    private var session: URLSession?

    private func api() throws -> HibossAPI {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [TemplateURLProtocol.self]
        let session = URLSession(configuration: configuration)
        self.session = session
        TemplateURLProtocol.requests = []
        TemplateURLProtocol.answer = nil
        return HibossAPI(config: ConnectionConfig(serverURL: try XCTUnwrap(URL(string: "https://hiboss.example")),
                                                  bossToken: "test-token"), session: session)
    }

    override func tearDown() {
        session?.invalidateAndCancel()
        super.tearDown()
    }

    func testListCreateProposeShapesAndDeleteUseTheContractPaths() async throws {
        let api = try api()
        let templates = try await api.channelTemplates(sessionID: "sess-bot")
        XCTAssertEqual(templates.map(\.name), ["Deploys"])
        _ = try await api.createChannelTemplate(ChannelTemplateFixtures.deploysSpec, sessionID: "sess-bot")
        _ = try await api.proposeChannelTemplate(sessionID: "sess-bot")
        let shapes = try await api.channelTemplateShapes(sessionID: "sess-bot")
        XCTAssertEqual(shapes.first?.titlePrefix, "Invoice paid")
        try await api.deleteChannelTemplate("tpl-deploys", sessionID: "sess-bot")
        let seen = TemplateURLProtocol.requests
        XCTAssertEqual(seen.map(\.method), ["GET", "POST", "POST", "GET", "DELETE"])
        XCTAssertEqual(seen.map(\.path), ["/api/sessions/sess-bot/templates", "/api/sessions/sess-bot/templates",
                                          "/api/sessions/sess-bot/templates/propose",
                                          "/api/sessions/sess-bot/templates/shapes",
                                          "/api/sessions/sess-bot/templates/tpl-deploys"])
        let created = try XCTUnwrap(seen[1].body.flatMap { try JSONSerialization.jsonObject(with: Data($0.utf8)) as? [String: Any] })
        XCTAssertEqual((created["spec"] as? [String: Any])?["name"] as? String, "Deploys")
        XCTAssertEqual(seen.first?.authorization, "Bearer test-token")
    }

    func testActivatingEchoesUpdatedAtVerbatim() async throws {
        let api = try api()
        let template = try ChannelTemplateFixtures.deploysTemplate
        _ = try await api.updateChannelTemplate(template.id, change: .activate(template), sessionID: "sess-bot")
        _ = try await api.updateChannelTemplate(template.id, change: .disable, sessionID: "sess-bot")
        let bodies = try TemplateURLProtocol.requests.map { request -> [String: Any] in
            try XCTUnwrap(JSONSerialization.jsonObject(with: Data((request.body ?? "").utf8)) as? [String: Any])
        }
        XCTAssertEqual(TemplateURLProtocol.requests.map(\.method), ["PUT", "PUT"])
        XCTAssertEqual(TemplateURLProtocol.requests.first?.path, "/api/sessions/sess-bot/templates/tpl-deploys")
        XCTAssertEqual(bodies[0]["status"] as? String, "active")
        XCTAssertEqual(bodies[0]["if_updated_at"] as? String, "2026-12-01 10:02:07")
        XCTAssertNil(bodies[0]["spec"])
        XCTAssertEqual(bodies[1]["status"] as? String, "disabled")
        XCTAssertNil(bodies[1]["if_updated_at"])
    }

    func testFailuresBecomeTypedErrors() async throws {
        let cases: [(Int, String, ChannelTemplateError)] = [
            (404, #"{"reason":"nothing_repeats"}"#, .nothingRepeats),
            (503, #"{"reason":"unavailable"}"#, .unavailable),
            (429, #"{"reason":"daily_limit"}"#, .dailyLimit),
            (409, #"{"reason":"too_many_templates"}"#, .tooManyTemplates),
            (409, #"{"reason":"changed"}"#, .changed),
            (403, "{}", .forbidden),
            (404, "not found", .notFound),
            (400, #"{"error":"columns: at most 8"}"#, .invalid("columns: at most 8")),
            (500, "", .failed(status: 500)),
        ]
        let api = try api()
        for (status, body, expected) in cases {
            TemplateURLProtocol.answer = (status, body)
            do {
                _ = try await api.proposeChannelTemplate(sessionID: "sess-bot")
                XCTFail("expected \(expected)")
            } catch let error as ChannelTemplateError {
                XCTAssertEqual(error, expected, "HTTP \(status) \(body)")
                XCTAssertFalse(error.errorDescription?.isEmpty ?? true)
            }
        }
    }

    func testOnlyAdminsAndManagersConfirm() async throws {
        let api = try api()
        TemplateURLProtocol.role = "viewer"
        let viewer = try await api.canConfirmChannelTemplates()
        XCTAssertFalse(viewer)
        TemplateURLProtocol.role = "manager"
        let manager = try await api.canConfirmChannelTemplates()
        XCTAssertTrue(manager)
    }
}

private final class TemplateURLProtocol: HTTPTestProtocol, @unchecked Sendable {
    struct Seen: Sendable {
        let method: String
        let path: String
        let body: String?
        let authorization: String?
    }

    nonisolated(unsafe) static var requests: [Seen] = []
    nonisolated(unsafe) static var answer: (Int, String)?
    nonisolated(unsafe) static var role = "admin"

    override func startLoading() {
        let body = request.httpBodyStream.map(Self.read) ?? request.httpBody.map { String(decoding: $0, as: UTF8.self) }
        let path = request.url?.path(percentEncoded: false) ?? ""
        Self.requests.append(Seen(method: request.httpMethod ?? "", path: path, body: body,
                                  authorization: request.value(forHTTPHeaderField: "Authorization")))
        complete {
            let url = try XCTUnwrap(request.url)
            let (status, text) = Self.answer ?? (200, Self.body(path: path, method: request.httpMethod ?? ""))
            return (try XCTUnwrap(HTTPURLResponse(url: url, statusCode: status, httpVersion: nil, headerFields: nil)),
                    Data(text.utf8))
        }
    }

    private static func body(path: String, method: String) -> String {
        if path.hasSuffix("/me") { return #"{"id":"boss-1","role":"\#(role)"}"# }
        if path.hasSuffix("/shapes") {
            return #"{"shapes":[{"titlePrefix":"Invoice paid","labels":["amount","customer"],"count":27,"example":{"title":"Invoice paid","fields":[{"name":"amount","value":"$49.00"}]}}]}"#
        }
        if method == "DELETE" { return "" }
        if path.hasSuffix("/templates"), method == "GET" {
            return #"{"templates":[\#(ChannelTemplateFixtures.deploysTemplateJSON)]}"#
        }
        return ChannelTemplateFixtures.deploysTemplateJSON
    }

    private static func read(_ stream: InputStream) -> String {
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
    }
}
