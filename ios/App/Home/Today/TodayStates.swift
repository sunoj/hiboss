// In-flow Today status and welcome cards.
// Dependencies: SwiftUI, HibossKit connection state, and UIKit clipboard.

import HibossKit
import SwiftUI
import UIKit

struct TodayVerdict: View {
    let allClear: Bool
    let status: String?
    @ScaledMetric(relativeTo: .headline) private var rowHeight: CGFloat = 84

    var body: some View {
        HStack(spacing: 10) {
            if allClear {
                Image(systemName: "checkmark.circle").foregroundStyle(Theme.positive)
                Text("Nothing needs you")
            } else {
                Image(systemName: "circle.dotted").foregroundStyle(Theme.ink2)
                    .accessibilityLabel(Text(verbatim: status ?? ""))
                    .accessibilityIdentifier("home-connection-status")
                Text("Checking for questions…")
            }
        }
        .font(.headline)
        .padding(16)
        .frame(maxWidth: .infinity, minHeight: rowHeight, alignment: .leading)
        .background(Theme.surface, in: RoundedRectangle(cornerRadius: 22))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier(allClear ? "today-all-clear" : "today-checking")
        .accessibilityHint(Text(verbatim: status ?? ""))
    }
}

struct TodayConnectionGlyph: View {
    @ObservedObject var inbox: InboxStore
    let onRail: Bool
    let openSettings: () -> Void

    var body: some View {
        let label = ConnectionDot(state: inbox.connectionState, retriesFailures: inbox.isReady)
        return Group {
            if onRail {
                Button(action: openSettings) { label }
            } else {
                Button(action: openSettings) {
                    label.frame(minWidth: 44, minHeight: 45).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .accessibilityIdentifier("today-connection")
    }
}

struct TodayConnectionRow: View {
    let state: ConnectionState
    let status: String
    let checkedAt: Date?
    let retry: (() async -> Void)?
    let offersSettings: Bool
    @Environment(\.openConnectionSettings) private var openSettings

    private var label: Text {
        switch state {
        case .disconnected:
            if let checkedAt {
                Text("Offline. Showing what loaded at \(checkedAt.formatted(date: .omitted, time: .shortened)).")
            } else {
                Text(verbatim: status)
            }
        case .failed: Text("Can’t reach HiBoss")
        case .connected, .connecting: Text(verbatim: status)
        }
    }

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: state == .disconnected ? "wifi.slash" : "exclamationmark.triangle")
                .foregroundStyle(Theme.warn)
                .accessibilityHidden(true)
            label.font(.subheadline)
                .accessibilityHint(Text(verbatim: status))
                .accessibilityIdentifier("home-connection-status")
            Spacer(minLength: 0)
            if let retry { RetryButton(compact: true, minimumHeight: 45, action: retry) }
            if offersSettings {
                Button(action: openSettings) {
                    Text("Settings")
                        .frame(minWidth: 44, minHeight: 44)
                        .contentShape(Rectangle())
                }
            }
        }
        .padding(.horizontal, 16)
        .frame(minHeight: 44)
        .background(Theme.surface, in: RoundedRectangle(cornerRadius: 16))
    }
}

struct TodayWelcome: View {
    let onSettings: () -> Void
    private let command = "hiboss setup --server … --invite …"

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Image(systemName: "sparkle").foregroundStyle(Theme.link).accessibilityHidden(true)
            Text("Connect your first agent").font(.title3.bold())
            Text("On the machine where your agent runs, install the HiBoss CLI and run:")
                .font(.subheadline).foregroundStyle(Theme.ink2)
            HStack {
                Text(verbatim: command).font(.footnote.monospaced())
                Spacer()
                Button { UIPasteboard.general.string = command } label: {
                    Image(systemName: "document.on.document").frame(minWidth: 44, minHeight: 44)
                }.accessibilityLabel("Copy")
            }
            .padding(.leading, 12)
            .background(Theme.surface2, in: RoundedRectangle(cornerRadius: 10))
            Button("How HiBoss works", action: onSettings).font(.subheadline.weight(.semibold))
                .frame(minHeight: 44)
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.surface, in: RoundedRectangle(cornerRadius: 22))
        .accessibilityIdentifier("today-welcome")
    }
}
