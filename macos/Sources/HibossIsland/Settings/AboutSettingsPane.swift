// About pane for app version, HiBoss Pro badge, software updates, project links, and acknowledgements.
// Exports: AboutSettingsPane.
// Dependencies: SwiftUI, HibossKit (UpdaterState, ProLicenseStore), Bundle metadata, Acknowledgements.

import HibossKit
import SwiftUI

struct AboutSettingsPane: View {
    static let projectURL = URL(string: "https://hiboss.org")
    @ObservedObject var updater: UpdaterState
    @ObservedObject var proLicense: ProLicenseStore
    var api: (any ProLicenseServing)?
    @Binding var activationRequest: LicenseActivationRequest?
    @State var isLicenseExpanded = false

    init(
        updater: UpdaterState,
        proLicense: ProLicenseStore = ProLicenseStore(),
        api: (any ProLicenseServing)? = nil,
        activationRequest: Binding<LicenseActivationRequest?> = .constant(nil)
    ) {
        self.updater = updater
        self.proLicense = proLicense
        self.api = api
        _activationRequest = activationRequest
    }

    var body: some View {
        Form {
            Section {
                HStack(spacing: 14) {
                    Image(nsImage: NSApp.applicationIconImage)
                        .resizable()
                        .frame(width: 52, height: 52)
                    VStack(alignment: .leading, spacing: 4) {
                        Text(L("HiBoss Island")).font(.title3.weight(.semibold))
                        Text(verbatim: versionLabel).font(.callout).foregroundStyle(.secondary)
                    }
                    Spacer()
                    MacProIconBadge(isLit: proLicense.isPro)
                        .accessibilityIdentifier("about-pro-badge")
                }
                LabeledContent(L("Project")) {
                    if let url = Self.projectURL {
                        Link(destination: url) { Text(verbatim: url.host() ?? "") }
                    }
                }
            }

            ProLicenseSection(
                proLicense: proLicense,
                api: api,
                activationRequest: $activationRequest
            )

            updates

            acknowledgements
        }
        .formStyle(.grouped)
        .task {
            await proLicense.sync(api: api)
        }
    }

    private var updates: some View {
        Section {
            Toggle(
                L("Automatically check for updates"),
                isOn: Binding(
                    get: { updater.automaticChecks },
                    set: { updater.setAutomatic($0) }
                )
            )
            .disabled(!updater.isConfigured)
            LabeledContent(L("Software update")) {
                Button(L("Check for Updates…")) { updater.check() }
                    .disabled(!updater.canCheck)
            }
        } header: {
            Text(L("Updates"))
        } footer: {
            Text(
                updater.isConfigured
                    ? L("Updates are delivered via Sparkle and verified with an EdDSA signature before installing.")
                    : L("This build has no update feed configured, so it will not check for updates.")
            )
            .foregroundStyle(.secondary)
        }
    }

    private var acknowledgements: some View {
        Section {
            DisclosureGroup(isExpanded: $isLicenseExpanded) {
                ScrollView {
                    Text(verbatim: Acknowledgements.sparkleLicense)
                        .font(.caption.monospaced())
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .frame(height: 220)
                .accessibilityIdentifier("about-sparkle-license")
            } label: {
                if let url = Acknowledgements.sparkleURL {
                    Link(destination: url) { Text(verbatim: Acknowledgements.sparkleName) }
                }
            }
        } header: {
            Text(L("Acknowledgements"))
        } footer: {
            Text(L("Software updates use Sparkle, which is distributed under this license."))
                .foregroundStyle(.secondary)
        }
    }

    private var versionLabel: String {
        let version = bundleValue("CFBundleShortVersionString")
        let build = bundleValue("CFBundleVersion")
        guard version != build else { return version }
        return "\(L("Version")) \(version) · \(L("Build")) \(build)"
    }

    private func bundleValue(_ key: String) -> String {
        Bundle.main.object(forInfoDictionaryKey: key) as? String ?? L("Development")
    }
}
