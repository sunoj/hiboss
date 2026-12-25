// Slash commands an agent offers in its session, and the signed request that sends one.
// Exports SessionCommand, SessionCommandInvocation, SessionCommandError and SessionCommandsServing.
// Dependencies: Foundation, BossMessageJWS and HibossAPI authenticated requests.

import Foundation

public struct SessionCommand: Codable, Identifiable, Equatable, Sendable {
    public struct Input: Codable, Equatable, Sendable {
        public let hint: String
        public let isRequired: Bool

        enum CodingKeys: String, CodingKey { case hint, isRequired = "required" }

        public init(hint: String, isRequired: Bool = false) {
            self.hint = hint
            self.isRequired = isRequired
        }

        public init(from decoder: Decoder) throws {
            let values = try decoder.container(keyedBy: CodingKeys.self)
            hint = try values.decode(String.self, forKey: .hint)
            isRequired = try values.decodeIfPresent(Bool.self, forKey: .isRequired) ?? false
        }
    }

    public let name: String
    public let description: String
    public let input: Input?
    public var id: String { name }

    public init(name: String, description: String, input: Input? = nil) {
        self.name = name
        self.description = description
        self.input = input
    }

    /// The commands to suggest while only a command name has been typed, as in `/re`.
    public static func suggestions(for text: String, in commands: [SessionCommand]) -> [SessionCommand] {
        guard text.hasPrefix("/"), !text.contains(where: \.isWhitespace) else { return [] }
        let typed = text.dropFirst().lowercased()
        return commands.filter { $0.name.hasPrefix(typed) }
    }
}

public struct SessionCommandInvocation: Equatable, Sendable {
    public let command: SessionCommand
    public let args: String

    public init(command: SessionCommand, args: String) {
        self.command = command
        self.args = args
    }

    /// Reads `/name arguments`. Nil when the session does not offer the name, so the text is ordinary.
    public init?(text: String, commands: [SessionCommand]) {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard text.hasPrefix("/") else { return nil }
        let name = text.dropFirst().prefix { !$0.isWhitespace }
        guard let command = commands.first(where: { $0.name == name.lowercased() }) else { return nil }
        self.command = command
        args = text.dropFirst(name.count + 1).trimmingCharacters(in: .whitespacesAndNewlines)
    }

    public var lacksRequiredInput: Bool { command.input?.isRequired == true && args.isEmpty }

    /// The message text the signature covers and the agent reads; it identifies the invocation.
    public var body: String { args.isEmpty ? "/\(command.name)" : "/\(command.name) \(args)" }
}

public enum SessionCommandError: Error, Equatable, Sendable {
    /// The session's list changed since it was read.
    case notOffered
    case sessionEnded
    /// This client has no signing key, and a command has no unsigned form.
    case unsigned
}

public protocol SessionCommandsServing: Sendable {
    /// Empty for a client that cannot sign, because it could not send any of them.
    func listSessionCommands(sessionID: String) async throws -> [SessionCommand]
    /// Repeating a `messageID` after a lost response does not send the command twice.
    func sendSessionCommand(_ invocation: SessionCommandInvocation, sessionID: String, messageID: UUID) async throws
}

extension HibossAPI: SessionCommandsServing {
    public func listSessionCommands(sessionID: String) async throws -> [SessionCommand] {
        struct Response: Decodable { let commands: [SessionCommand] }
        guard messageSigner != nil else { return [] }
        return try await decode(Response.self, from: commandsURL(sessionID), context: "session commands").commands
    }

    public func sendSessionCommand(
        _ invocation: SessionCommandInvocation, sessionID: String, messageID: UUID
    ) async throws {
        guard let messageSigner else { throw SessionCommandError.unsigned }
        var request = authorizedRequest(url: commandsURL(sessionID), method: "POST")
        request.httpBody = try JSONEncoder().encode(CommandPayload(
            name: invocation.command.name, args: invocation.args,
            signedMessage: BossMessageJWS.signedCommand(
                invocation, sessionID: sessionID, provider: messageSigner, messageID: messageID)))
        let (data, response) = try await session.data(for: request)
        if (response as? HTTPURLResponse)?.statusCode == 409 {
            switch String(decoding: data, as: UTF8.self) {
            case "unknown_command": throw SessionCommandError.notOffered
            case "session_ended": throw SessionCommandError.sessionEnded
            case let reason: throw HibossAPIError.requestFailed(status: 409, message: reason)
            }
        }
        try await validate(response)
    }

    private func commandsURL(_ sessionID: String) -> URL {
        apiURL.appendingPathComponent("sessions")
            .appendingPathComponent(sessionID).appendingPathComponent("commands")
    }
}

private struct CommandPayload: Encodable {
    let name: String
    let args: String
    let signedMessage: String

    enum CodingKeys: String, CodingKey { case name, args, signedMessage = "signed_message" }
}

extension OptionFlowStore {
    /// Commands go through the store's own signed client; nil while disconnected or unsupported.
    public var sessionCommandsService: (any SessionCommandsServing)? { api as? any SessionCommandsServing }
}
