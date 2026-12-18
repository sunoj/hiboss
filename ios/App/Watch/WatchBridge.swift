// Connects WatchBridgeCore to WatchConnectivity: publishes open decisions as the application
// context and answers the Watch's submit, refresh and message requests, also when a Watch message
// launches the app in the background.
// Exports WatchBridge. Dependencies: WatchConnectivity, HiBossStore, DecisionReplyGate, WatchShared.

import Foundation
import HibossKit
import os
import WatchConnectivity

private let watchLog = Logger(subsystem: "ai.hiboss.app", category: "Watch")

@MainActor
final class WatchBridge: NSObject {
    static let shared = WatchBridge()

    private let core: WatchBridgeCore
    private var lastPublished: WatchSnapshot?
    /// The newest snapshot, kept until the session can carry it.
    private var latest: WatchSnapshot?

    override private init() {
        core = WatchBridgeCore(submit: Self.submit, fetch: Self.fetchOpen, lookup: Self.closure, load: Self.load)
        super.init()
    }

    private static func submit(_ choice: String, to id: MessageID) async -> DecisionSubmission? {
        guard let api = HiBossStore.replyAPI() else { return nil }
        return await DecisionReplyGate.shared.submit(choice, to: id, via: api,
            onAuthorizationFailure: { AccountAuthorization.shared.reject($0) })
    }

    private static func closure(of id: MessageID) async -> WatchClosure? {
        guard let api = HiBossStore.bossAPI(), let detail = try? await api.fetchMessage(id) else { return nil }
        return WatchBridgeCore.closure(detail)
    }

    private static func load(_ id: MessageID) async throws -> HistoryMessage? {
        guard let api = HiBossStore.bossAPI() else { return nil }
        return try await api.fetchMessage(id).message
    }

    private static func fetchOpen() async throws -> [HistoryMessage]? {
        guard let api = HiBossStore.bossAPI() else { return nil }
        return try await api.fetchRequiredInputs()
    }

    /// Called at launch, before any Watch message can be delivered.
    func activate() {
        guard WCSession.isSupported() else { return }
        WCSession.default.delegate = self
        WCSession.default.activate()
    }

    /// Publishes the open decisions whenever the inbox's required inputs change.
    func publish(requiredInputs: [HistoryMessage], connected: Bool) {
        let snapshot = WatchBridgeCore.snapshot(requiredInputs, connected: connected, now: .now)
        latest = snapshot
        guard snapshot.decisions != lastPublished?.decisions || snapshot.connected != lastPublished?.connected
        else { return }
        send(snapshot)
    }

    /// A publish before activation completed was dropped; send the newest one now.
    fileprivate func sessionActivated() {
        if let latest, latest != lastPublished { send(latest) }
    }

    private func send(_ snapshot: WatchSnapshot) {
        let session = WCSession.default
        guard WCSession.isSupported(), session.activationState == .activated,
              session.isPaired, session.isWatchAppInstalled else { return }
        do {
            let data = try WatchWire.encode(snapshot)
            try session.updateApplicationContext([WatchWire.snapshotKey: data])
            lastPublished = snapshot
        } catch {
            watchLog.error("snapshot not published: \(error.localizedDescription)")
        }
    }

    fileprivate func respond(kind: String?, payload: Data?) async -> [String: Any] {
        do {
            switch kind.flatMap(WatchWire.Kind.init(rawValue:)) {
            case .submit:
                let request = try WatchWire.decode(WatchSubmit.self, from: payload ?? Data())
                let outcome = await core.handle(request)
                watchLog.info("watch answer \(request.messageID): \(String(describing: outcome))")
                return [WatchWire.payloadKey: try WatchWire.encode(outcome)]
            case .refresh:
                let snapshot = try await core.refresh()
                send(snapshot)
                return [WatchWire.payloadKey: try WatchWire.encode(snapshot)]
            case .message:
                let request = try WatchWire.decode(WatchMessageRequest.self, from: payload ?? Data())
                guard let message = try await core.message(request) else { return [WatchWire.errorKey: "signed out"] }
                return [WatchWire.payloadKey: try WatchWire.encode(message)]
            case nil:
                return [:]
            }
        } catch {
            watchLog.error("watch \(kind ?? "?") failed: \(error.localizedDescription)")
            return [WatchWire.errorKey: error.localizedDescription]
        }
    }
}

/// Carries WatchConnectivity's reply handler onto the main actor; it is called exactly once.
private struct ReplyHandler: @unchecked Sendable {
    let reply: ([String: Any]) -> Void
}

extension WatchBridge: WCSessionDelegate {
    nonisolated func session(_ session: WCSession, activationDidCompleteWith state: WCSessionActivationState,
                             error: Error?) {
        if let error { watchLog.error("activation failed: \(error.localizedDescription)") }
        Task { @MainActor in self.sessionActivated() }
    }

    nonisolated func sessionDidBecomeInactive(_ session: WCSession) {}

    /// After switching to another Watch, activate again for the new one.
    nonisolated func sessionDidDeactivate(_ session: WCSession) {
        session.activate()
    }

    nonisolated func session(_ session: WCSession, didReceiveMessage message: [String: Any],
                             replyHandler: @escaping ([String: Any]) -> Void) {
        let kind = message[WatchWire.kindKey] as? String
        let payload = message[WatchWire.payloadKey] as? Data
        let handler = ReplyHandler(reply: replyHandler)
        Task { @MainActor in
            handler.reply(await self.respond(kind: kind, payload: payload))
        }
    }
}
