// Demo backing data so the UI can be exercised without a live server.
// Exports: DemoBossAPI, isDemoMode and isLaunchDemoMode.
// Dependencies: HibossKit BossServing. Not used in normal runs.

import Foundation
import HibossKit

/// Demo fixtures replace every server: set by the `HIBOSS_DEMO=1` launch flag or from onboarding.
var isDemoMode: Bool {
    isLaunchDemoMode || DemoSession.isRuntimeActive
}

/// The development and UI-test demo selected by the `HIBOSS_DEMO=1` launch flag.
var isLaunchDemoMode: Bool {
    ProcessInfo.processInfo.environment["HIBOSS_DEMO"] == "1"
}

/// A static BossServing replaying sample decisions across a few agent sessions.
final class DemoBossAPI: BossServing, RequiredInputServing, SessionStreamServing, AgentsServing,
    @unchecked Sendable {
    var messages: [HistoryMessage]
    var sessionFetchCount = 0
    var sessionNotes: [String: [SessionNote]] = [:]

    init() {
        messages = ProcessInfo.processInfo.environment["HIBOSS_DEMO_TEXT_ASK"] == "1"
            ? [DemoTextAsk.message] : DemoMessageAttachments.queue(
                fallback: DemoOptionMediaFixtures.queue(fallback: DemoFixtures.queue))
        messages = DemoBotChannel.appending(to: DemoMarkdown.queue(fallback: DemoProjectPeers.queue(fallback: messages)))
        if ProcessInfo.processInfo.environment["HIBOSS_DEMO_THREADS"] == "1" {
            messages = DemoThreads.appending(to: messages)
        }
        if ProcessInfo.processInfo.environment["HIBOSS_DEMO_SESSION_READS"] == "1" {
            messages = DemoSessionReads.messages
        }
    }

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
    private static func scheduleRemoteAnswer(on continuation: AsyncThrowingStream<BossEvent, Error>.Continuation) {
        guard let delay = Int(ProcessInfo.processInfo.environment["HIBOSS_DEMO_REMOTE_ANSWER_MS"] ?? ""),
              delay > 0 else { return }
        Task {
            try? await Task.sleep(for: .milliseconds(delay))
            let mac = AnsweringDevice(clientID: "demo-mac", kind: "macos", label: "Mac mini")
            continuation.yield(.resolved(OptionResolution(id: "c5", status: .replied, answer: DemoOptionMedia.fine,
                                                          source: "macos", answeredBy: mac)))
        }
    }

    private let started = Date()

    /// `HIBOSS_DEMO_REFRESH_FAILS=1`: launch-time fetches succeed; any after five seconds fail.
    func fetchHistory() async throws -> [HistoryMessage] {
        if Date().timeIntervalSince(started) > 5 { try await DemoDelay.wait("REFRESH") }
        if ProcessInfo.processInfo.environment["HIBOSS_DEMO_REFRESH_FAILS"] == "1",
           Date().timeIntervalSince(started) > 5 {
            throw DemoConnectionError.failed
        }
        let rawDelay = ProcessInfo.processInfo.environment["HIBOSS_DEMO_HISTORY_DELAY_MS"] ?? "0"
        let delay = UInt64(rawDelay) ?? 0
        if delay > 0 { try await Task.sleep(for: .milliseconds(delay)) }
        return messages.filter { !isHiddenLateDecision($0) }
    }

    /// `HIBOSS_DEMO_LATE_DECISION_MS=<ms>`: the deploy decision (c1) arrives only after that delay.
    private func isHiddenLateDecision(_ message: HistoryMessage) -> Bool {
        guard message.id == "c1", let delay = Self.lateDecisionDelay else { return false }
        return Date().timeIntervalSince(started) * 1000 < Double(delay)
    }

    private static var lateDecisionDelay: Int? {
        Int(ProcessInfo.processInfo.environment["HIBOSS_DEMO_LATE_DECISION_MS"] ?? "").flatMap { $0 > 0 ? $0 : nil }
    }

    func fetchRequiredInputs() async throws -> [HistoryMessage] {
        if Date().timeIntervalSince(started) > 5 { try await DemoDelay.wait("REFRESH") }
        try await DemoDelay.wait("REQUESTS")
        let retired = ProcessInfo.processInfo.environment["HIBOSS_DEMO_RETIRED_ID"] ?? ""
        let retiredIDs = Set(retired.split(separator: ",").map(String.init))
        let keepsGridOpen = ProcessInfo.processInfo.environment["HIBOSS_DEMO_GRID_DEADLINE_SECONDS"]?.isEmpty == false
        return messages.filter {
            !retiredIDs.contains($0.id.rawValue) && !isHiddenLateDecision($0)
                && ($0.isPendingDecision || AttentionModel.needsTextReply($0, now: .now)
                    || (keepsGridOpen && $0.id == "c5" && !$0.hasClosedDecisionStatus))
        }
    }

    func requiredInputStream() async -> AsyncThrowingStream<RequiredInputEvent, Error> {
        try? await DemoDelay.wait("REQUESTS_READY")
        let mode = ProcessInfo.processInfo.environment["HIBOSS_DEMO_REQUESTS_STREAM"]
        let late = messages.first { $0.id == "c1" }
        return AsyncThrowingStream { continuation in
            if mode == "ends" { continuation.finish(); return }
            if mode != "silent" { continuation.yield(.ready) }
            continuation.onTermination = { _ in }
            if let delay = Self.lateDecisionDelay, let late {
                Task {
                    try? await Task.sleep(for: .milliseconds(delay))
                    continuation.yield(.message(late))
                }
            }
        }
    }

    /// `HIBOSS_DEMO_REPLY_DELAY_MS` holds each reply in flight so its disabled state can be seen.
    func reply(to messageID: MessageID, with choice: String) async throws -> ReplyOutcome {
        let delay = Int(ProcessInfo.processInfo.environment["HIBOSS_DEMO_REPLY_DELAY_MS"] ?? "") ?? 0
        if delay > 0 { try await Task.sleep(for: .milliseconds(delay)) }
        if ProcessInfo.processInfo.environment["HIBOSS_DEMO_REPLY_FAILS"] == "1" {
            throw DemoConnectionError.failed
        }
        guard let index = messages.firstIndex(where: { $0.id == messageID }) else {
            return .accepted
        }
        let parent = messages[index]
        messages[index] = DemoFixtures.answered(parent)
        messages.append(DemoFixtures.bossReply(to: parent, choice: choice, source: "ios"))
        return .accepted
    }
}

