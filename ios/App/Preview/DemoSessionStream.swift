// Demo session-stream extras: mixed directions plus non-message kinds for UI shots.
// Exports: DemoSessionStream history projection and DemoBossAPI's inactive passive feed.
// Dependencies: Foundation, HibossKit SessionEvent / HistoryMessage.

import Foundation
import HibossKit

extension DemoBossAPI {
    func feedStream() async -> AsyncThrowingStream<HistoryMessage, Error> {
        AsyncThrowingStream { $0.finish() }
    }
}

enum DemoSessionStream {
    static func events(for sessionID: String, from messages: [HistoryMessage]) -> [SessionEvent] {
        let noteReply = HistoryMessage(
            id: MessageID(rawValue: "reply-1"), body: "The small rollout is underway.",
            agentName: "worker-deploy", direction: "agent_to_boss", status: "delivered",
            priority: "normal", createdAt: "2026-11-02 09:06:00", sessionId: "sess-deploy")
        let projected = (messages + (sessionID == "sess-deploy" ? [noteReply] : []))
            .filter { $0.sessionId == sessionID || $0.targetSessionId == sessionID }
            .sorted { ($0.createdDate ?? .distantPast) < ($1.createdDate ?? .distantPast) }
            .enumerated()
            .map { index, message in project(message, sessionID: sessionID, sequence: index + 1) }
        guard sessionID == "sess-deploy" else { return projected }
        return spliceNonMessageEvents(into: projected)
    }

    private static func project(_ message: HistoryMessage, sessionID: String, sequence: Int) -> SessionEvent {
        var payload: [String: AnyJSON] = ["body": .string(message.body), "priority": .string(message.priority)]
        var metadata: [String: AnyJSON] = [:]
        if message.metadata?.isAutoDefault == true {
            metadata = ["auto_default": .bool(true), "source": .string("api")]
        }
        if let reason = message.metadata?.dismissed { metadata["dismissed"] = .string(reason.rawValue) }
        if let url = message.metadata?.fileURL { metadata["file_url"] = .string(url) }
        // Webhook messages carry their cards and channel class, like the server's message events.
        if message.metadata?.source == "webhook", let data = try? JSONEncoder().encode(message.metadata),
           case let .object(full)? = try? JSONDecoder().decode(AnyJSON.self, from: data) {
            metadata = full
        }
        if !metadata.isEmpty { payload["metadata"] = .object(metadata) }
        return SessionEvent(
            id: "evt-\(message.id.rawValue)", sessionId: sessionID, sequence: sequence,
            kind: "message", direction: message.direction, actorName: message.agentName,
            messageId: message.id.rawValue, payload: .object(payload), createdAt: message.createdAt
        )
    }

    private static func spliceNonMessageEvents(into events: [SessionEvent]) -> [SessionEvent] {
        var result: [SessionEvent] = []
        for event in events {
            result.append(event)
            if event.messageId == "r0" {
                result.append(contentsOf: stagingSideband(after: event))
            }
        }
        return result.enumerated().map { index, event in
            copy(event, sequence: index + 1)
        }
    }

    private static func stagingSideband(after event: SessionEvent) -> [SessionEvent] {
        let sid = event.sessionId
        let actor = event.actorName
        let when = event.createdAt
        return [
            SessionEvent(
                id: "evt-tool-call", sessionId: sid, sequence: 0, kind: "tool_call",
                direction: "agent_to_boss", actorName: actor,
                payload: .object(["body": .string("xcodebuild test -scheme Storefront"), "tool": .string("bash")]),
                createdAt: when
            ),
            SessionEvent(
                id: "evt-tool-result", sessionId: sid, sequence: 0, kind: "tool_result",
                direction: "agent_to_boss", actorName: actor,
                payload: .object(["body": .string(Self.longToolOutput)]),
                createdAt: when
            ),
            SessionEvent(
                id: "evt-hook", sessionId: sid, sequence: 0, kind: "hook",
                direction: "agent_to_boss", actorName: actor,
                payload: .object(["summary": .string("SessionStart completed")]),
                createdAt: when
            ),
            SessionEvent(
                id: "evt-unknown", sessionId: sid, sequence: 0, kind: "future_kind",
                actorName: actor,
                payload: .object(["note": .string("kept by fallback")]),
                createdAt: when
            ),
        ]
    }

    private static func copy(_ event: SessionEvent, sequence: Int) -> SessionEvent {
        SessionEvent(
            id: event.id, sessionId: event.sessionId, sequence: sequence,
            kind: event.kind, direction: event.direction,
            actorAgentId: event.actorAgentId, actorName: event.actorName,
            targetAgentId: event.targetAgentId, messageId: event.messageId,
            source: event.source, payload: event.payload, raw: event.raw,
            createdAt: event.createdAt
        )
    }

    private static let longToolOutput = """
    Test Suite 'All Tests' started.
    Test Suite 'StorefrontTests.xctest' started.
    Test Case '-[StorefrontTests.CartStoreTests testCheckoutKeepsTheCartUntilPaymentSettles]' passed (0.041 seconds).
    Test Case '-[StorefrontTests.CatalogLayoutTests testUnknownCategoryRendersAsPlainRow]' passed (0.002 seconds).
    ** TEST SUCCEEDED ** 34 tests, 0 failures, 214 assertions. Full log retained for the operator.
    """
}

extension DemoBossAPI {
    func messageStream() async -> AsyncThrowingStream<BossEvent, Error> {
        let mode = ProcessInfo.processInfo.environment["HIBOSS_DEMO_CONNECTION"]
        if mode == "connecting" {
            await withCheckedContinuation { (_: CheckedContinuation<Void, Never>) in }
        }
        return AsyncThrowingStream { continuation in
            if mode == "failed" {
                continuation.finish(throwing: DemoConnectionError.failed)
                return
            }
            continuation.onTermination = { _ in }
            Self.scheduleRemoteAnswer(on: continuation)

        }
    }

    /// `HIBOSS_DEMO_REMOTE_ANSWER_MS=<ms>`: the grid decision is answered on a Mac after that delay.
    private static func scheduleRemoteAnswer(
        on continuation: AsyncThrowingStream<BossEvent, Error>.Continuation
    ) {
        guard let delay = Int(ProcessInfo.processInfo.environment["HIBOSS_DEMO_REMOTE_ANSWER_MS"] ?? ""),
              delay > 0 else { return }
        Task {
            try? await Task.sleep(for: .milliseconds(delay))
            let mac = AnsweringDevice(clientID: "demo-mac", kind: "macos", label: "Mac mini")
            continuation.yield(.resolved(OptionResolution(id: "c5", status: .replied,
                                                          answer: DemoOptionMedia.fine,
                                                          source: "macos", answeredBy: mac)))
        }
    }
}
