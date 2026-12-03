// Runs the passive feed and alerts as the server would push: tiers, overrides, quiet hours.
// Exports: MessageNotificationStore with reconnect, deduplication, and authorization state.
// Dependencies: HibossKit BossServing and MessageAlertPolicy, Combine, UserDefaults, the center.

import Combine
import Foundation
import HibossKit

@MainActor
final class MessageNotificationStore: ObservableObject {
    static let enabledKey = "hiboss.notifyAboutMessages"
    /// Statuses that close a decision; OverviewSnapshot's recorded-closed filter lists the same three.
    nonisolated static let closedStatuses: Set<String> = ["replied", "resolved", "expired"]
    @Published private(set) var isEnabled: Bool
    @Published private(set) var authorization: MessageNotificationAuthorization = .unknown
    @Published private(set) var connectionState: ConnectionState = .disconnected
    @Published private(set) var errorMessage: String?
    /// Each agent message the feed delivers for the first time, whether or not it notifies.
    let arrivals = PassthroughSubject<HistoryMessage, Never>()

    var onHistoryChange: ((HistoryMessage) -> Void)?

    private let center: any MessageNotificationCenter
    private let defaults: UserDefaults
    private let reconnectDelay: Duration
    private let preferences: @MainActor () -> BossPreferences
    private let now: () -> Date
    private var seenIDs: Set<MessageID> = []
    /// Decisions this store posted, and those an open-decision snapshot has since listed.
    private var postedDecisions: Set<MessageID> = []
    private var listedDecisions: Set<MessageID> = []
    /// The open decisions of the latest loaded snapshot; nil until one has loaded.
    private var openDecisions: Set<MessageID>?
    private var streamTask: Task<Void, Never>?
    private var authorizationTask: Task<Void, Never>?

    init(
        center: any MessageNotificationCenter,
        defaults: UserDefaults = .standard,
        reconnectDelay: Duration = AppConstants.API.reconnectDelay,
        preferences: @escaping @MainActor () -> BossPreferences = { BossPreferences() },
        now: @escaping () -> Date = Date.init
    ) {
        self.center = center
        self.defaults = defaults
        self.reconnectDelay = reconnectDelay
        self.preferences = preferences
        self.now = now
        isEnabled = defaults.object(forKey: Self.enabledKey) == nil
            ? true : defaults.bool(forKey: Self.enabledKey)
        center.isEnabled = isEnabled
    }

    func setEnabled(_ enabled: Bool) {
        isEnabled = enabled
        center.isEnabled = enabled
        defaults.set(enabled, forKey: Self.enabledKey)
        if enabled { Task { await prepareAuthorization() } }
    }

    func refreshAuthorization() async {
        authorization = await center.authorization()
    }

    func prepareAuthorization() async {
        if let authorizationTask { await authorizationTask.value; return }
        let task = Task {
            await refreshAuthorization()
            guard isEnabled, authorization == .notDetermined else { return }
            do {
                try await center.requestAuthorization()
                errorMessage = nil
            } catch {
                errorMessage = error.localizedDescription
            }
            await refreshAuthorization()
        }
        authorizationTask = task
        await task.value
        authorizationTask = nil
    }

    func connect(api: any BossServing) {
        disconnect()
        connectionState = .connecting
        streamTask = Task { [weak self] in await self?.consumeStreams(from: api) }
    }

    func disconnect() {
        streamTask?.cancel()
        streamTask = nil
        connectionState = .disconnected
    }

    func receive(_ message: HistoryMessage) async {
        guard !Task.isCancelled else { return }
        onHistoryChange?(message)
        guard message.direction == "agent_to_boss",
              seenIDs.insert(message.id).inserted else { return }
        arrivals.send(message)
        guard isEnabled, let alert = alert(for: message) else { return }
        await prepareAuthorization()
        guard !Task.isCancelled, isEnabled,
              authorization == .authorized || authorization == .provisional else { return }
        do {
            try await center.post(MessageNotice(message: message, alert: alert))
            if message.isDecision {
                postedDecisions.insert(message.id)
                // The snapshot may have listed it before the post finished; it will not repeat.
                if openDecisions?.contains(message.id) == true { listedDecisions.insert(message.id) }
            }
            errorMessage = nil
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    /// A decision alerts as the server pushes it (`decisionPushTier`), beside the Island; an
    /// expired one does not. nil means no notification.
    func alert(for message: HistoryMessage) -> MessageAlert? {
        let preferences = preferences()
        guard message.isDecision else {
            return MessageAlertPolicy.messageAlert(priority: message.priority, preferences: preferences, now: now())
        }
        // A decision the feed first sees after it closed (a relaunch, a reconnect) is not news.
        if Self.closedStatuses.contains(message.status) || message.metadata?.isExpired == true { return nil }
        return MessageAlertPolicy.decisionAlert(priority: message.priority, preferences: preferences, now: now())
    }

    /// Withdraws a posted decision's notification once it leaves the open decisions, wherever it
    /// was answered. Only a decision a snapshot has listed can leave: the feed may deliver a new
    /// one before the snapshot that lists it.
    func settle(openDecisions: Set<MessageID>) {
        self.openDecisions = openDecisions
        listedDecisions.formUnion(postedDecisions.intersection(openDecisions))
        let settled = listedDecisions.subtracting(openDecisions)
        guard !settled.isEmpty else { return }
        listedDecisions.subtract(settled)
        postedDecisions.subtract(settled)
        center.remove(Array(settled))
    }

    private func consumeStreams(from api: any BossServing) async {
        while !Task.isCancelled {
            connectionState = .connecting
            let stream = await api.feedStream()
            guard !Task.isCancelled else { return }
            connectionState = .connected
            do {
                for try await message in stream { await receive(message) }
            } catch where !Task.isCancelled {
                connectionState = .failed(error.localizedDescription)
            } catch {
                return
            }
            guard !Task.isCancelled else { return }
            try? await Task<Never, Never>.sleep(for: reconnectDelay)
        }
    }
}
