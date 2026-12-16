// The live boss stream: connection state, reconnect backoff and event delivery.
// Exports: InboxStore.consume, which keeps a failure shown until a reconnect proves itself.
// Dependencies: HibossKit BossServing and HibossAPIError.

import Foundation
import HibossKit

extension InboxStore {
    func consume(_ api: any BossServing) async {
        var failures = 0
        while !Task.isCancelled {
            let activation = messageStreamActivation
            // Obtaining a stream proves nothing: after a failure, a reconnect counts only
            // once its stream delivers an event or outlives one reconnect delay.
            var retrying = false
            if case .failed = connectionState { retrying = true }
            else if connectionState != .connected { connectionState = .connecting }
            let stream = await api.messageStream()
            guard !Task.isCancelled else { return }
            let accepted = retrying ? acceptStream() : nil
            if !retrying { connectionState = .connected }
            agentAvatars.refresh()
            channelAlerts.refresh()
            do {
                for try await event in stream {
                    if connectionState != .connected { connectionState = .connected }
                    handle(event)
                }
            } catch {
                accepted?.cancel()
                guard !Task.isCancelled else { return }
                if (error as? HibossAPIError)?.isAuthFailure == true {
                    // A rejected token won't fix itself — stop reconnecting and
                    // surface it instead of retrying forever every few seconds.
                    rejectAuthorization(error)
                    return
                }
                if connectionState == .connected { failures = 0 }
                connectionState = .failed(error.localizedDescription)
                failures += 1
                // Capped exponential backoff so a persistent outage doesn't hammer
                // the server / drain the battery at a fixed cadence.
                let backoff = min(reconnectDelay * (1 << min(failures, 5)), .seconds(60))
                await waitToReconnect(for: backoff, since: activation)
                continue
            }
            accepted?.cancel()
            guard !Task.isCancelled else { return }
            // A clean server rotation stays connected without backing off.
            failures = 0
            connectionState = .connected
            try? await Task<Never, Never>.sleep(for: reconnectDelay)
        }
    }

    private func waitToReconnect(for delay: Duration, since activation: Int) async {
        guard activation == messageStreamActivation, !Task.isCancelled else { return }
        let wait = Task<Void, Never> { try? await Task.sleep(for: delay) }
        messageReconnectWait = wait
        await withTaskCancellationHandler {
            await wait.value
        } onCancel: { wait.cancel() }
        if !Task.isCancelled { messageReconnectWait = nil }
    }

    private func acceptStream() -> Task<Void, Never> {
        Task { [weak self, reconnectDelay] in
            try? await Task<Never, Never>.sleep(for: reconnectDelay)
            guard !Task.isCancelled else { return }
            self?.connectionState = .connected
        }
    }
}
