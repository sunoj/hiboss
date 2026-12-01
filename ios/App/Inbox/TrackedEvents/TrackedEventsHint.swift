// The quiet hint that a suggestion is waiting: one slim row under the chart cards ("1 suggestion:
// track “Refund issued” · Review ×") and the dot on the channel's (i). No push, no badge, no sound.
// × is "Not now": the suggestion stays in Tracked events; the hint returns only for a new one.
// Exports TrackedEventsHintRow and ChannelInfoButton. Dependencies: SwiftUI, HibossKit, Theme.

import HibossKit
import SwiftUI

struct TrackedEventsHintRow: View {
    let waiting: [ChannelTemplate]
    let onReview: () -> Void
    let onDismiss: () -> Void

    private var text: String {
        if waiting.count == 1, let first = waiting.first {
            return String(localized: "1 suggestion: track “\(first.name)”")
        }
        return String(localized: "\(waiting.count) suggestions")
    }

    var body: some View {
        HStack(spacing: Space.xs) {
            Image(systemName: "sparkles").foregroundStyle(Theme.live).accessibilityHidden(true)
            Text(verbatim: text).font(.footnote).foregroundStyle(Theme.ink).lineLimit(1)
            Spacer(minLength: Space.xs)
            Button("Review", action: onReview)
                .font(.footnote.weight(.semibold)).foregroundStyle(Theme.live)
                .frame(minHeight: ControlMetric.minTap)
                .accessibilityIdentifier("tracked-events-hint-review")
            Button(action: onDismiss) {
                Image(systemName: "xmark").font(.caption.weight(.semibold)).foregroundStyle(Theme.ink3)
                    .frame(width: ControlMetric.minTap, height: ControlMetric.minTap)
            }
            .accessibilityLabel(Text("Not now"))
            .accessibilityIdentifier("tracked-events-hint-dismiss")
        }
        .padding(.leading, Space.s)
        .background(Theme.liveSoft, in: RoundedRectangle(cornerRadius: Radius.medium, style: .continuous))
        .buttonStyle(.plain)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("tracked-events-hint")
    }
}

/// (i) in the bot channel's nav bar, with a dot while a suggestion waits.
struct ChannelInfoButton: View {
    let hasSuggestion: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: "info.circle")
                .overlay(alignment: .topTrailing) {
                    if hasSuggestion {
                        Circle().fill(Theme.live).frame(width: 8, height: 8).offset(x: 3, y: -2)
                            .accessibilityHidden(true)
                    }
                }
        }
        .accessibilityLabel(Text("Channel info"))
        .accessibilityValue(hasSuggestion ? Text("Suggestion waiting") : Text(verbatim: ""))
        .accessibilityIdentifier("channel-info-button")
    }
}
