// Session commands for demo mode: two offered commands whose messages stay in memory.
// Exports DemoBossAPI SessionCommandsServing conformance; never contacts a server.
// Dependencies: HibossKit and Foundation.

import Foundation
import HibossKit

extension DemoBossAPI: SessionCommandsServing {
    func listSessionCommands(sessionID: String) async throws -> [SessionCommand] {
        if ProcessInfo.processInfo.environment["HIBOSS_DEMO_COMMANDS"] == "0" { return [] }
        return [SessionCommand(name: "return", description: "Return the current result"),
                SessionCommand(name: "ai", description: "Ask the model about this session",
                               input: .init(hint: "Text to translate or a question", isRequired: true))]
            .filter { $0.name != refusedCommand }
    }

    func sendSessionCommand(
        _ invocation: SessionCommandInvocation, sessionID: String, messageID: UUID
    ) async throws {
        try await DemoDelay.wait("COMMAND")
        if ProcessInfo.processInfo.environment["HIBOSS_DEMO_COMMAND_FAILS"] == "1" {
            refusedCommand = invocation.command.name
            throw SessionCommandError.notOffered
        }
        let id = MessageID(rawValue: messageID.uuidString)
        guard !messages.contains(where: { $0.id == id }) else { return }
        let body = invocation.args.isEmpty ? "/\(invocation.command.name)"
            : "/\(invocation.command.name) \(invocation.args)"
        messages.append(HistoryMessage(
            id: id, body: body, agentName: "worker-deploy", direction: "boss_to_agent", status: "sent",
            priority: "normal", createdAt: Date().ISO8601Format(), sessionId: sessionID))
    }
}
