// Sample decisions for screenshots and simulator checks, shown when the app is launched with
// HIBOSS_WATCH_DEMO=1. Never used otherwise; the real list only comes from the iPhone.
// Exports WatchDemo. Dependencies: Foundation, WatchShared.

import Foundation

enum WatchDemo {
    static var isActive: Bool { environment["HIBOSS_WATCH_DEMO"] == "1" }
    /// The opened decision scrolls to its options (HIBOSS_WATCH_DEMO_SCROLL=options).
    static var scrollsToOptions: Bool { isActive && environment["HIBOSS_WATCH_DEMO_SCROLL"] == "options" }
    /// The opened decision shows the confirm sheet for this option (HIBOSS_WATCH_DEMO_CONFIRM).
    static var confirming: String? { isActive ? environment["HIBOSS_WATCH_DEMO_CONFIRM"] : nil }
    /// The opened decision is answered with this option at launch (HIBOSS_WATCH_DEMO_ANSWER).
    static var answer: String? { isActive ? environment["HIBOSS_WATCH_DEMO_ANSWER"] : nil }

    /// A demo launch can open one decision (HIBOSS_WATCH_DEMO_OPEN=<id>) or the demo message.
    static var initialPath: [WatchRoute] {
        guard isActive else { return [] }
        if let id = environment["HIBOSS_WATCH_DEMO_OPEN"] { return [.decision(id)] }
        return message.map { [.message($0.id, choice: nil, serial: UUID())] } ?? []
    }

    /// An ordinary message opened as from a notification (HIBOSS_WATCH_DEMO_MESSAGE=demo-note).
    static var message: WatchMessage? {
        guard isActive, let id = environment["HIBOSS_WATCH_DEMO_MESSAGE"] else { return nil }
        return WatchMessage(
            id: id, title: "Nightly backup finished: 3 databases, 41.2 GB, verified.",
            content: "**billing** 18.4 GB · **auth** 9.1 GB · **events** 13.7 GB\n"
                + "Restore test passed on a scratch instance in 6 min 12 s. The oldest snapshot "
                + "(30 days) was pruned.",
            origin: "claude · ops-backup", sentAt: .now.addingTimeInterval(-6 * 60), complete: true)
    }

    private static var environment: [String: String] { ProcessInfo.processInfo.environment }

    static func snapshot(now: Date = .now) -> WatchSnapshot {
        WatchSnapshot(decisions: [
            decision("demo-rollback", "Error rate is 6.2% since deploy 2.14.0. Roll back now?",
                     origin: "claude · billing-svc", options: ["Roll back", "Keep 2.14.0"],
                     defaultOption: "Roll back", deadline: now.addingTimeInterval(4 * 60), urgent: true),
            decision("demo-deploy", "Staging is green: 412 tests passed. Deploy build 2.14.0 to production?",
                     origin: "claude · checkout-api", options: ["Deploy to prod", "Hold"],
                     defaultOption: "Hold", deadline: now.addingTimeInterval(12 * 60), urgent: true,
                     excerpt: "**Staging** passed all **412** tests.\nCanary error rate 0.02%, p95 latency 180 ms."),
            decision("demo-fix", "Two fixes for the token refresh race are ready. Which one ships?",
                     origin: "codex · auth-gateway", options: ["Lock per session", "Retry with jitter"],
                     defaultOption: nil, deadline: now.addingTimeInterval(100 * 60), urgent: false),
            decision("demo-docs", "Regenerate the API reference now or with the next release?",
                     origin: "claude · docs-site", options: [], defaultOption: nil, deadline: nil,
                     urgent: false, kind: .text),
        ], generatedAt: now, connected: true)
    }

    private static func decision(_ id: String, _ title: String, origin: String, options: [String],
                                 defaultOption: String?, deadline: Date?, urgent: Bool,
                                 excerpt: String? = nil, kind: WatchDecision.Kind = .choice) -> WatchDecision {
        WatchDecision(id: id, title: title, excerpt: excerpt, options: options, defaultOption: defaultOption,
                      deadline: deadline, urgent: urgent, origin: origin, kind: kind)
    }
}
