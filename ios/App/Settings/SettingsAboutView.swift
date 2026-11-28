// Installed app identity in a native Settings detail Form, with the display facts page.
// Exports: SettingsAboutView. Reads version and build from the app bundle.
// Dependencies: SwiftUI, Foundation Bundle.

import SwiftUI

struct SettingsAboutView: View {
    let serverAddress: String

    var body: some View {
        Form {
            Section {
                VStack(spacing: Space.xs) {
                    HiBossBrandIcon(size: 56)
                    Text(verbatim: "HiBoss").font(.headline)
                }
                .frame(maxWidth: .infinity)
                .listRowBackground(Color.clear)
            }
            Section {
                LabeledContent("Version", value: Bundle.main.object(
                    forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "—")
                LabeledContent("Build", value: Bundle.main.object(
                    forInfoDictionaryKey: "CFBundleVersion") as? String ?? "—")
                LabeledContent("Server") { Text(verbatim: serverAddress) }
            }
            Section {
                NavigationLink("Display facts") { DisplayFactsView().settingsPage() }
                    .accessibilityIdentifier("about-display-facts")
            }
        }
        .formStyle(.grouped)
        .contentMargins(.horizontal, Space.m, for: .scrollContent)
        .navigationTitle("About")
        .settingsPage()
    }
}
