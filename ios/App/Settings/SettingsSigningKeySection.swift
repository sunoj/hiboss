// Settings › Connection › Signing key: the fingerprint agents pin and the text `hiboss boss trust` reads.
// Exports SettingsSigningKeySection. Dependencies: SwiftUI, UIKit pasteboard, HibossKit signer helpers.

import HibossKit
import SwiftUI
import UIKit

struct SettingsSigningKeySection: View {
    let signer: SecureEnclaveMessageSigner?
    @State private var copied = false

    var body: some View {
        Section {
            if let fingerprint {
                LabeledContent("Fingerprint") {
                    Text(verbatim: fingerprint).font(.hbMono).textSelection(.enabled)
                }
                .accessibilityIdentifier("settings-signing-fingerprint")
                Button(action: copy) {
                    if copied {
                        Label("Copied", systemImage: "checkmark")
                    } else {
                        Label("Copy key for agents", systemImage: "doc.on.doc")
                    }
                }
                .accessibilityIdentifier("settings-signing-copy")
            } else {
                Text("This iPhone has no signing key. Pair it with a code to sign its replies.")
                    .foregroundStyle(Theme.ink2)
            }
        } header: {
            Text("Signing key")
        } footer: {
            Text("Agents verify your replies with this key. Compare the fingerprint with the one `hiboss setup` prints, or paste the copied key into `hiboss boss trust`.")
        }
    }

    private var demoFingerprint: String? {
        #if DEBUG
        if isDemoMode, ProcessInfo.processInfo.environment["HIBOSS_DEMO_SETTINGS_GEOMETRY"] == "1" {
            return "7F3A 92C1 0B4E D85A"
        }
        #endif
        return nil
    }

    private var fingerprint: String? { signer?.fingerprint ?? demoFingerprint }

    private func copy() {
        let text = signer.flatMap { try? $0.keyText(label: UIDevice.current.name) } ?? demoFingerprint
        guard let text else { return }
        UIPasteboard.general.string = text
        copied = true
    }
}
