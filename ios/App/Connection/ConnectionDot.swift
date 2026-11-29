// The localized connection symbol used by the shell's navigation bars and the Duo rail.
// Each stream owner supplies its state and whether a failed connection will retry.

import HibossKit
import SwiftUI

struct ConnectionDot: View {
    let state: ConnectionState
    let retriesFailures: Bool

    private var title: LocalizedStringResource {
        switch state {
        case .connected: "Live"
        case .connecting: "Connecting"
        case .failed where retriesFailures: "Reconnecting"
        case .disconnected, .failed: "Offline"
        }
    }

    private var symbol: String {
        switch state {
        case .connected: "dot.radiowaves.left.and.right"
        case .connecting: "circle.dotted"
        case .failed where retriesFailures: "arrow.trianglehead.clockwise"
        case .disconnected, .failed: "wifi.slash"
        }
    }

    private var color: Color {
        switch state {
        case .connected: Theme.positive
        case .connecting: Theme.ink2
        case .failed where retriesFailures: Theme.warn
        case .disconnected, .failed: Theme.negative
        }
    }

    var body: some View {
        Label { Text(verbatim: String(localized: title)) } icon: { Image(systemName: symbol) }
            .labelStyle(.iconOnly)
            .foregroundStyle(color)
            .accessibilityLabel(Text("Connection: \(String(localized: title))"))
    }
}
