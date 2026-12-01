// Settings › Connection › Signing key: the fingerprint agents pin and the text `hiboss boss trust` reads.
// Exports SettingsSigningKeySection. Dependencies: SwiftUI, UIKit pasteboard, HibossKit signer helpers.

import HibossKit
import SwiftUI
import UIKit

struct SettingsSigningKeySection: View {
    let signer: SecureEnclaveMessageSigner?
    @State private var copied = false
    #if DEBUG
    @State private var demoPasteboardText = ""
    #endif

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
                #if DEBUG
                .accessibilityValue(Text(verbatim: demoPasteboardText))
                #endif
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

    private var demoKey: (fingerprint: String, text: String)? {
        #if DEBUG
        if isDemoMode, ProcessInfo.processInfo.environment["HIBOSS_DEMO_SETTINGS_GEOMETRY"] == "1" {
            let keyID = "aYvqY9xEo0RmP_FCmuoQhC3ye2uZHvJYZrLGwCzcxb4"
            let publicKey = "BGsX0fLhLEJH-Lzm5WOkQPJ3A32BLeszoPShOUXYmMKW"
                + "T-NC4v4af5uO5-tKfA-eFivOM1drMV7Oy7ZAaDe_UfU"
            let fields = ["boss_id": "demo-boss", "client_kind": "ios", "key_id": keyID, "public_key": publicKey]
            guard let json = try? JSONSerialization.data(withJSONObject: fields, options: [.sortedKeys])
            else { return nil }
            let encoded = json.base64EncodedString()
                .replacingOccurrences(of: "+", with: "-")
                .replacingOccurrences(of: "/", with: "_")
                .replacingOccurrences(of: "=", with: "")
            return ("aYvq-Y9xE-o0Rm-P_FC", "hiboss-boss-key:" + encoded)
        }
        #endif
        return nil
    }

    private var fingerprint: String? { signer?.fingerprint ?? demoKey?.fingerprint }

    private func copy() {
        let text = signer.flatMap { try? $0.keyText(label: UIDevice.current.name) } ?? demoKey?.text
        guard let text else { return }
        UIPasteboard.general.string = text
        #if DEBUG
        if demoKey != nil { demoPasteboardText = UIPasteboard.general.string ?? "" }
        #endif
        copied = true
    }
}
