// The Watch bridge's decisions without WatchConnectivity: snapshots of open decisions, answers
// submitted once per Watch request, and single messages the Watch opens.
// Exports WatchBridgeCore. Dependencies: HibossKit, DecisionReplyGate's DecisionSubmission,
// DecisionActivityManager ranking, MessageDisplay, WatchShared wire types.

import Foundation
import HibossKit

@MainActor
final class WatchBridgeCore {
    /// Sends one answer; nil when the iPhone has no connected account.
    typealias Submit = @MainActor (_ choice: String, _ id: MessageID) async -> DecisionSubmission?
    /// Loads the open decisions; nil when the iPhone has no connected account.
    typealias Fetch = @MainActor () async throws -> [HistoryMessage]?
    /// Who answered a decision that was already closed; nil when that cannot be loaded.
    typealias Lookup = @MainActor (_ id: MessageID) async -> WatchClosure?
    /// Loads one message; nil when the iPhone has no connected account.
    typealias Load = @MainActor (_ id: MessageID) async throws -> HistoryMessage?

    static let rememberedRequests = 64

    private let submitAnswer: Submit
    private let fetchOpen: Fetch
    private let lookUp: Lookup
    private let load: Load
    private var outcomes: [String: WatchOutcome] = [:]
    private var remembered: [String] = []
    private var inFlight: [String: Task<WatchOutcome, Never>] = [:]

    init(submit: @escaping Submit, fetch: @escaping Fetch, lookup: @escaping Lookup = { _ in nil },
         load: @escaping Load = { _ in nil }) {
        submitAnswer = submit
        fetchOpen = fetch
        lookUp = lookup
        self.load = load
    }

    /// Answers a Watch request once. A repeat while it runs waits for the same answer; a repeat
    /// after it was sent or found closed gets that outcome again. A failure is not remembered,
    /// so the Watch's retry with the same request sends again.
    func handle(_ request: WatchSubmit) async -> WatchOutcome {
        if let outcome = outcomes[request.requestID] { return outcome }
        if let running = inFlight[request.requestID] { return await running.value }
        let task = Task { @MainActor in await self.submit(request) }
        inFlight[request.requestID] = task
        let outcome = await task.value
        inFlight[request.requestID] = nil
        switch outcome {
        case .sent, .closed: remember(outcome, for: request.requestID)
        case .busy, .signedOut, .failed, .unconfirmed: break
        }
        return outcome
    }

    private func submit(_ request: WatchSubmit) async -> WatchOutcome {
        let id = MessageID(rawValue: request.messageID)
        let outcome = Self.outcome(await submitAnswer(request.choice, id))
        guard outcome == .closed(nil) else { return outcome }
        return .closed(await lookUp(id))
    }

    /// A fresh snapshot for a Watch that asked; a failed load reports what the error says.
    func refresh(now: Date = .now) async throws -> WatchSnapshot {
        guard let open = try await fetchOpen() else { return Self.snapshot([], connected: false, now: now) }
        return Self.snapshot(open, connected: true, now: now)
    }

    /// One message for a Watch that opened it; nil when the iPhone has no connected account.
    func message(_ request: WatchMessageRequest) async throws -> WatchMessage? {
        try await load(MessageID(rawValue: request.messageID)).map(Self.message)
    }

    static func outcome(_ submission: DecisionSubmission?) -> WatchOutcome {
        switch submission {
        case nil: .signedOut
        case .accepted, .acceptedOn: .sent
        case .alreadyResolved: .closed(nil)
        case .busy: .busy
        case let .failed(reason): .failed(reason)
        case .unconfirmed: .unconfirmed
        }
    }

    /// The decisions in the iPhone's Home order, from the server's required inputs only.
    static func snapshot(_ requiredInputs: [HistoryMessage], connected: Bool, now: Date) -> WatchSnapshot {
        let decisions = DecisionActivityManager.rankedMessages(from: requiredInputs, now: now)
            .prefix(WatchWire.decisionLimit).map(decision)
        return WatchSnapshot(decisions: decisions, generatedAt: now, connected: connected)
    }

    static func decision(_ message: HistoryMessage) -> WatchDecision {
        let kind: WatchDecision.Kind = !message.options.isEmpty ? .choice
            : message.metadata?.form != nil ? .form : .text
        return WatchDecision(
            id: message.id.rawValue, title: message.body,
            excerpt: WatchWire.clip(message.plainContent, to: WatchWire.excerptLimit),
            options: message.options, defaultOption: message.defaultOption,
            deadline: message.expirationDate, urgent: message.priorityValue.rank >= MessagePriority.high.rank,
            origin: origin(message), kind: kind)
    }

    static func message(_ message: HistoryMessage) -> WatchMessage {
        WatchMessage(id: message.id.rawValue, title: message.body,
                     content: WatchWire.clip(message.plainContent, to: WatchWire.contentLimit),
                     origin: origin(message), sentAt: ISODate.parse(message.createdAt), complete: true)
    }

    private static func origin(_ message: HistoryMessage) -> String {
        [message.displayName, message.project].compactMap { $0 }.joined(separator: " · ")
    }

    /// The answer a closed decision's detail records: the last boss reply, and the device or
    /// automatic default it came from.
    static func closure(_ detail: MessageDetail) -> WatchClosure {
        let reply = detail.replies.last { $0.direction == "boss_to_agent" }
        let metadata = reply?.metadata ?? detail.message.metadata
        return WatchClosure(answer: reply?.body, device: metadata?.sourceLabel,
                            automatic: metadata?.isAutoDefault ?? false)
    }

    private func remember(_ outcome: WatchOutcome, for requestID: String) {
        outcomes[requestID] = outcome
        remembered.append(requestID)
        if remembered.count > Self.rememberedRequests {
            outcomes[remembered.removeFirst()] = nil
        }
    }
}
