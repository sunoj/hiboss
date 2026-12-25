// Verifies command parsing, the signed payload shared with the server, and the request contract.
// Uses docs/fixtures/signed-session-command.json, a software signing key and an isolated URLProtocol.
// Dependencies: XCTest, CryptoKit, HTTPTestSupport and HibossKit.

import CryptoKit
import Foundation
import XCTest
@testable import HibossKit

final class SessionCommandTests: XCTestCase {
    private let result = SessionCommand(name: "return", description: "Return the result")
    private let translate = SessionCommand(name: "ai", description: "Ask",
                                           input: .init(hint: "text", isRequired: true))

    override func tearDown() {
        CommandURLProtocol.handler = nil
        super.tearDown()
    }

    func testReadsTheNameAndArguments() throws {
        let commands = [result, translate]
        let invocation = try XCTUnwrap(SessionCommandInvocation(text: " /AI  翻译 hello\nworld ", commands: commands))
        XCTAssertEqual(invocation, .init(command: translate, args: "翻译 hello\nworld"))
        XCTAssertEqual(SessionCommandInvocation(text: "/return", commands: commands)?.args, "")
        XCTAssertEqual(SessionCommandInvocation(text: "/ai ", commands: commands)?.lacksRequiredInput, true)
        XCTAssertEqual(SessionCommandInvocation(text: "/return", commands: commands)?.lacksRequiredInput, false)
        for text in ["/unknown", "/returned", "return", "please /return", "/", ""] {
            XCTAssertNil(SessionCommandInvocation(text: text, commands: commands), text)
        }
    }

    func testSuggestsOnlyWhileTheNameIsTyped() {
        let commands = [result, translate]
        XCTAssertEqual(SessionCommand.suggestions(for: "/", in: commands), commands)
        XCTAssertEqual(SessionCommand.suggestions(for: "/Re", in: commands), [result])
        for text in ["", "re", "/ai ", "/x"] {
            XCTAssertEqual(SessionCommand.suggestions(for: text, in: commands), [], text)
        }
    }

    func testSignsThePayloadTheServerReads() throws {
        let fixture = try sharedPayload()
        let action = try XCTUnwrap(fixture["action"] as? [String: Any])
        let provider = CommandTestSigner()
        let invocation = SessionCommandInvocation(command: translate, args: try XCTUnwrap(action["args"] as? String))
        let jws = try BossMessageJWS.signedCommand(
            invocation, sessionID: "session-1", provider: provider,
            issuedAt: Date(timeIntervalSince1970: try XCTUnwrap(fixture["issued_at"] as? Double)),
            messageID: try XCTUnwrap(UUID(uuidString: try XCTUnwrap(fixture["message_id"] as? String))))
        let parts = jws.split(separator: ".").map(String.init)
        XCTAssertEqual(try json(parts[1]) as NSDictionary, fixture as NSDictionary)
        let signature = try P256.Signing.ECDSASignature(rawRepresentation: XCTUnwrap(data(parts[2])))
        XCTAssertTrue(provider.key.publicKey.isValidSignature(signature, for: Data("\(parts[0]).\(parts[1])".utf8)))
    }

    func testARetryKeepsTheSignedID() async throws {
        let id = UUID()
        var signedIDs: [String] = []
        CommandURLProtocol.handler = { request in
            XCTAssertEqual(request.httpMethod, "POST")
            XCTAssertEqual(request.url?.path, "/api/boss/sessions/sess-exact/commands")
            let body = try JSONSerialization.jsonObject(with: HTTPTestSupport.bodyData(from: request)) as? [String: Any]
            XCTAssertEqual(body?["name"] as? String, "ai")
            XCTAssertEqual(body?["args"] as? String, "hi")
            let jws = try XCTUnwrap(body?["signed_message"] as? String)
            signedIDs.append(try XCTUnwrap(self.json(String(jws.split(separator: ".")[1]))["message_id"] as? String))
            return try Self.response(request, "{}", status: 201)
        }
        let client = try api(signer: CommandTestSigner())
        for _ in 0..<2 {
            try await client.sendSessionCommand(.init(command: translate, args: "hi"), sessionID: "sess-exact", messageID: id)
        }
        XCTAssertEqual(signedIDs, Array(repeating: id.uuidString.lowercased(), count: 2))
    }