/// Sample history grouped into three sessions plus a direct message.
enum DemoFixtures {
    static func iso(_ offset: TimeInterval) -> String {
        let stable = ProcessInfo.processInfo.environment["HIBOSS_DEMO_STABLE_DEADLINES"] == "1"
        let reference = stable && offset > 0 ? Date().addingTimeInterval(20 * 60) : Date()
        return reference.addingTimeInterval(offset).ISO8601Format()
    }
    /// `HIBOSS_DEMO_EMPTY=1` drops live decisions so the all-clear strip can be screenshotted.
    static var queue: [HistoryMessage] {
        ProcessInfo.processInfo.environment["HIBOSS_DEMO_EMPTY"] == "1"
            ? messages.filter { !$0.isPendingDecision }
            : messages
    }

    static let messages: [HistoryMessage] = deploy + payments + data + direct
        + [
            bossReply(
                to: data[1], choice: keepKey, source: "api", automatic: true, at: iso(-6_600))
        ]

    // Option labels double as reply bodies, so each is defined once per language.
    private static let ship = demoCopy("Ship", zh: "发布")
    private static let hold = demoCopy("Hold", zh: "暂缓")
    private static let merge = demoCopy("Merge", zh: "合并")
    private static let later = demoCopy("Later", zh: "稍后")
    private static let reject = demoCopy("Reject", zh: "拒绝")
    private static let backoff = demoCopy("Retry with exponential backoff", zh: "指数退避后重试")
    private static let keepKey = demoCopy("Keep current key", zh: "保留当前密钥")

    private static var gridDeadline: String {
        let override = ProcessInfo.processInfo.environment["HIBOSS_DEMO_GRID_DEADLINE_SECONDS"]
        if let seconds = override.flatMap(Double.init) {
            return Date().addingTimeInterval(seconds).ISO8601Format()
        }
        return iso(90)
    }

