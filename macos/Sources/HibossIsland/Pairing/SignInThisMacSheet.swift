// One sheet for signing this Mac in from another device: scan with a signed-in iPhone, or paste
// a pairing link made by "Add a Device" elsewhere. Both end with this Mac signed in and its own
// signing key, so re-pairing a signed-in Mac uses the same sheet.
// Exports: SignInThisMacSheet.
// Dependencies: SwiftUI, AppSettings, SigninWithPhoneSheet and PairWithCodeSheet.

import HibossKit
import SwiftUI

struct SignInThisMacSheet: View {
    enum Method: String, Identifiable {
        case iPhone, link
        var id: String { rawValue }
    }

    @ObservedObject var settings: AppSettings
    let onSignedIn: (ConnectionConfig) -> Void
    private let initialLink: String
    @State private var method: Method
    /// True while a sign-in is being completed; switching then would drop the token being issued.
    @State private var isBusy = false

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
                SigninWithPhoneSheet(settings: settings, onSignedIn: onSignedIn) { isBusy = $0 }
            case .link:
                PairWithCodeSheet(settings: settings, initialLink: initialLink, onPaired: onSignedIn) { isBusy = $0 }
            }
            Divider()
            HStack {
                Spacer()
                Button(method == .iPhone ? L("Paste a pairing link instead") : L("Scan with iPhone instead")) {
                    method = method == .iPhone ? .link : .iPhone
                }
                .buttonStyle(.link)
                .disabled(isBusy)
                .accessibilityIdentifier("sign-in-this-mac.switch-method")
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 10)
        }
        // One size for both methods, so switching does not resize the sheet.
        .frame(minWidth: 480, minHeight: 560)
    }
}
