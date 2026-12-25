// Verifies the composer's command state: loading, choosing, retry identity and refusals.
// Uses an in-memory command service; no signing key or network.
// Dependencies: XCTest, HibossKit and the session thread state.

import Foundation
import HibossKit
import XCTest
@testable import HiBoss

@MainActor
final class SessionCommandMenuTests: XCTestCase {
    private let result = SessionCommand(name: "return", description: "Return the result")
    private let ask = SessionCommand(name: "ai", description: "Ask", input: .init(hint: "text", isRequired: true))

    func testChoosingKeepsDraftedTextAsTheArguments() {
        let thread = SessionThreadState()
        thread.commands.offered = [result, ask]
        thread.choose(result)
        XCTAssertEqual(thread.noteText, "/return")
        thread.choose(ask)
        XCTAssertEqual(thread.noteText, "/ai ")
        thread.noteText = "translate this"
        thread.choose(ask)
        XCTAssertEqual(thread.noteText, "/ai translate this")
        XCTAssertTrue(thread.choseNote)
        thread.choose(result)
        XCTAssertEqual(thread.noteText, "/return translate this")
        thread.noteText = "/Users/me/x is broken"
        thread.choose(ask)
        XCTAssertEqual(thread.noteText, "/ai /Users/me/x is broken")
    }

    func testTheSameTextTypedAgainIsANewCommand() async {
        let api = CommandService(offered: [result, ask])
        let thread = SessionThreadState()
        thread.commands.offered = [result, ask]
        await api.fail(with: URLError(.networkConnectionLost))
        for text in ["/return", "", "/return"] {
            thread.noteText = text
            guard let invocation = thread.commands.invocation(in: text) else { continue }
            _ = await thread.send(invocation, sessionID: "s", api: api)
        }
        let ids = await api.ids
        XCTAssertEqual(Set(ids).count, 2)
    }

    func testTextThatOnlyLooksLikeACommandIsNamed() {
        let menu = SessionCommandMenu(offered: [result, ask])
        for text in ["/gone", "/gone now\nplease", " /returned"] { XCTAssertTrue(menu.isUnknown(text), text) }
        for text in ["/return", "/re", "/ai x", "/Users/me/x", "/", "either/or", ""] {
            XCTAssertFalse(menu.isUnknown(text), text)
        }
    }

    func testARetryReusesTheIDAndAChangedCommandDoesNot() async throws {
        let api = CommandService(offered: [result, ask])
        let thread = SessionThreadState()
        await api.fail(with: URLError(.networkConnectionLost))
        let first = SessionCommandInvocation(command: ask, args: "one")
        thread.commands.offered = [result, ask]
        thread.noteText = "/ai one"
        let lost = await thread.send(first, sessionID: "s", api: api)
        XCTAssertFalse(lost)
        XCTAssertEqual(thread.noteText, "/ai one", "a failed command stays in the field")
        XCTAssertNotNil(thread.sendError)
        await api.fail(with: nil)
        let sent = await thread.send(first, sessionID: "s", api: api)
        XCTAssertTrue(sent)
        XCTAssertEqual(thread.noteText, "")
        XCTAssertNil(thread.sendError)
        _ = await thread.send(first, sessionID: "s", api: api)
        let ids = await api.ids
        XCTAssertEqual(ids.count, 3)
        XCTAssertEqual(ids[0], ids[1])
        XCTAssertNotEqual(ids[1], ids[2], "sending it again after success is a new command")
    }

    func testARefusedCommandReloadsTheList() async {
        let api = CommandService(offered: [result, ask])
        let thread = SessionThreadState()
        await thread.loadCommands(sessionID: "s", api: DemoBossAPI())
        thread.commands.offered = [result, ask]
        thread.noteText = "/return"
        await api.fail(with: SessionCommandError.notOffered)
        await api.offer([ask])
        let sent = await thread.send(.init(command: result, args: ""), sessionID: "s", api: api)
        XCTAssertFalse(sent)
        XCTAssertEqual(thread.commands.offered, [ask])
        XCTAssertEqual(thread.commands.refused, "/return", "it must not go out as a note next")
        thread.noteText = "/return now"
        XCTAssertNil(thread.commands.refused)
        XCTAssertNotNil(thread.sendError)
    }

    func testDirectMessagesOfferNoCommands() async {
        let thread = SessionThreadState()
        await thread.loadCommands(sessionID: SessionGrouping.directSessionID, api: DemoBossAPI())
        XCTAssertTrue(thread.commands.offered.isEmpty)
        await thread.loadCommands(sessionID: "sess-deploy", api: DemoBossAPI())
        XCTAssertFalse(thread.commands.offered.isEmpty)
    }
}

private actor CommandService: SessionCommandsServing, SessionNotesServing {
    private(set) var ids: [UUID] = []
    private var offered: [SessionCommand]
    private var failure: (any Error)?

    init(offered: [SessionCommand]) { self.offered = offered }

    func fail(with error: (any Error)?) { failure = error }
    func offer(_ commands: [SessionCommand]) { offered = commands }

    func listSessionCommands(sessionID: String) async throws -> [SessionCommand] { offered }

    func sendSessionCommand(_ invocation: SessionCommandInvocation, sessionID: String, messageID: UUID) async throws {
        ids.append(messageID)
        if let failure { throw failure }
    }

    func listSessionNotes(sessionID: String) async throws -> [SessionNote] { [] }
    func createSessionNote(sessionID: String, body: String, images: [SessionNoteUpload],
                           idempotencyKey: String) async throws -> SessionNote { throw URLError(.unsupportedURL) }
    func sessionNoteImage(sessionID: String, noteID: String, index: Int) async throws -> Data { Data() }
    func canCreateSessionNotes() async throws -> Bool { true }
}