    private static let deploy: [HistoryMessage] = [
        HistoryMessage(
            id: "c5", body: demoCopy("Which release banner grid should ship — coarse blocks or a fine weave?", zh: "发布横幅该用哪种网格：粗块还是细密编织？"),
            agentName: "worker-design", direction: "agent_to_boss", status: "delivered",
            priority: "critical", channel: "telegram", mode: "blocking", type: "approval_request",
            metadata: MessageMetadata(
                options: DemoOptionMedia.gridOptions,
                optionMedia: DemoOptionMedia.images,
                optionDescriptions: DemoOptionMedia.descriptions,
                defaultOption: DemoOptionMedia.coarse,
                content: demoCopy("Choose the density for the banner layout.", zh: "为横幅布局选择密度。")
            ),
            expiresAt: gridDeadline, createdAt: iso(-60),
            sessionId: "sess-deploy", sessionLabel: "prod-release", sessionBranch: "release/v2.4",
            sessionStatus: "blocked"
        ),
        HistoryMessage(
            id: "c0", body: demoCopy("Ship the changelog to beta testers tonight?", zh: "今晚把更新日志发给测试用户吗？"),
            agentName: "orchestrator-01", direction: "agent_to_boss", status: "replied",
            priority: "high", channel: "discord", mode: "blocking", type: "approval_request",
            metadata: MessageMetadata(options: [ship, hold]),
            expiresAt: nil, createdAt: iso(-120),
            sessionId: "sess-deploy", sessionLabel: "prod-release", sessionBranch: "release/v2.4",
            sessionStatus: "working"
        ),
        HistoryMessage(
            id: "r0", body: ship,
            agentName: "orchestrator-01", direction: "boss_to_agent", status: "sent",
            priority: "normal", channel: "telegram", mode: "async",
            replyTo: "c0",
            metadata: MessageMetadata(options: [], source: "telegram"),
            createdAt: iso(-90),
            targetSessionId: "sess-deploy", sessionLabel: "prod-release", sessionBranch: "release/v2.4",
            sessionStatus: "working"
        ),
        HistoryMessage(
            id: "c4", body: demoCopy("Merge the payments hotfix to main?", zh: "把支付热修复合并到 main 吗？"),
            agentName: "orchestrator-01", direction: "agent_to_boss", status: "replied",
            priority: "high", channel: "discord", mode: "blocking", type: "approval_request",
            metadata: MessageMetadata(options: [merge, hold]),
            createdAt: iso(-90_000),
            sessionId: "sess-deploy", sessionLabel: "prod-release", sessionBranch: "release/v2.4",
            sessionStatus: "working"
        ),
        HistoryMessage(
            id: "r4", body: merge,
            agentName: "orchestrator-01", direction: "boss_to_agent", status: "sent",
            priority: "normal", channel: "api", mode: "async",
            replyTo: "c4",
            metadata: MessageMetadata(options: [], source: "ios"),
            createdAt: iso(-89_900),
            targetSessionId: "sess-deploy", sessionLabel: "prod-release", sessionBranch: "release/v2.4",
            sessionStatus: "working"
        ),
        HistoryMessage(
            id: "c6", body: demoCopy("Page the on-call for the staging 5xx spike?", zh: "预发环境 5xx 激增，要呼叫值班人员吗？"),
            agentName: "orchestrator-01", direction: "agent_to_boss", status: "replied",
            priority: "normal", channel: "api", mode: "blocking", type: "approval_request",
            metadata: MessageMetadata(options: [demoCopy("Page", zh: "呼叫"), later]),
            createdAt: iso(-180_000),
            sessionId: "sess-deploy", sessionLabel: "prod-release", sessionBranch: "release/v2.4",
            sessionStatus: "working"
        ),
        HistoryMessage(
            id: "r5", body: later,
            agentName: "orchestrator-01", direction: "boss_to_agent", status: "sent",
            priority: "normal", channel: "api", mode: "async",
            replyTo: "c6",
            metadata: MessageMetadata(options: [], source: "macos"),
            createdAt: iso(-179_900),
            targetSessionId: "sess-deploy", sessionLabel: "prod-release", sessionBranch: "release/v2.4",
            sessionStatus: "working"
        ),
        HistoryMessage(
            id: "c1",
            body:
                demoCopy(
                    "Production deploy will DROP 3 history tables (orders_2023 +2), irreversible. Run migration?",
                    zh: "生产部署将删除 3 张历史表（orders_2023 等），不可恢复。执行迁移吗？"),
            agentName: "orchestrator-01", direction: "agent_to_boss", status: "delivered",
            priority: "critical", channel: "discord", mode: "blocking", type: "approval_request",
            metadata: MessageMetadata(
                options: [demoCopy("Approve", zh: "批准"), reject], defaultOption: reject,
                content: demoCopy("The migration cannot be undone once it starts.", zh: "迁移一旦开始就无法撤销。")
            ),
            expiresAt: iso(95), createdAt: iso(-40),
            sessionId: "sess-deploy", sessionLabel: "prod-release", sessionBranch: "release/v2.4",
            sessionStatus: "waiting"
        ),
        HistoryMessage(
            id: "h1", body: demoCopy("Deployment to staging complete. All 214 tests green.", zh: "预发环境部署完成，214 项测试全部通过。"),
            agentName: "orchestrator-01", direction: "agent_to_boss", status: "replied",
            priority: "normal", channel: "discord", mode: "async", type: "task_update",
            metadata: MessageMetadata(
                options: [], files: ["server/migrations/003.sql", "cli/src/commands/send.rs"]),
            expiresAt: nil, createdAt: iso(-1800),
            sessionId: "sess-deploy", sessionLabel: "prod-release", sessionBranch: "release/v2.4",
            sessionStatus: "waiting"
        ),
    ]

