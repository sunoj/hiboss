// Targeted message lookup for demo-mode notification deep links.
// Exports: targeted fetches and message-detail fixtures.
// Dependencies: Foundation process environment, DemoBossAPI, and HibossKit.

import Foundation
import HibossKit

extension DemoBossAPI {
    func messageDetail(for messageID: MessageID) -> MessageDetail? {
        guard let message = messages.first(where: { $0.id == messageID }) else { return nil }
        let replies = messages.filter { $0.replyTo == messageID.rawValue }
        return MessageDetail(message: message, replies: replies)
    }

    func fetchMessage(_ messageID: MessageID) async throws -> MessageDetail {
        let rawDelay = ProcessInfo.processInfo.environment["HIBOSS_DEMO_MESSAGE_DELAY_MS"] ?? "0"
        let delay = UInt64(rawDelay) ?? 0
        if delay > 0 { try await Task.sleep(for: .milliseconds(delay)) }
        guard let detail = messageDetail(for: messageID) else {
            throw HibossAPIError.requestFailed(status: 404, message: "")
        }
        return detail
    }
}

enum DemoMarkdown {
    static func queue(fallback: [HistoryMessage]) -> [HistoryMessage] {
        guard ProcessInfo.processInfo.environment["HIBOSS_DEMO_MARKDOWN"] == "1" else { return fallback }
        let title = ProcessInfo.processInfo.environment["HIBOSS_DEMO_LONG_TITLE"] == "1"
            ? String(repeating: "Historical title ", count: 12) : "House update"
        let image = Bundle.main.url(forResource: "demo-coarse-grid", withExtension: "png")!
        let withImages = ProcessInfo.processInfo.environment["HIBOSS_DEMO_MARKDOWN_IMAGES"] == "1"
        let imageMarkdown = withImages ? "![Report image](\(image.absoluteString) \"Release reference\")" : ""
        let card = ProcessInfo.processInfo.environment["HIBOSS_DEMO_MARKDOWN_CARD"] == "1" ? cardFence : ""
        return [HistoryMessage(
            id: "markdown-report", body: title, agentName: "docs-agent", direction: "agent_to_boss",
            status: "delivered", priority: "normal", mode: "async", type: "task_update",
            metadata: MessageMetadata(options: [], content: """
            ## Result

            **Complete** report with [evidence](https://example.com).

            - First item
            - Second item

            > Verified details

            ```swift
            let ready = true
            ```

            ```copy Staging server
            hiboss setup --server https://staging.example.com
            ```

            \(imageMarkdown)
            \(card)
            """),
            createdAt: Date().ISO8601Format(), sessionId: withImages ? "sess-deploy" : "sess-markdown",
            sessionLabel: "house/fix/report", sessionBranch: "fix/report", sessionStatus: "working"
        )]
    }

    /// `HIBOSS_DEMO_MARKDOWN_CARD=1`: a finished task drawn as a catalog v4 message card.
    private static let cardFence = """
    ```hiboss-card
    {"catalogVersion":4,"spec":{"root":"main","elements":{
    "main":{"type":"Stack","props":{"direction":"vertical","gap":12},"children":["steps","plans"]},
    "steps":{"type":"Steps","props":{"label":"Report fix","items":{"$state":"/items"},
     "startedAt":"2026-12-21T07:00:00Z","endedAt":"2026-12-21T07:12:30Z"},"children":[]},
    "plans":{"type":"Compare","props":{"label":"Report size","options":[{"id":"old","label":"Before"},{"id":"new","label":"After"}],
     "rows":[{"label":"Lines","values":{"old":412,"new":168},"better":"lower"},{"label":"Tables","values":{"old":"Web","new":"Native"}}],
     "recommend":{"id":"new","reason":"same content, native tables"}},"children":[]}}},
    "state":{"items":[{"title":"Reproduce","status":"Done","agent":"claude"},
     {"title":"Fix the renderer","status":"Done","agent":"codex","retries":1},
     {"title":"Verify on iPhone","status":"Done","agent":"claude"}]}}
    ```
    """
}
