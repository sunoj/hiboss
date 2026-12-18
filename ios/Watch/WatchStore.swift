// The Watch app's view of open decisions, its answers and the messages it opened, over
// WatchConnectivity to the iPhone. Exports WatchStore and MessageLoad. Dependencies: WatchConnectivity, Observation, WatchShared wire types.

import Foundation
import Observation
import WatchConnectivity

@MainActor
@Observable
final class WatchStore: NSObject {
    private(set) var snapshot: WatchSnapshot?
    private(set) var reachable = false
    /// The session finished activating; until then reachability is not known.
    private(set) var activated = false
    private(set) var refreshing = false
    private(set) var answers: [String: WatchAnswer] = [:]
    /// The time of the last answer this Watch sent, for the empty queue.
    private(set) var lastAnswered: Date?
    /// Messages opened from a notification or a Live Activity, by id.
    private(set) var messages: [String: WatchMessage] = [:]
    private(set) var messageLoads: [String: MessageLoad] = [:]
    /// One request per decision and choice, so a retry is answered once by the iPhone.
    @ObservationIgnored private var requests: [String: String] = [:]

    var decisions: [WatchDecision] { snapshot?.decisions ?? [] }

    func activate() {
        if WatchDemo.isActive {
            snapshot = WatchDemo.snapshot()
            reachable = ProcessInfo.processInfo.environment["HIBOSS_WATCH_DEMO_UNREACHABLE"] != "1"
            if let choice = WatchDemo.answer, let id = ProcessInfo.processInfo.environment["HIBOSS_WATCH_DEMO_OPEN"],
               let decision = decision(id) {
                answerInDemo(choice, to: decision)
            }
            if let message = WatchDemo.message { messages[message.id] = message }
            return
        }
        guard WCSession.isSupported() else { return }
        WCSession.default.delegate = self
        WCSession.default.activate()
    }

    func decision(_ id: String) -> WatchDecision? { decisions.first { $0.id == id } }

    /// Asks the iPhone for the open decisions; it also wakes an iPhone app that is not running.
    func refresh() {
        guard WCSession.default.activationState == .activated, WCSession.default.isReachable,
              !refreshing else { return }
        refreshing = true
        send([WatchWire.kindKey: WatchWire.Kind.refresh.rawValue]) { [weak self] result in
            self?.refreshing = false
            guard case let .replied(reply) = result, let data = reply[WatchWire.payloadKey] as? Data,
                  let snapshot = try? WatchWire.decode(WatchSnapshot.self, from: data) else { return }
            self?.apply(snapshot)
        }
    }

    /// Shows a tapped notification's text at once, loads the message again and checks whether it
    /// is an open decision. A complete copy is never replaced by a partial seed.
    func open(_ opening: WatchOpening) {
        if let seed = opening.seed, seed.complete || messages[seed.id]?.complete != true {
            messages[seed.id] = seed
        }
        if messageLoads[opening.messageID] != .loading { messageLoads[opening.messageID] = nil }
        refresh()
    }

    /// Asks the iPhone for the whole message; a failure is retried on the next call. Before the
    /// session is active nothing is decided yet: the call made when it is reachable loads it.
    func loadMessage(_ id: String) {
        guard !WatchDemo.isActive, messageLoads[id] != .loading, messageLoads[id] != .loaded,
              WCSession.default.activationState == .activated else { return }
        guard WCSession.default.isReachable,
              let payload = try? WatchWire.encode(WatchMessageRequest(messageID: id)) else {
            messageLoads[id] = .failed
            return
        }
        messageLoads[id] = .loading
        send([WatchWire.kindKey: WatchWire.Kind.message.rawValue, WatchWire.payloadKey: payload]) { [weak self] result in
            guard case let .replied(reply) = result, let data = reply[WatchWire.payloadKey] as? Data,
                  let message = try? WatchWire.decode(WatchMessage.self, from: data) else {
                self?.messageLoads[id] = .failed
                return
            }
            self?.messages[id] = message
            self?.messageLoads[id] = .loaded
        }
    }

    /// Hands one confirmed answer to the iPhone. Nothing is queued: an unreachable iPhone fails now.
    func answer(_ choice: String, to decision: WatchDecision) {
        guard answers[decision.id]?.isSending != true else { return }
        if WatchDemo.isActive { return answerInDemo(choice, to: decision) }
        guard WCSession.default.activationState == .activated, WCSession.default.isReachable else {
            answers[decision.id] = .failed(choice, reason: .unreachable)
            return
        }
        let key = decision.id + "\u{1F}" + choice
        let requestID = requests[key] ?? UUID().uuidString
        requests[key] = requestID
        let request = WatchSubmit(requestID: requestID, messageID: decision.id, choice: choice)
        guard let payload = try? WatchWire.encode(request) else { return }
        answers[decision.id] = .sending(choice, since: .now)
        send([WatchWire.kindKey: WatchWire.Kind.submit.rawValue, WatchWire.payloadKey: payload]) { [weak self] result in
            self?.settle(choice, for: decision.id, result: result)
        }
    }

