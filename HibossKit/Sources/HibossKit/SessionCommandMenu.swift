// What a composer knows about its session's commands while the boss types one.
// Exports SessionCommandMenu, shared by the iOS and Mac composers.
// Dependencies: Foundation and the SessionCommand contract.

import Foundation

public struct SessionCommandMenu: Equatable, Sendable {
    public var offered: [SessionCommand]
    /// Text the server refused as a command. It must not go out as an ordinary message on the next tap.
    public var refused: String?
    /// Kept after a failure, so sending the same command again cannot run it twice. Dropped when the
    /// field changes: the same text typed later is a new command.
    private var attempt: Attempt?

    private struct Attempt: Equatable, Sendable {
        let body: String
        let id: UUID
    }

    public init(offered: [SessionCommand] = []) { self.offered = offered }

    public func invocation(in text: String) -> SessionCommandInvocation? {
        SessionCommandInvocation(text: text, commands: offered)
    }

    public func suggestions(for text: String) -> [SessionCommand] {
        SessionCommand.suggestions(for: text, in: offered)
    }

    /// `/name …` that the known list does not offer, so it would be sent as an ordinary message.
    public func isUnknown(_ text: String) -> Bool {
        text.wholeMatch(of: /\s*\/[A-Za-z][A-Za-z0-9_-]*(\s.*)?/.dotMatchesNewlines()) != nil
            && invocation(in: text) == nil && suggestions(for: text).isEmpty
    }

    /// The field's text once `command` is chosen; text already drafted becomes its arguments.
    public func text(choosing command: SessionCommand, over text: String) -> String {
        let partial = !suggestions(for: text).isEmpty
        let draft = invocation(in: text)?.args ?? (partial ? "" : text)
        return command.input == nil && draft.isEmpty ? "/\(command.name)" : "/\(command.name) \(draft)"
    }

    /// The signed id for this send: the previous one when it repeats a send that did not succeed.
    public mutating func messageID(for invocation: SessionCommandInvocation) -> UUID {
        if let attempt, attempt.body == invocation.body { return attempt.id }
        let id = UUID()
        attempt = Attempt(body: invocation.body, id: id)
        return id
    }

    public mutating func textChanged(to text: String) {
        if invocation(in: text)?.body != attempt?.body { attempt = nil }
        if text != refused { refused = nil }
    }
}
