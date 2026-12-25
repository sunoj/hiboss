// A session's command draft and signed sending, kept apart from reply drafts: History edits those
// too, and would send `/name` as an ordinary reply.
// Exports: SessionCommandDraft, SessionComposerRoute, and AttentionReplyState command loading/sending.
// Dependencies: HibossKit SessionCommandMenu and SessionCommandsServing, and AttentionReplyState.

import Foundation
import HibossKit

struct SessionCommandDraft: Equatable {
    /// Text that starts with `/`, or any text typed while the session has no message to reply to.
    var text = "" { didSet { menu.textChanged(to: text) } }
    /// The message `text` answers if it goes out as a reply; kept while the session is not on screen.
    var target: MessageID?
    var menu = SessionCommandMenu()
    var isSending = false
    var error: String?

    /// Whether the composer keeps `text` here instead of in the reply drafts it shares with History.
    static func holds(_ text: String) -> Bool {
        text.drop(while: \.isWhitespace).hasPrefix("/")
    }

    /// Only text kept here can be a command. A reply draft shown in the composer may start with `/`
    /// too, and was typed as a reply.
    func route(showing shown: String, hasTarget: Bool) -> SessionComposerRoute {
        SessionComposerRoute(text: shown, menu: text.isEmpty ? .init() : menu, hasTarget: hasTarget)
    }
}

/// Where the composer's text goes when it is sent.
enum SessionComposerRoute: Equatable {
    case empty
    case command(SessionCommandInvocation)
    case needsInput(SessionCommandInvocation)
    /// A half-typed command name, which must not go out as a reply.
    case choosing
    /// The server refused this text as a command; it stays until it is edited.
    case refused
    case reply(looksLikeCommand: Bool)
    case noTarget

    init(text: String, menu: SessionCommandMenu, hasTarget: Bool) {
        if text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            self = .empty
        } else if let invocation = menu.invocation(in: text) {
            self = invocation.lacksRequiredInput ? .needsInput(invocation) : .command(invocation)
        } else if menu.refused != nil {
            self = .refused
        } else if !menu.suggestions(for: text).isEmpty {
            self = .choosing
        } else {
            self = hasTarget ? .reply(looksLikeCommand: menu.isUnknown(text)) : .noTarget
        }
    }

    var canSend: Bool {
        switch self {
        case .command, .reply: true
        case .empty, .needsInput, .choosing, .refused, .noTarget: false
        }
    }

    var isCommand: Bool {
        switch self {
        case .command, .needsInput, .choosing, .refused: true
        case .empty, .reply, .noTarget: false
        }
    }
}

extension AttentionReplyState {
    /// Keeps command text, and any text without a message to reply to, in the session's draft and
    /// other text in the reply draft of `target`.
    func storeComposerText(_ text: String, sessionID: String, target: MessageID?) {
        let current = commandDrafts[sessionID]
        let wasCommand = current?.text.isEmpty == false
        let takesCommand = SessionCommandDraft.holds(text) || target == nil
        if takesCommand || wasCommand || current?.error != nil {
            commandDrafts[sessionID, default: .init()].text = takesCommand ? text : ""
            commandDrafts[sessionID]?.target = takesCommand ? target : nil
            commandDrafts[sessionID]?.error = nil
        }
        guard let target else { return }
        if !takesCommand { drafts[target] = text } else if !wasCommand { drafts[target] = nil }
    }

    /// Runs when the session opens, when `/` is typed and after a refusal; there is no polling loop.
    func loadCommands(sessionID: String, service: (any SessionCommandsServing)?) async {
        guard sessionID != SessionGrouping.directSessionID, let service else { return }
        let generation = identity.generation
        guard let offered = try? await service.listSessionCommands(sessionID: sessionID),
              generation == identity.generation,
              commandDrafts[sessionID, default: .init()].menu.offered != offered else { return }
        commandDrafts[sessionID, default: .init()].menu.offered = offered
    }

    /// True once the server has stored the command. A failed one stays in the field, and sending the
    /// same text again repeats its signed id.
    func send(_ invocation: SessionCommandInvocation, sessionID: String,
              service: any SessionCommandsServing) async -> Bool {
        var draft = commandDrafts[sessionID, default: .init()]
        guard !draft.isSending else { return false }
        let generation = identity.generation
        let id = draft.menu.messageID(for: invocation)
        draft.isSending = true
        draft.error = nil
        commandDrafts[sessionID] = draft
        var failure: String?
        var refusal: SessionCommandError?
        do {
            try await service.sendSessionCommand(invocation, sessionID: sessionID, messageID: id)
        } catch let error as SessionCommandError {
            refusal = error
            failure = error.explanation
        } catch { failure = L("Couldn't send the command. Try again.") }
        let offered = refusal == nil ? nil : try? await service.listSessionCommands(sessionID: sessionID)
        guard generation == identity.generation, var draft = commandDrafts[sessionID] else { return false }
        draft.isSending = false
        draft.error = failure
        if failure == nil { draft.text = "" }
        if refusal != nil { draft.menu.refused = draft.text }
        if let offered { draft.menu.offered = offered }
        commandDrafts[sessionID] = draft
        return failure == nil
    }
}

private extension SessionCommandError {
    var explanation: String {
        switch self {
        case .notOffered: L("This session no longer offers this command.")
        case .sessionEnded: L("This session has ended and can't run commands.")
        case .unsigned: L("This Mac has no signing key. Connect it again to send commands.")
        }
    }
}