    private static let payments: [HistoryMessage] = [
        HistoryMessage(
            id: "c2", body: demoCopy("The payment gateway timed out 3× in a row. Pick a retry strategy:", zh: "支付网关连续超时 3 次，请选择重试策略："),
            agentName: "worker-payments", direction: "agent_to_boss", status: "delivered",
            priority: "high", channel: "telegram", mode: "blocking", type: "approval_request",
            metadata: MessageMetadata(options: [
                demoCopy("Retry now (same gateway)", zh: "立即重试（同一网关）"), backoff,
                demoCopy("Fail over to the backup gateway", zh: "切换到备用网关"),
                ], defaultOption: backoff,
                content: demoCopy("The agent is waiting for a retry policy.", zh: "智能体正在等待重试策略。")),
            expiresAt: iso(760), createdAt: iso(-90),
            sessionId: "sess-pay", sessionLabel: "payments-hotfix", sessionBranch: "fix/gateway-retry",
            sessionStatus: "blocked"
        ),
        HistoryMessage(
            id: "h2", body: demoCopy("Reproduced the timeout on the sandbox key — it's gateway-side latency.", zh: "已用沙盒密钥复现超时，是网关侧的延迟。"),
            agentName: "worker-payments", direction: "agent_to_boss", status: "replied",
            priority: "normal", channel: "telegram", mode: "async",
            metadata: nil, expiresAt: nil, createdAt: iso(-600),
            sessionId: "sess-pay", sessionLabel: "payments-hotfix", sessionBranch: "fix/gateway-retry",
            sessionStatus: "blocked"
        ),
    ]

    private static let data: [HistoryMessage] = [
        HistoryMessage(
            id: "c3", body: demoCopy("Need read-only staging DB credentials to continue the export.", zh: "需要预发数据库的只读凭据才能继续导出。"),
            agentName: "worker-data", direction: "agent_to_boss", status: "delivered",
            priority: "normal", channel: "api", mode: "async", type: "steer_command",
            metadata: MessageMetadata(options: [demoCopy("Provide", zh: "提供"), later]),
            expiresAt: nil, createdAt: iso(-300),
            sessionId: "sess-data", sessionLabel: "nightly-export", sessionBranch: "main",
            sessionStatus: "waiting"
        ),
        // Timed out: the server recorded its default as a `system` reply.
        HistoryMessage(
            id: "a1", body: demoCopy("Rotate the export bucket key before tonight's run?", zh: "今晚运行前要轮换导出存储桶的密钥吗？"),
            agentName: "worker-data", direction: "agent_to_boss", status: "replied",
            priority: "normal", channel: "api", mode: "blocking", type: "approval_request",
            metadata: MessageMetadata(options: [demoCopy("Rotate now", zh: "立即轮换"), keepKey], isExpired: true,
                                      defaultOption: keepKey),
            expiresAt: iso(-6_600), createdAt: iso(-7_200),
            sessionId: "sess-data", sessionLabel: "nightly-export", sessionBranch: "main",
            sessionStatus: "waiting"
        ),
    ]

    private static let direct: [HistoryMessage] = [
        HistoryMessage(
            id: "d1", body: demoCopy("Heads up — I paused the backfill until you confirm the credentials above.", zh: "提醒一下：在你确认上面的凭据之前，我已暂停回填。"),
            agentName: "worker-data", direction: "agent_to_boss", status: "delivered",
            priority: "low", channel: "api", mode: "async",
            metadata: nil, expiresAt: nil, createdAt: iso(-120)
        ),
    ]
}