    private func answerInDemo(_ choice: String, to decision: WatchDecision) {
        guard reachable else {
            answers[decision.id] = .failed(choice, reason: .unreachable)
            return
        }
        answers[decision.id] = .sending(choice, since: .now)
        Task {
            try? await Task.sleep(for: .seconds(1.5))
            guard let sent = try? WatchWire.encode(WatchOutcome.sent) else { return }
            settle(choice, for: decision.id, result: .replied([WatchWire.payloadKey: sent]))
        }
    }

    func dismissAnswer(for id: String) {
        answers[id] = nil
    }

    private func settle(_ choice: String, for id: String, result: Delivery) {
        let outcome: WatchOutcome
        switch result {
        case .undelivered:
            answers[id] = .failed(choice, reason: .unreachable)
            return
        case .unknown:
            answers[id] = .unconfirmed(choice)
            return
        case let .replied(reply):
            if let data = reply[WatchWire.payloadKey] as? Data,
               let decoded = try? WatchWire.decode(WatchOutcome.self, from: data) {
                outcome = decoded
            } else if let error = reply[WatchWire.errorKey] as? String {
                outcome = .failed(error)
            } else {
                answers[id] = .unconfirmed(choice)
                return
            }
        }
        answers[id] = WatchAnswer.settled(choice, by: outcome, at: .now)
        switch outcome {
        case .sent:
            lastAnswered = .now
            refresh()
        case .closed: refresh()
        case .busy, .signedOut, .failed, .unconfirmed: break
        }
    }

    private func apply(_ next: WatchSnapshot) {
        guard next.generatedAt >= snapshot?.generatedAt ?? .distantPast else { return }
        snapshot = next
    }

    /// Sends one message; `done` learns whether the iPhone replied, never got it, or may have.
    /// WatchConnectivity calls both handlers on its own queue. Written here without `@Sendable`
    /// they would be main-actor closures, and Swift 6's isolation check stops the app on the first
    /// reply.
    private func send(_ message: [String: Any], done: @escaping @MainActor (Delivery) -> Void) {
        let completion = Completion(done: done)
        WCSession.default.sendMessage(message, replyHandler: { @Sendable reply in
            let payload = Reply(values: reply)
            Task { @MainActor in completion.done(.replied(payload.values)) }
        }, errorHandler: { @Sendable error in
            let delivery = Delivery(error)
            Task { @MainActor in completion.done(delivery) }
        })
    }
}

enum MessageLoad: Equatable {
    case loading, loaded, failed
}

/// What became of one message to the iPhone.
private enum Delivery: @unchecked Sendable {
    case replied([String: Any])
    /// It never reached the iPhone app.
    case undelivered
    /// It may have reached the iPhone app, which then did not reply in time.
    case unknown

    init(_ error: Error) {
        switch (error as? WCError)?.code {
        case .notReachable?, .deliveryFailed?, .sessionNotActivated?, .sessionInactive?,
             .companionAppNotInstalled?, .watchAppNotInstalled?, .deviceNotPaired?, .sessionNotSupported?:
            self = .undelivered
        default:
            self = .unknown
        }
    }
}

/// WatchConnectivity's handlers run off the main actor; these carry their values across once.
private struct Completion: @unchecked Sendable {
    let done: @MainActor (Delivery) -> Void
}

private struct Reply: @unchecked Sendable {
    let values: [String: Any]
}

extension WatchStore: WCSessionDelegate {
    nonisolated func session(_ session: WCSession, activationDidCompleteWith state: WCSessionActivationState,
                             error: Error?) {
        let context = Reply(values: session.receivedApplicationContext)
        let reachable = session.isReachable
        Task { @MainActor in
            self.receive(context.values)
            self.reachable = reachable
            self.activated = true
            self.refresh()
        }
    }

    nonisolated func sessionReachabilityDidChange(_ session: WCSession) {
        let reachable = session.isReachable
        Task { @MainActor in
            self.reachable = reachable
            if reachable { self.refresh() }
        }
    }

    nonisolated func session(_ session: WCSession, didReceiveApplicationContext context: [String: Any]) {
        let values = Reply(values: context)
        Task { @MainActor in self.receive(values.values) }
    }

    private func receive(_ context: [String: Any]) {
        guard let data = context[WatchWire.snapshotKey] as? Data,
              let snapshot = try? WatchWire.decode(WatchSnapshot.self, from: data) else { return }
        apply(snapshot)
    }
}