    func testNamesARefusalTheBossCanActOn() async throws {
        for (reason, expected) in [("unknown_command", SessionCommandError.notOffered), ("session_ended", .sessionEnded)] {
            CommandURLProtocol.handler = { try Self.response($0, reason, status: 409) }
            do {
                try await api(signer: CommandTestSigner())
                    .sendSessionCommand(.init(command: result, args: ""), sessionID: "s", messageID: UUID())
                XCTFail("\(reason) must throw")
            } catch let error as SessionCommandError { XCTAssertEqual(error, expected) }
        }
    }

    func testAClientWithoutAKeyIsOfferedNothingAndSendsNothing() async throws {
        CommandURLProtocol.handler = { request in
            XCTFail("no request without a key")
            return try Self.response(request, "{}")
        }
        let offered = try await api(signer: nil).listSessionCommands(sessionID: "s")
        XCTAssertEqual(offered, [])
        do {
            try await api(signer: nil).sendSessionCommand(.init(command: result, args: ""), sessionID: "s", messageID: UUID())
            XCTFail("an unsigned command must throw")
        } catch let error as SessionCommandError { XCTAssertEqual(error, .unsigned) }
    }

    func testDecodesTheList() async throws {
        CommandURLProtocol.handler = { request in
            XCTAssertEqual(request.url?.path, "/api/boss/sessions/sess-exact/commands")
            return try Self.response(request, """
            {"commands":[{"name":"return","description":"Return the result"},
             {"name":"ai","description":"Ask","input":{"hint":"text","required":true}}]}
            """)
        }
        let offered = try await api(signer: CommandTestSigner()).listSessionCommands(sessionID: "sess-exact")
        XCTAssertEqual(offered, [result, translate])
        let optional = Data(#"{"name":"ai","description":"Ask","input":{"hint":"text"}}"#.utf8)
        XCTAssertEqual(try JSONDecoder().decode(SessionCommand.self, from: optional).input?.isRequired, false)
    }

    private func sharedPayload() throws -> [String: Any] {
        var root = URL(fileURLWithPath: #filePath)
        for _ in 0..<4 { root.deleteLastPathComponent() }
        let data = try Data(contentsOf: root.appendingPathComponent("docs/fixtures/signed-session-command.json"))
        let fixture = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        return try XCTUnwrap(fixture["payload"] as? [String: Any])
    }

    private func json(_ segment: String) throws -> [String: Any] {
        try XCTUnwrap(JSONSerialization.jsonObject(with: XCTUnwrap(data(segment))) as? [String: Any])
    }

    private func data(_ segment: String) -> Data? {
        let base64 = segment.replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
        return Data(base64Encoded: base64 + String(repeating: "=", count: (4 - base64.count % 4) % 4))
    }

    private func api(signer: CommandTestSigner?) throws -> HibossAPI {
        HibossAPI(config: ConnectionConfig(
            serverURL: try XCTUnwrap(URL(string: "https://hiboss.example")), bossToken: "test-token"),
            session: HTTPTestSupport.session(for: CommandURLProtocol.self), messageSigner: signer)
    }

    private static func response(
        _ request: URLRequest, _ text: String, status: Int = 200
    ) throws -> (HTTPURLResponse, Data) {
        (try XCTUnwrap(HTTPURLResponse(url: XCTUnwrap(request.url), statusCode: status, httpVersion: nil,
                                       headerFields: nil)), Data(text.utf8))
    }
}

private struct CommandTestSigner: BossMessageSignatureProvider {
    let key = P256.Signing.PrivateKey()
    let keyID = "test-key"
    let bossID = "boss-1"

    func signature(for data: Data) throws -> Data { try key.signature(for: data).rawRepresentation }
}

private final class CommandURLProtocol: HTTPTestProtocol, @unchecked Sendable {
    nonisolated(unsafe) static var handler: Handler?

    override func startLoading() { complete(using: Self.handler) }
}
