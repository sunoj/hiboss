// In-flow Today status, welcome, and missed decision cards.
// Dependencies: SwiftUI, UIKit clipboard, and the existing decision settlement model.

import HibossKit
import SwiftUI
import UIKit

struct TodayVerdict: View {
    let allClear: Bool
    let compact: Bool
    let wide: Bool
    let status: String?
    @Environment(\.dynamicTypeSize) private var textSize

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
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
            if !allClear && !compact { skeleton.accessibilityHidden(true) }
        }
        .padding(16)
        .frame(maxWidth: .infinity, minHeight: minimumHeight, alignment: allClear ? .leading : .topLeading)
        .background(Theme.surface, in: RoundedRectangle(cornerRadius: 22))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier(allClear ? "today-all-clear" : "today-checking")
        .accessibilityHint(Text(verbatim: status ?? ""))
    }

    private var minimumHeight: CGFloat {
        if allClear { return 84 }
        return compact || textSize.isAccessibilitySize ? 64 : (wide ? 311 : 280)
    }

    private var skeleton: some View {
        VStack(alignment: .leading, spacing: 10) {
            bar(40).frame(maxWidth: 120)
            bar(12).frame(maxWidth: 160)
            bar(16)
            bar(16).frame(maxWidth: 205)
            HStack(spacing: 8) {
                bar(64)
                bar(64)
            }
            bar(12).frame(maxWidth: 254)
        }
    }

    private func bar(_ height: CGFloat) -> some View {
        RoundedRectangle(cornerRadius: 8).fill(Theme.surface2).frame(height: height)
    }
}

struct TodayConnectionGlyph: View {
    @ObservedObject var inbox: InboxStore
    let onRail: Bool
    let openSettings: () -> Void

    var body: some View {
        let state = inbox.connectionState
        let image: String
        let tint: Color
        switch state {
        case .connected:
            image = "dot.radiowaves.left.and.right"
            tint = Theme.positive
        case .connecting:
            image = "arrow.trianglehead.clockwise"
            tint = Theme.ink2
        case .disconnected, .failed:
            image = "wifi.slash"
            tint = MessagePriority.critical.textColor
        }
        return Group {
            if onRail {
                Button(action: openSettings) { Image(systemName: image).foregroundStyle(tint) }
            } else {
                Button(action: openSettings) {
                    Image(systemName: image).foregroundStyle(tint)
                        .frame(minWidth: 44, minHeight: 45)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .accessibilityLabel(Text("Connection: \(state.label)"))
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

struct TodayMissedDecision: View {
    let message: HistoryMessage
    let settlement: DecisionSettlement?
    let dismiss: () -> Void
    let openSession: () -> Void

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 22)
        let tint = MessagePriority.critical.textColor
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Label("Critical · Missed", systemImage: "exclamationmark.octagon")
                    .font(.caption.bold()).textCase(.uppercase).foregroundStyle(tint)
                Spacer()
                Button(action: dismiss) {
                    Text("Dismiss").font(.subheadline).frame(minHeight: 45)
                        .contentShape(Rectangle())
                }
            }
            Text(verbatim: message.messageText.title).font(.headline)
            if let deadline = message.expirationDate {
                Text("Deadline \(deadline.formatted(date: .omitted, time: .shortened)) passed.").font(.subheadline)
            }
            if let settlement, settlement.isAutoDefault {
                Text("The agent took “\(settlement.answer)”. This is not an approval.").font(.subheadline)
            }
            Button("Reply in session", action: openSession)
                .font(.subheadline.weight(.semibold)).frame(minHeight: 44)
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(tint.opacity(0.1), in: shape)
        .overlay { shape.strokeBorder(tint.opacity(0.5), style: StrokeStyle(dash: [4, 3])) }
        .accessibilityIdentifier("today-missed-\(message.id.rawValue)")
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
