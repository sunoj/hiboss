// Installed app identity in a native Settings detail Form, with HiBoss Pro badge & StoreKit purchase.
// Exports: SettingsAboutView. Reads version and build from the app bundle.
// Dependencies: SwiftUI, Foundation Bundle, HibossKit (ProLicenseStore), and ProPurchaseManager.

import HibossKit
import SwiftUI

struct SettingsAboutView: View {
    let serverAddress: String
    @ObservedObject var proLicense: ProLicenseStore
    @ObservedObject var proPurchase: ProPurchaseManager
    var api: (any ProLicenseServing)?
    var showsBack = true

    var body: some View {
        Form {
            headerSection
            proSection
            versionSection
            Section {
                NavigationLink("Display facts") { DisplayFactsView().settingsPage() }
                    .accessibilityIdentifier("about-display-facts")
            }
        }
        .formStyle(.grouped)
        .navigationTitle("About")
        .settingsPage(showsBack: showsBack)
        .task {
            if !isDemoMode {
                await proPurchase.loadProduct()
                await proLicense.sync(api: api)
            }
        }
    }

    private var headerSection: some View {
        Section {
            VStack(spacing: Space.xs) {
                ZStack {
                    if proLicense.isPro {
                        Circle()
                            .fill(Color.orange.opacity(0.18))
                            .frame(width: 72, height: 72)
                            .blur(radius: 6)
                    }
                    HiBossBrandIcon(size: 56)
                }
                HStack(spacing: Space.xs) {
                    Text(verbatim: "HiBoss").font(.headline)
                    ProIconBadge(isLit: proLicense.isPro)
                        .accessibilityIdentifier("about-pro-badge")
                }
            }
            .animation(.spring(response: 0.4, dampingFraction: 0.75), value: proLicense.isPro)
            .frame(maxWidth: .infinity)
            .listRowBackground(Color.clear)
        }
    }

    @ViewBuilder
    private var proSection: some View {
        if case let .pro(record) = proLicense.status {
            Section("HiBoss Pro") {
                HStack(spacing: Space.s) {
                    ProIconBadge(isLit: true)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Lifetime license active").font(.subheadline.weight(.semibold))
                        Text("Thank you for supporting HiBoss.")
                            .font(.caption)
                            .foregroundStyle(Theme.ink2)
                    }
                }
                if let date = record.purchasedDate {
                    LabeledContent("Activated") {
                        Text(date, style: .date).foregroundStyle(Theme.ink2)
                    }
                }
            }
        } else {
            Section {
                VStack(alignment: .leading, spacing: Space.s) {
                    HStack(spacing: Space.xs) {
                        ProIconBadge(isLit: false, compact: true)
                        Text("HiBoss Pro").font(.headline)
                        Spacer()
                        Text("Launch Offer · 50% OFF")
                            .font(.caption2.weight(.bold))
                            .foregroundStyle(Color.orange)
                            .padding(.horizontal, 7)
                            .padding(.vertical, 3)
                            .background(Color.orange.opacity(0.14), in: Capsule())
                    }

                    HStack(alignment: .firstTextBaseline, spacing: Space.xs) {
                        Text(verbatim: proPurchase.displayPrice)
                            .font(.title2.weight(.bold))
                        Text(verbatim: ProLicenseCatalog.regularPriceUSD)
                            .font(.subheadline)
                            .strikethrough()
                            .foregroundStyle(Theme.ink2)
                        Text("Lifetime")
                            .font(.caption)
                            .foregroundStyle(Theme.ink2)
                    }

                    Text("One-time lifetime license that lights up the Pro badge in About on iPhone and Mac. No feature restrictions.")
                        .font(.footnote)
                        .foregroundStyle(Theme.ink2)

                    Button {
                        Task { await proPurchase.purchase() }
                    } label: {
                        HStack {
                            Spacer()
                            if proPurchase.isPurchasing {
                                ProgressView()
                            } else {
                                Text("Unlock Pro")
                                    .font(.subheadline.weight(.semibold))
                            }
                            Spacer()
                        }
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(.orange)
                    .disabled(proPurchase.isPurchasing || proPurchase.isRestoring || isDemoMode)
                    .accessibilityIdentifier("about-pro-buy")

                    if let error = proPurchase.errorMessage {
                        Text(verbatim: error)
                            .font(.caption)
                            .foregroundStyle(Theme.negative)
                    } else if let notice = proPurchase.statusNotice {
                        Text(verbatim: notice)
                            .font(.caption)
                            .foregroundStyle(Theme.ink2)
                    }
                }
                .padding(.vertical, Space.xxs)

                Button {
                    Task { await proPurchase.restore() }
                } label: {
                    HStack {
                        Text("Restore Purchases")
                        Spacer()
                        if proPurchase.isRestoring {
                            ProgressView()
                        }
                    }
                }
                .disabled(proPurchase.isPurchasing || proPurchase.isRestoring || isDemoMode)
                .accessibilityIdentifier("about-pro-restore")
            } header: {
                Text("HiBoss Pro")
            }
        }
    }

    private var versionSection: some View {
        Section {
            LabeledContent("Version", value: Bundle.main.object(
                forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "—")
            LabeledContent("Build", value: Bundle.main.object(
                forInfoDictionaryKey: "CFBundleVersion") as? String ?? "—")
            LabeledContent("Server") { Text(verbatim: serverAddress) }
        }
    }
}
