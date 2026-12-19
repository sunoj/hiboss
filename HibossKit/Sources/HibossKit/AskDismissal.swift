// Closing an ask without choosing an option: the reasons, their reply bodies, and the API call.
// Exports: DismissReason, AskDismissing and HibossAPI.dismiss(_:reason:).
// Dependencies: HibossAPI request helpers and BossMessageJWS; bodies mirror server/src/ask-dismissal.ts.

import Foundation

public enum DismissReason: String, CaseIterable, Codable, Sendable {
    case skip
    case noneFit = "none_fit"
    case notApplicable = "not_applicable"

    /// The server's canonical English reply body. It is signed byte for byte, so it must stay
    /// identical to `DISMISS_BODIES` on the server.
    public var replyBody: String {
        switch self {
        case .skip:
            "Dismissed without an answer: the boss chose not to answer. No option was chosen."
        case .noneFit:
            "Dismissed without an answer: none of the options fit. No option was chosen."
        case .notApplicable:
            "Dismissed without an answer: the question no longer applies. No option was chosen."
        }
    }

    /// The menu item that dismisses with this reason.
    public var label: String {
        switch self {
        case .skip: kitL("Skip this question")
        case .noneFit: kitL("None of these fit")
        case .notApplicable: kitL("No longer applies")
        }
    }

    /// The settled ask's one-line outcome, e.g. "Dismissed · None of these fit".
    public var outcomeTitle: String { kitL("Dismissed · \(label)") }

    /// The control that offers the reasons.
    public static var menuTitle: String { kitL("Dismiss") }
}

/// Closes an ask without an answer; HibossAPI is the only live conformer.
public protocol AskDismissing: Sendable {
    func dismiss(_ messageID: MessageID, reason: DismissReason) async throws -> ReplyOutcome
}

extension HibossAPI: AskDismissing {
    /// Closes an open ask without an answer. 409 means another device already resolved it.
    public func dismiss(_ messageID: MessageID, reason: DismissReason) async throws -> ReplyOutcome {
        let endpoint = messageEndpoint(messageID).appendingPathComponent("dismiss")
        var request = authorizedRequest(url: endpoint, method: "POST")
        let signedMessage = try messageSigner.map {
            try BossMessageJWS.signedReply(
                body: reason.replyBody, parentMessageID: messageID.rawValue, provider: $0, dismiss: reason
            )
        }
        request.httpBody = try JSONEncoder().encode(DismissPayload(reason: reason, signedMessage: signedMessage))
        let (data, response) = try await session.data(for: request)
        if (response as? HTTPURLResponse)?.statusCode == 409 { return .alreadyResolved }
        try await validate(response)
        struct Receipt: Decodable { let metadata: MessageMetadata? }
        if let device = (try? decoder.decode(Receipt.self, from: data))?.metadata?.answeredBy {
            return .acceptedOn(device)
        }
        return .accepted
    }
}

private struct DismissPayload: Encodable {
    let reason: DismissReason
    let signedMessage: String?

    enum CodingKeys: String, CodingKey {
        case reason
        case signedMessage = "signed_message"
    }
}
