// Navigation inside the channel info sheet, and what every tracked-event screen shares: the
// channel's store, recent messages as examples, each active template's 24-hour count and the
// sheet's path. Exports TrackedEventsRoute, InfoRequest, TrackedEventsContext and the timeline's examples.
// Dependencies: SwiftUI, HibossKit ChannelTemplatesStore, BotChannelTimeline, TemplateExample.

import HibossKit
import SwiftUI

enum TrackedEventsRoute: Hashable {
    /// A template: the proposal for a suggestion, else its detail.
    case template(String)
    /// The edit form for a template.
    case edit(String)
    /// "Write one by hand": pick a message shape first.
    case shapes
    /// The form for a new template from a picked shape.
    case create(TemplateShape)
    /// Suggest found no shape with at least 3 messages.
    case nothingRepeats
}

/// One presentation of the info sheet; the path travels with it, so Review opens on the proposal.
struct InfoRequest: Identifiable {
    let id = UUID()
    let path: [TrackedEventsRoute]
}

/// What the tracked-event screens read besides the store.
struct TrackedEventsContext {
    /// The channel's recent cards, newest first: the found example and the preview rows.
    let examples: [TemplateExample]
    /// Each active template's events in the chart's 24 hours.
    let events: [String: Int]
    let palette: BotChannelPalette
}

extension BotChannelTimeline {
    /// Every card in the loaded messages, newest first.
    var templateExamples: [TemplateExample] {
        events.sorted { $0.time > $1.time }.flatMap { event in
            event.cards.compactMap { TemplateExample(embed: $0, time: event.time) }
        }
    }
}

extension RecordChartLoadState {
    /// Events in 24 hours per template, for the list's "73 in 24 h".
    var eventsByTemplate: [String: Int] {
        guard case let .loaded(charts) = self else { return [:] }
        return Dictionary(charts.map { ($0.templateID, $0.events) }, uniquingKeysWith: { first, _ in first })
    }
}

/// Status glyph and pill: Active green, Suggested blue, Off grey.
struct TrackedEventStatusPill: View {
    let status: ChannelTemplate.Status

    var body: some View {
        HStack(spacing: 4) {
            Image(systemName: glyph).font(.caption2.weight(.bold)).accessibilityHidden(true)
            Text(verbatim: status.title).font(.caption.weight(.semibold))
        }
        .foregroundStyle(tint)
        .padding(.horizontal, 8)
        .padding(.vertical, 2)
        .background(fill, in: Capsule())
    }

    private var glyph: String {
        switch status {
        case .active: "checkmark"
        case .proposed: "sparkles"
        case .disabled: "pause"
        }
    }

    private var tint: Color {
        switch status {
        case .active: Theme.positive
        case .proposed: Theme.live
        case .disabled: Theme.ink2
        }
    }

    private var fill: Color {
        switch status {
        case .active: Theme.settledSoft
        case .proposed: Theme.liveSoft
        case .disabled: Theme.surface2
        }
    }
}

/// One list row: pill and name, the message shape in mono, then what it does and how much.
struct TrackedEventRow: View {
    let template: ChannelTemplate
    let events: Int?

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: Space.xs) {
                Text(verbatim: template.name).font(.body.weight(.semibold)).lineLimit(1)
                Spacer(minLength: Space.xs)
                TrackedEventStatusPill(status: template.status)
            }
            Text(verbatim: template.shapeLine).font(.hbMono).foregroundStyle(Theme.ink2).lineLimit(2)
            Text(verbatim: template.summary(events: events)).font(.footnote).foregroundStyle(Theme.ink2)
                .monospacedDigit().lineLimit(2)
        }
        .padding(.vertical, 2)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("tracked-event-\(template.id)")
    }
}
