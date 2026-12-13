// HiBoss Pro badge, Stripe checkout trigger, and offline license key activation for macOS About.
// Exports: MacProIconBadge and ProLicenseSection.
// Dependencies: AppKit, SwiftUI, and HibossKit (ProLicenseStore, ProLicenseCatalog).

import AppKit
import HibossKit
import SwiftUI

struct MacProIconBadge: View {
    let isLit: Bool
    var compact = false

    private static let litGradient = LinearGradient(
        colors: [
            Color(red: 0.99, green: 0.74, blue: 0.18),
            Color(red: 0.95, green: 0.45, blue: 0.12),
        ],
        startPoint: .topLeading,
        endPoint: .bottomTrailing
    )

    var body: some View {
        HStack(spacing: compact ? 3 : 4) {
            Image(systemName: "sparkles")
                .font(.system(size: compact ? 9 : 11, weight: .bold))
            Text(verbatim: "PRO")
                .font(.system(size: compact ? 10 : 12, weight: .heavy, design: .rounded))
                .tracking(0.8)
        }
        .foregroundStyle(isLit ? Color.white : Color.secondary.opacity(0.7))
        .padding(.horizontal, compact ? 7 : 10)
        .padding(.vertical, compact ? 3 : 4)
        .background {
            if isLit {
                Capsule().fill(Self.litGradient)
            } else {
                Capsule().fill(Color.secondary.opacity(0.12))
            }
        }
        .overlay {
            Capsule()
                .strokeBorder(
                    isLit ? Color.white.opacity(0.35) : Color.secondary.opacity(0.22),
                    lineWidth: 1
                )
        }
        .shadow(color: isLit ? Color.orange.opacity(0.45) : .clear, radius: compact ? 4 : 8, y: 2)
        .accessibilityLabel(Text(verbatim: isLit ? L("HiBoss Pro active") : L("HiBoss Pro not unlocked")))
    }
}

struct ProLicenseSection: View {
    @ObservedObject var proLicense: ProLicenseStore
    let api: (any ProLicenseServing)?
    @Binding var activationRequest: LicenseActivationRequest?
    var openCheckout: () -> Void = { NSWorkspace.shared.open(ProLicenseCatalog.checkoutURL()) }

    private var canVerify: Bool { ProLicenseCatalog.verifyingPublicKeyData() != nil }
    @State private var isShowingActivation = false
    @State private var keyInput = ""
    @State private var activationError: String?
    @State private var isActivating = false

    var body: some View {
        Section {
            if case let .pro(record) = proLicense.status {
                unlockedContent(record)
            } else {
                upgradeContent
            }
        } header: {
            Text(L("HiBoss Pro"))
        } footer: {
            if let error = proLicense.lastSyncError {
                Text(verbatim: error).foregroundStyle(.secondary)
            }
            if !proLicense.isPro {
                Text(L(
                    "Already purchased on iPhone? Connect both apps to the same HiBoss server to sync automatically."
                ))
                    .foregroundStyle(.secondary)
            }
        }
        .onChange(of: activationRequest?.id, initial: true) { _, id in
            guard id != nil, let request = activationRequest else { return }
            keyInput = request.key
            activationError = nil
            isShowingActivation = true
            activationRequest = nil
        }
        .sheet(isPresented: $isShowingActivation) {
            activationSheet
        }
    }

    @ViewBuilder
    private func unlockedContent(_ record: ProLicenseRecord) -> some View {
        HStack(spacing: 10) {
            MacProIconBadge(isLit: true)
            VStack(alignment: .leading, spacing: 2) {
                Text(L("Lifetime license active")).font(.headline)
                Text(L("Thank you for supporting HiBoss.")).font(.caption).foregroundStyle(.secondary)
            }
        }
        if let date = record.purchasedDate {
            LabeledContent(L("Activated")) {
                Text(date, style: .date).foregroundStyle(.secondary)
            }
        }
    }

    private var upgradeContent: some View {
        VStack(alignment: .leading, spacing: 10) {
            if canVerify {
                offer
            } else {
                Text(verbatim: ProLicenseKeyError.verifyingKeyNotConfigured.localizedDescription)
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
            HStack(spacing: 8) {
                Button(L("Buy Pro License…"), action: openCheckout)
                    .buttonStyle(.borderedProminent)
                    .disabled(!canVerify)
                    .accessibilityIdentifier("about-pro-buy")

                Button(L("Enter License Key…")) {
                    keyInput = ""
                    activationError = nil
                    isShowingActivation = true
                }
                .disabled(!canVerify)
                .accessibilityIdentifier("about-pro-enter-key")

                if api != nil {
                    Button(L("Sync Status")) {
                        Task { await proLicense.sync(api: api) }
                    }
                    .disabled(proLicense.isSyncing)
                }
            }
        }
        .padding(.vertical, 4)
    }

    @ViewBuilder
    private var offer: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(verbatim: ProLicenseCatalog.salePriceUSD)
                .font(.title2.weight(.bold))
            Text(verbatim: ProLicenseCatalog.regularPriceUSD)
                .font(.subheadline)
                .strikethrough()
                .foregroundStyle(.secondary)
            Text(L("Lifetime"))
                .font(.caption)
                .foregroundStyle(.secondary)
            Spacer()
            Text(L("Launch Offer · 50% OFF"))
                .font(.caption.weight(.medium))
                .foregroundStyle(.secondary)
        }

        Text(L(
            "One-time lifetime license that lights up the Pro badge in About on Mac and iPhone. No feature restrictions."
        ))
            .font(.caption)
            .foregroundStyle(.secondary)
    }

    private var activationSheet: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(L("Activate HiBoss Pro")).font(.headline)
            Text(L("Paste the license key from your Stripe checkout confirmation."))
                .font(.caption)
                .foregroundStyle(.secondary)

            TextField(
                L("License key"),
                text: $keyInput,
                prompt: Text(verbatim: "HIBOSS-PRO-…")
            )
            .textFieldStyle(.roundedBorder)
            .font(.system(.body, design: .monospaced))
            .accessibilityIdentifier("about-pro-key-field")

            if let error = activationError {
                Text(verbatim: error)
                    .font(.caption)
                    .foregroundStyle(.red)
            }

            HStack {
                Spacer()
                Button(L("Cancel")) { isShowingActivation = false }
                    .keyboardShortcut(.cancelAction)
                Button(L("Activate")) {
                    Task { await submitKey() }
                }
                .buttonStyle(.borderedProminent)
                .keyboardShortcut(.defaultAction)
                .disabled(keyInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || isActivating)
                .accessibilityIdentifier("about-pro-activate-submit")
            }
        }
        .padding(20)
        .frame(width: 420)
    }

    private func submitKey() async {
        isActivating = true
        activationError = nil
        defer { isActivating = false }
        switch await proLicense.activate(licenseKey: keyInput, api: api) {
        case .success:
            isShowingActivation = false
        case let .failure(error):
            activationError = error.localizedDescription
        }
    }
}
