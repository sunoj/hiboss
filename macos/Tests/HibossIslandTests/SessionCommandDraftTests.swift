// Verifies where composer text goes, the list's keyboard state, and command sending in the session draft.
// Exports: SessionCommandDraftTests and the in-memory SessionCommandService shared with window tests.
// Dependencies: XCTest, HibossKit and production session command state; no windows or network.

import HibossKit
import SwiftUI
import XCTest
@testable import HibossIsland

@MainActor
final class SessionCommandDraftTests: XCTestCase {
    private let result = SessionCommand(name: "return", description: "Return the result")
    private let ask = SessionCommand(name: "ai", description: "Ask", input: .init(hint: "text", isRequired: true))

    func testOnlyAnOfferedCommandWithItsInputGoesOutAsACommand() {
        let menu = SessionCommandMenu(offered: [result, ask])
        func route(_ text: String, target: Bool = true) -> SessionComposerRoute {
            SessionComposerRoute(text: text, menu: menu, hasTarget: target)
        }
        XCTAssertEqual(route(" \n"), .empty)
        for target in [true, false] {
            XCTAssertEqual(route("/return", target: target), .command(.init(command: result, args: "")))
            XCTAssertEqual(route("/ai 翻译", target: target), .command(.init(command: ask, args: "翻译")))
            XCTAssertEqual(route("/ai ", target: target), .needsInput(.init(command: ask, args: "")))
            XCTAssertEqual(route("/re", target: target), .choosing)
        }
        XCTAssertEqual(route("/gone"), .reply(looksLikeCommand: true))
        XCTAssertEqual(route("/Users/me/x"), .reply(looksLikeCommand: false))
        XCTAssertEqual(route("looks good"), .reply(looksLikeCommand: false))
        XCTAssertEqual(route("looks good", target: false), .noTarget)
        XCTAssertEqual(SessionComposerRoute(text: "/return", menu: .init(), hasTarget: true),
                       .reply(looksLikeCommand: true), "the notice shows while no list is known")
        XCTAssertEqual([route("/return"), route("/ai "), route("/re"), route("hi"), route("hi", target: false)]
            .map(\.canSend), [true, false, false, true, false])
    }

    /// A message row edits the same reply drafts the composer shows.
    func testAReplyDraftIsNeverACommandHoweverItStarts() {
        var draft = SessionCommandDraft(menu: .init(offered: [result]))
        XCTAssertEqual(draft.route(showing: "/return", hasTarget: true), .reply(looksLikeCommand: true))
        draft.menu.refused = "/return"
        XCTAssertEqual(draft.route(showing: "hello", hasTarget: true), .reply(looksLikeCommand: false))
        for text in ["/return", " /return", "\n/return"] {
            XCTAssertTrue(SessionCommandDraft.holds(text), text)
            draft.text = text
            XCTAssertEqual(draft.route(showing: text, hasTarget: true), .command(.init(command: result, args: "")))
        }
        for text in ["", "return", "see /return"] { XCTAssertFalse(SessionCommandDraft.holds(text), text) }
    }

    func testComposerTextIsKeptInOneDraft() {
        let state = AttentionReplyState()
        state.drafts["m"] = "/return"
        state.storeComposerText("/return", sessionID: "s", target: "m")
        XCTAssertEqual(state.commandDrafts["s"]?.target, "m")
        XCTAssertEqual(state.commandDrafts["s"]?.text, "/return", "choosing the text a row drafted makes it a command")
        XCTAssertNil(state.drafts["m"])
        state.drafts["m"] = "typed in the row"
        state.storeComposerText("/return now", sessionID: "s", target: "m")
        XCTAssertEqual(state.drafts["m"], "typed in the row", "typing a command leaves the row's draft alone")
        state.storeComposerText("thanks", sessionID: "s", target: "m")
        XCTAssertEqual(state.commandDrafts["s"]?.text, "")
        XCTAssertNil(state.commandDrafts["s"]?.target)
        XCTAssertEqual(state.drafts["m"], "thanks")
        state.storeComposerText("no message yet", sessionID: "t", target: nil)
        XCTAssertEqual(state.commandDrafts["t"]?.text, "no message yet")
    }

    func testRefusedTextIsNotSentAsAReply() async {
        let service = SessionCommandService(offered: [ask])
        let state = state(typing: "/return", offered: [result, ask])
        await service.fail(with: SessionCommandError.notOffered)
        let sent = await state.send(.init(command: result, args: ""), sessionID: "s", service: service)
        XCTAssertFalse(sent)
        var draft = state.commandDrafts["s", default: .init()]
        XCTAssertEqual(draft.menu.offered, [ask])
        XCTAssertNotNil(draft.error)
        XCTAssertEqual(SessionComposerRoute(text: draft.text, menu: draft.menu, hasTarget: true), .refused)
        draft.text = "/return please"
        XCTAssertEqual(SessionComposerRoute(text: draft.text, menu: draft.menu, hasTarget: true),
                       .reply(looksLikeCommand: true))
    }

