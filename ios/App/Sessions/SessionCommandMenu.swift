// The `/` commands a session offers: loading, suggestions while typing, and signed sending.
// Exports SessionCommandMenu, SessionCommandSuggestions and SessionCommandMenuItems.
// Dependencies: HibossKit command contract and the session's draft state.

import HibossKit
import SwiftUI

struct SessionCommandMenu {
    var offered: [SessionCommand] = []
    /// Kept after a failure, so sending the same command again cannot run it twice. Dropped when the
    /// field changes: the same text typed later is a new command.
    var attempt: (body: String, id: UUID)?
    /// Text the server refused as a command. It must not go out as a note on the next tap.
    var refused: String?

    func invocation(in text: String) -> SessionCommandInvocation? {
        SessionCommandInvocation(text: text, commands: offered)
    }

    func suggestions(for text: String) -> [SessionCommand] {
        SessionCommand.suggestions(for: text, in: offered)
    }

    /// `/name …` that the known list does not offer, so it would be sent as an ordinary note.
    func isUnknown(_ text: String) -> Bool {
        text.wholeMatch(of: /\s*\/[A-Za-z][A-Za-z0-9_-]*(\s.*)?/.dotMatchesNewlines()) != nil
            && invocation(in: text) == nil && suggestions(for: text).isEmpty
    }

    mutating func textChanged(to text: String) {
        if invocation(in: text)?.body != attempt?.body { attempt = nil }
        if text != refused { refused = nil }
    }
}

extension SessionThreadState {
    /// Runs when the session opens, when `/` is typed and after a refusal; there is no polling loop.
    func loadCommands(sessionID: String, api: (any SessionCommandsServing)?) async {
        guard sessionID != SessionGrouping.directSessionID, let api,
              let offered = try? await api.listSessionCommands(sessionID: sessionID) else { return }
        commands.offered = offered
    }

    /// Puts the command into the note field, keeping text already drafted as its arguments.
    func choose(_ command: SessionCommand) {
        let partial = !commands.suggestions(for: noteText).isEmpty
        let draft = commands.invocation(in: noteText)?.args ?? (partial ? "" : noteText)
        choseNote = true
        sendError = nil
        noteText = command.input == nil && draft.isEmpty ? "/\(command.name)" : "/\(command.name) \(draft)"
    }

    /// True once the server has stored the command.
    func send(_ invocation: SessionCommandInvocation, sessionID: String, api: any SessionNotesServing) async -> Bool {
        guard !sending, let service = api as? any SessionCommandsServing else { return false }
        if commands.attempt?.body != invocation.body { commands.attempt = (invocation.body, UUID()) }
        guard let id = commands.attempt?.id else { return false }
        sending = true
        sendError = nil
        defer { sending = false }
        do {
            try await service.sendSessionCommand(invocation, sessionID: sessionID, messageID: id)
            noteText = ""
            return true
        } catch let error as SessionCommandError {
            sendError = error.explanation
            commands.refused = noteText
            if let offered = try? await service.listSessionCommands(sessionID: sessionID) { commands.offered = offered }
        } catch { sendError = error.localizedDescription }
        return false
    }
}

private extension SessionCommandError {
    var explanation: String {
        switch self {
        case .notOffered: String(localized: "This session no longer offers this command.")
        case .sessionEnded: String(localized: "This session has ended and can't run commands.")
        case .unsigned: String(localized: "This device has no signing key. Connect it again to send commands.")
        }
    }
}

/// Commands matching the typed `/…`, then what the chosen one still needs.
struct SessionCommandSuggestions: View {
    @ObservedObject var thread: SessionThreadState
    let onChoose: () -> Void

    private var matches: [SessionCommand] { thread.commands.suggestions(for: thread.noteText) }

    var body: some View {
        if !matches.isEmpty {
            ViewThatFits(in: .vertical) {
                list
                ScrollView { list }
            }
            .frame(maxHeight: 220).fixedSize(horizontal: false, vertical: true)
            .background(Theme.surface, in: RoundedRectangle(cornerRadius: Radius.large))
            .overlay { RoundedRectangle(cornerRadius: Radius.large).strokeBorder(.primary.opacity(0.09)) }
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("session-command-suggestions")
        } else if let invocation = thread.commands.invocation(in: thread.noteText) {
            if !thread.images.isEmpty {
                Text("Commands can't include images.").font(.caption).foregroundStyle(Theme.ink2)
            } else if invocation.args.isEmpty, let hint = invocation.command.input?.hint {
                Text(verbatim: hint).font(.caption).foregroundStyle(Theme.ink2)
                    .accessibilityIdentifier("session-command-hint")
            }
        } else if thread.commands.refused == nil, thread.commands.isUnknown(thread.noteText) {
            Text("Not a command of this session. It will be sent as a note.")
                .font(.caption).foregroundStyle(Theme.ink2)
                .accessibilityIdentifier("session-command-unknown")
        }
    }

    private var list: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(matches) { command in
                Button {
                    thread.choose(command)
                    onChoose()
                } label: {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(verbatim: "/\(command.name)").font(.callout.weight(.semibold)).foregroundStyle(Theme.ink)
                        Text(verbatim: command.description).font(.footnote).foregroundStyle(Theme.ink2)
                    }
                    .padding(.horizontal, Space.m).padding(.vertical, Space.xs)
                    .frame(maxWidth: .infinity, minHeight: ControlMetric.minTap, alignment: .leading)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("session-command-\(command.name)")
            }
        }
    }
}

/// The same commands in the composer's mode menu, reachable while a reply target is selected.
struct SessionCommandMenuItems: View {
    @ObservedObject var thread: SessionThreadState
    let onChoose: () -> Void

    var body: some View {
        if !thread.commands.offered.isEmpty {
            Section("Commands") {
                ForEach(thread.commands.offered) { command in
                    Button {
                        thread.choose(command)
                        onChoose()
                    } label: {
                        Text(verbatim: "/\(command.name)")
                        Text(verbatim: command.description)
                    }
                }
            }
        }
    }
}
