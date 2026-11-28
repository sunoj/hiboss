// Phone pairing presentation and its lifetime within ConnectView.
// Uses the existing redemption and notification registration paths.

import HibossKit
import SwiftUI

extension ConnectView {
    var pairingContent: some View {
        VStack(alignment: .leading, spacing: Space.s) {
            if let error, let pairingPayload {
                Image(systemName: "exclamationmark.triangle.fill")
                    .font(.title2).foregroundStyle(Theme.warn)
                Text("Couldn’t pair").font(.hbH2)
                errorMessage(error)
                Spacer(minLength: Space.xl)
                Text("Create a new code on the other device using Pair another device.")
                    .font(.hbSmall).foregroundStyle(Theme.ink2)
                Text(verbatim: pairingPayload.code)
                    .font(.hbMono)
                    .textSelection(.enabled)
                    .hbCard(padding: Space.s)
                Button("Try again") { pair(pairingPayload) }
                    .buttonStyle(FirstRunActionStyle())
                Button("Scan a new code") {
                    self.pairingPayload = nil
                    self.error = nil
                    showingScanner = true
                }
                .frame(maxWidth: .infinity, minHeight: ControlMetric.minTap)
                Button("Enter the code") {
                    codePrefill = pairingPayload
                    self.pairingPayload = nil
                    self.error = nil
                    showingCodeEntry = true
                }
                .frame(maxWidth: .infinity, minHeight: ControlMetric.minTap)
            } else {
                DelayedProgressView(tint: Theme.ink2)
                Text("Pairing this iPhone…").font(.hbH2)
                    .accessibilityIdentifier("connect-pairing-pending")
                Text("Redeeming the pairing code with your HiBoss server.")
                    .font(.hbSmall).foregroundStyle(Theme.ink2)
                Spacer(minLength: Space.xl)
                if pairingTask != nil {
                    Button("Cancel pairing", action: cancelPairing)
                        .frame(maxWidth: .infinity, minHeight: ControlMetric.minTap)
                        .buttonStyle(.bordered)
                        .buttonBorderShape(.capsule)
                        .accessibilityIdentifier("connect-cancel-pairing")
                }
            }
        }
    }

    var pairedContent: some View {
        VStack(alignment: .leading, spacing: Space.s) {
            Image(systemName: "checkmark.circle.fill")
                .font(.title2).foregroundStyle(Theme.positive)
            Text("Paired").font(.hbH2)
                .accessibilityIdentifier("connect-pairing-complete")
            Text("This iPhone is connected and signs its replies with its own key.")
                .font(.hbSmall).foregroundStyle(Theme.ink2)
            Spacer(minLength: Space.xl)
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
        guard !connecting else { return }
        focus = nil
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
                cancelPairing()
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

    private func cancelPairing() {
        guard let pairingTask else { return }
        pairingTask.cancel()
        self.pairingTask = nil
        pairingPayload = nil
        connecting = false
        onPairingChanged(false)
        openPendingLink()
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
