// Phone pairing presentation and its lifetime within ConnectView.
// Uses the existing redemption and notification registration paths.

import HibossKit
import SwiftUI

extension ConnectView {
    var pairingContent: some View {
        Group {
            if let error = onboarding.error, let pairingPayload = onboarding.pairingPayload {
                failedPairing(error, payload: pairingPayload)
            } else {
                pendingPairing
            }
        }
    }

    private func failedPairing(_ error: String, payload pairingPayload: PairingPayload) -> some View {
        PairingStep {
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.title2).foregroundStyle(Theme.warn)
            Text("Couldn’t pair").font(.hbH2)
            errorMessage(error)
        } actions: {
            Text("Create a new code on the other device using Pair another device.")
                .font(.hbSmall).foregroundStyle(Theme.ink2)
            Text(verbatim: pairingPayload.code)
                .font(.hbMono)
                .textSelection(.enabled)
                .hbCard(padding: Space.s)
            Button("Try again") { pair(pairingPayload) }
                .buttonStyle(FirstRunActionStyle())
            Button("Scan a new code") {
                onboarding.pairingPayload = nil
                onboarding.error = nil
                showingScanner = true
            }
            .frame(maxWidth: .infinity, minHeight: ControlMetric.minTap)
            Button("Enter the code") {
                codePrefill = pairingPayload
                onboarding.pairingPayload = nil
                onboarding.error = nil
                showingCodeEntry = true
            }
            .frame(maxWidth: .infinity, minHeight: ControlMetric.minTap)
        }
    }

    private var pendingPairing: some View {
        PairingStep {
            DelayedProgressView(tint: Theme.ink2)
            Text("Pairing this iPhone…").font(.hbH2)
                .accessibilityIdentifier("connect-pairing-pending")
            Text("Redeeming the pairing code with your HiBoss server.")
                .font(.hbSmall).foregroundStyle(Theme.ink2)
        } actions: {
            if onboarding.canCancelPairing {
                Button("Cancel pairing", action: cancelPairing)
                    .frame(maxWidth: .infinity, minHeight: ControlMetric.minTap)
                    .buttonStyle(.bordered)
                    .buttonBorderShape(.capsule)
                    .accessibilityIdentifier("connect-cancel-pairing")
            }
        }
    }

    var pairedContent: some View {
        PairingStep {
            Image(systemName: "checkmark.circle.fill")
                .font(.title2).foregroundStyle(Theme.positive)
            Text("Paired").font(.hbH2)
                .accessibilityIdentifier("connect-pairing-complete")
            Text("This iPhone is connected and signs its replies with its own key.")
                .font(.hbSmall).foregroundStyle(Theme.ink2)
        } actions: {
            VStack(spacing: Space.xs) {
                LabeledContent("Server") { Text(verbatim: connection.serverAddress) }
                if let signer = connection.messageSigner {
                    Divider()
                    LabeledContent("Signing key") { Text(verbatim: signer.fingerprint).font(.hbMono) }
                }
            }
            .hbCard()
            Button("Continue", action: continueAfterPairing)
                .buttonStyle(FirstRunActionStyle())
                .disabled(checksNotifications)
        }
    }

    func pair(_ payload: PairingPayload) {
        guard !onboarding.connecting else { return }
        focus = nil
        onboarding.pair(payload, using: connection, onPairingChanged: onPairingChanged,
                        onCancel: openPendingLink)
    }

    private func cancelPairing() {
        if onboarding.cancelPairing(onPairingChanged: onPairingChanged) {
            openPendingLink()
        }
    }

    private func continueAfterPairing() {
        checksNotifications = true
        Task {
            let needsPermission = await FirstRunNotificationPermission.shouldShowContext()
            checksNotifications = false
            if needsPermission {
                showsNotificationContext = true
            } else {
                finishPairing()
            }
        }
    }

    func finishPairing() {
        onPairingChanged(false)
    }
}

// Owns onboarding state shared by the manual form and pairing progress screen.
@MainActor
final class ConnectOnboardingState: ObservableObject {
    @Published var connecting = false
    @Published var error: String?
    @Published var pairingPayload: PairingPayload?
    @Published private(set) var paired = false
    @Published private(set) var showsBossToken = false
    @Published private var pairingTask: Task<Void, Never>?

    var canCancelPairing: Bool { pairingTask != nil }

    func showBossToken() {
        error = nil
        showsBossToken = true
    }

    func hideBossToken() {
        error = nil
        showsBossToken = false
    }

    func pair(
        _ payload: PairingPayload,
        using connection: ConnectionStore,
        onPairingChanged: @escaping (Bool) -> Void = { _ in },
        onCancel: @escaping () -> Void = {}
    ) {
        guard !connecting else { return }
        error = nil
        connecting = true
        pairingPayload = payload
        onPairingChanged(true)
        pairingTask = Task {
            do {
                try await DemoDelay.wait("CONNECT")
                try Task.checkCancellation()
            } catch { return }
            guard !isDemoMode || DemoPairingRedemption.isEnabled else {
                if cancelPairing(onPairingChanged: onPairingChanged) { onCancel() }
                return
            }
            // Discard the cancellation handle before handing the code to the redeemer.
            pairingTask = nil
            let result = await connection.pair(payload: payload, deviceLabel: DeviceLabel.current())
            connecting = false
            switch result {
            case .success:
                paired = true
            case let .failure(failure):
                error = ServerAddressPolicy.describe(failure)
                onPairingChanged(false)
            }
        }
    }

    @discardableResult
    func cancelPairing(onPairingChanged: (Bool) -> Void = { _ in }) -> Bool {
        guard let pairingTask else { return false }
        pairingTask.cancel()
        self.pairingTask = nil
        pairingPayload = nil
        connecting = false
        onPairingChanged(false)
        return true
    }
}
