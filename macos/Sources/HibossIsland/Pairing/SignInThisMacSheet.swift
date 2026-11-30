// One sheet for signing this Mac in from another device: scan with a signed-in iPhone, or paste
// a pairing link made by "Add a Device" elsewhere. Both end with this Mac signed in and its own
// signing key, so re-pairing a signed-in Mac uses the same sheet.
// Exports: SignInThisMacSheet.
// Dependencies: SwiftUI, AppSettings, SigninWithPhoneSheet and PairWithCodeSheet.

import HibossKit
import SwiftUI

struct SignInThisMacSheet: View {
    enum Method { case iPhone, link }

    @ObservedObject var settings: AppSettings
    let onSignedIn: (ConnectionConfig) -> Void
    private let initialLink: String
    @State private var method: Method

    init(settings: AppSettings, method: Method = .iPhone, initialLink: String = "",
         onSignedIn: @escaping (ConnectionConfig) -> Void) {
        self.settings = settings
        self.onSignedIn = onSignedIn
        self.initialLink = initialLink
        _method = State(initialValue: method)
    }

    var body: some View {
        VStack(spacing: 0) {
            switch method {
            case .iPhone:
                SigninWithPhoneSheet(settings: settings, onSignedIn: onSignedIn)
            case .link:
                PairWithCodeSheet(settings: settings, initialLink: initialLink, onPaired: onSignedIn)
            }
            Divider()
            HStack {
                Spacer()
                Button(method == .iPhone ? L("Paste a pairing link instead") : L("Scan with iPhone instead")) {
                    method = method == .iPhone ? .link : .iPhone
                }
                .buttonStyle(.link)
                .accessibilityIdentifier("sign-in-this-mac.switch-method")
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 10)
        }
    }
}