    func testARetryRepeatsTheSignedIDAndTypingItAgainDoesNot() async {
        let service = SessionCommandService(offered: [result])
        let state = state(typing: "/return", offered: [result])
        let invocation = SessionCommandInvocation(command: result, args: "")
        await service.fail(with: URLError(.networkConnectionLost))
        let lost = await state.send(invocation, sessionID: "s", service: service)
        XCTAssertFalse(lost)
        XCTAssertEqual(state.commandDrafts["s"]?.text, "/return")
        await service.fail(with: nil)
        let sent = await state.send(invocation, sessionID: "s", service: service)
        XCTAssertTrue(sent)
        XCTAssertEqual(state.commandDrafts["s"]?.text, "")
        XCTAssertNil(state.commandDrafts["s"]?.error)
        state.commandDrafts["s"]?.text = "/return"
        _ = await state.send(invocation, sessionID: "s", service: service)
        let ids = await service.ids
        XCTAssertEqual(ids.count, 3)
        XCTAssertEqual(ids[0], ids[1])
        XCTAssertNotEqual(ids[1], ids[2])
    }

    func testAnAccountChangeDropsTheDraftAndTheLateAnswer() async {
        let identity = AccountAuthorization()
        let state = AttentionReplyState(identity: identity)
        let service = SessionCommandService(offered: [result])
        await state.loadCommands(sessionID: "s", service: service)
        state.commandDrafts["s"]?.text = "/return"
        await service.beforeAnswer { await MainActor.run { identity.changed() } }
        let sent = await state.send(.init(command: result, args: ""), sessionID: "s", service: service)
        XCTAssertFalse(sent)
        XCTAssertNil(state.commandDrafts["s"])
        await state.loadCommands(sessionID: "s", service: service)
        XCTAssertNil(state.commandDrafts["s"], "a list read for the previous account is dropped")
    }

    func testDirectMessagesOfferNoCommands() async {
        let state = AttentionReplyState()
        let service = SessionCommandService(offered: [result])
        await state.loadCommands(sessionID: SessionGrouping.directSessionID, service: service)
        XCTAssertTrue(state.commandDrafts.isEmpty)
    }

    func testTheKeyboardMovesPicksAndCloses() {
        var picker = SessionCommandPicker()
        let matches = [result, ask]
        XCTAssertEqual(picker.press(.return, matches: [], text: "hi"), .ignored, "no list, no capture")
        XCTAssertEqual(picker.press(.downArrow, matches: matches, text: "/"), .handled)
        XCTAssertEqual(picker.press(.return, matches: matches, text: "/"), .choose(ask))
        XCTAssertEqual(picker.press(.downArrow, matches: matches, text: "/"), .handled)
        XCTAssertEqual(picker.index, 0, "wraps at the end")
        XCTAssertEqual(picker.press(.upArrow, matches: matches, text: "/"), .handled)
        XCTAssertEqual(picker.index, 1)
        XCTAssertEqual(picker.press(.tab, matches: [result], text: "/r"), .choose(result), "a shorter list clamps")
        XCTAssertEqual(picker.press(.escape, matches: matches, text: "/"), .handled)
        XCTAssertEqual(picker.visible(matches, for: "/"), [])
        XCTAssertEqual(picker.visible(matches, for: "/r"), matches)
        picker.textChanged(to: "")
        picker.textChanged(to: "/")
        XCTAssertEqual(picker.visible(matches, for: "/"), matches, "typing / again opens it again")
    }

    private func state(typing text: String, offered: [SessionCommand]) -> AttentionReplyState {
        let state = AttentionReplyState()
        state.commandDrafts["s"] = SessionCommandDraft(menu: .init(offered: offered))
        state.commandDrafts["s"]?.text = text
        return state
    }
}

actor SessionCommandService: SessionCommandsServing {
    private(set) var ids: [UUID] = []
    private(set) var sent: [String] = []
    private var offered: [SessionCommand]
    private var failure: (any Error)?
    private var hook: (@Sendable () async -> Void)?

    init(offered: [SessionCommand]) { self.offered = offered }

    func fail(with error: (any Error)?) { failure = error }
    func beforeAnswer(_ hook: @escaping @Sendable () async -> Void) { self.hook = hook }

    func listSessionCommands(sessionID: String) async throws -> [SessionCommand] {
        await hook?()
        return offered
    }

    func sendSessionCommand(_ invocation: SessionCommandInvocation, sessionID: String, messageID: UUID) async throws {
        ids.append(messageID)
        await hook?()
        if let failure { throw failure }
        sent.append(invocation.body)
    }
}
