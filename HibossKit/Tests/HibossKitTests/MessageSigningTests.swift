// Tests deterministic JWS construction independently from Secure Enclave hardware.
// Covers payload binding and ES256 verification with a software P-256 test key.
// Depends on CryptoKit and HibossKit message-signing contracts.

import CryptoKit
import Foundation
import Testing
@testable import HibossKit

struct MessageSigningTests {
    @Test func signedReplyBindsBodyBossAndParent() throws {
        let provider = SoftwareSignatureProvider()
        let messageID = UUID(uuidString: "12345678-1234-1234-1234-123456789ABC")!
        let compact = try BossMessageJWS.signedReply(
            body: "Approve",
            parentMessageID: "parent-1",
            provider: provider,
            issuedAt: Date(timeIntervalSince1970: 1_788_454_800),
            messageID: messageID
        )
        let segments = compact.split(separator: ".").map(String.init)
        #expect(segments.count == 3)
        let payloadData = try #require(Data(base64URLEncoded: segments[1]))
        let payload = try #require(
            JSONSerialization.jsonObject(with: payloadData) as? [String: Any]
        )
        #expect(payload["body"] as? String == "Approve")
        #expect(payload["boss_id"] as? String == "boss-1")
        let action = try #require(payload["action"] as? [String: Any])
        #expect(action["message_id"] as? String == "parent-1")

        let input = Data("\(segments[0]).\(segments[1])".utf8)
        let signatureData = try #require(Data(base64URLEncoded: segments[2]))
        let signature = try P256.Signing.ECDSASignature(rawRepresentation: signatureData)
        #expect(provider.key.publicKey.isValidSignature(signature, for: input))
        #expect(payload["dismiss"] == nil)
    }

    @Test func signedDismissalCarriesTheReasonAndCanonicalBody() throws {
        let reason = DismissReason.noneFit
        let compact = try BossMessageJWS.signedReply(
            body: reason.replyBody, parentMessageID: "parent-1",
            provider: SoftwareSignatureProvider(), dismiss: reason
        )
        let segment = String(compact.split(separator: ".")[1])
        let payloadData = try #require(Data(base64URLEncoded: segment))
        let payload = try #require(JSONSerialization.jsonObject(with: payloadData) as? [String: Any])
        #expect(payload["dismiss"] as? String == "none_fit")
        #expect(payload["body"] as? String == reason.replyBody)
        #expect((payload["action"] as? [String: Any])?["kind"] as? String == "reply")
    }

    /// The server refuses a signed body that differs from its own, so the copies must match.
    @Test func dismissalBodiesMatchTheServer() throws {
        let server = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().appendingPathComponent("server/src/ask-dismissal.ts")
        let source = try String(contentsOf: server, encoding: .utf8)
        for reason in DismissReason.allCases {
            #expect(source.contains("\(reason.rawValue): '\(reason.replyBody)'"), "\(reason)")
        }
    }

    @Test func dismissedResolutionCarriesTheReasonAndNoAnswer() throws {
        let json = Data(#"{"id":"m","status":"replied","answer":null,"source":"ios","dismissed":"skip"}"#.utf8)
        let resolution = try JSONDecoder().decode(OptionResolution.self, from: json)
        #expect(resolution.dismissed == .skip)
        #expect(resolution.answer == nil)
    }

    @Test func channelRequestsAreNotDismissable() {
        let ask = HistoryMessage(id: "c", body: "Create channel?", direction: "agent_to_boss", status: "sent",
                                 priority: "normal", type: "channel_create_request",
                                 metadata: MessageMetadata(options: ["Approve", "Decline"]), createdAt: "")
        #expect(ask.isDecision)
        #expect(!ask.isDismissable)
    }

    @Test func metadataDecodesTheDismissalReason() throws {
        let json = Data(#"{"dismissed":"not_applicable","options":["A"]}"#.utf8)
        #expect(try JSONDecoder().decode(MessageMetadata.self, from: json).dismissed == .notApplicable)
        let unknown = Data(#"{"dismissed":"later"}"#.utf8)
        #expect(try JSONDecoder().decode(MessageMetadata.self, from: unknown).dismissed == nil)
    }
}

private struct SoftwareSignatureProvider: BossMessageSignatureProvider {
    let key = P256.Signing.PrivateKey()
    let keyID = "test-key"
    let bossID = "boss-1"

    func signature(for data: Data) throws -> Data {
        try key.signature(for: data).rawRepresentation
    }
}

private extension Data {
    init?(base64URLEncoded value: String) {
        var base64 = value.replacingOccurrences(of: "-", with: "+")
            .replacingOccurrences(of: "_", with: "/")
        base64 += String(repeating: "=", count: (4 - base64.count % 4) % 4)
        self.init(base64Encoded: base64)
    }
}
