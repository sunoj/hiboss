// A send that failed after it may have reached the server is unconfirmed, never "not sent".
// Exports ReplyFateTests. Dependencies: DecisionReplyGate, WatchBridgeCore, WatchAnswer and the
// HeldReplyAPI fake.

import HibossKit
import XCTest
@testable import HiBoss

@MainActor
final class ReplyFateTests: XCTestCase {
    func testGateTellsAFailedSendFromOneThatMayHaveArrived() async throws {
        let cases: [(Error, Bool)] = [
            (URLError(.timedOut), true),
            (URLError(.networkConnectionLost), true),
            (HibossAPIError.requestFailed(status: 502, message: "Bad gateway"), true),
            (HibossAPIError.decodingFailed(context: "reply", body: "{}"), true),
            (URLError(.cannotConnectToHost), false),
            (URLError(.notConnectedToInternet), false),
            (HibossAPIError.requestFailed(status: 400, message: "Rejected"), false),
        ]
        for (error, mayHaveArrived) in cases {
            let api = HeldReplyAPI()
            let gate = DecisionReplyGate()
            let pending = Pending { await gate.submit("Approve", to: "q1", via: api, answerability: .open,
                                                      onAuthorizationFailure: { _ in }) }
            await waitUntil { api.replies.count == 1 }
            api.release(.failure(error))
            let submission = try await pending.settled()
            let expected: DecisionSubmission = mayHaveArrived
                ? .unconfirmed(error.localizedDescription) : .failed(error.localizedDescription)
            XCTAssertEqual(submission, expected, "\(error)")
        }
    }

    func testWatchShowsAnUnconfirmedSendAsNotConfirmedAndRetriesIt() async {
        XCTAssertEqual(WatchBridgeCore.outcome(.unconfirmed("The request timed out.")), .unconfirmed)
        XCTAssertEqual(WatchAnswer.settled("Ship", by: .unconfirmed, at: .now), .unconfirmed("Ship"))
        var results: [DecisionSubmission] = [.unconfirmed("timed out"), .alreadyResolved]
        let core = WatchBridgeCore(submit: { _, _ in results.removeFirst() }, fetch: { [] },
                                   lookup: { _ in WatchClosure(answer: "Ship", device: "iPhone", automatic: false) })
        let request = WatchSubmit(requestID: "r1", messageID: "q1", choice: "Ship")
        let first = await core.handle(request)
        XCTAssertEqual(first, .unconfirmed)
        let again = await core.handle(request)
        XCTAssertEqual(again, .closed(WatchClosure(answer: "Ship", device: "iPhone", automatic: false)),
                       "an unconfirmed send is not remembered, so the retry checks the decision")
    }
}
