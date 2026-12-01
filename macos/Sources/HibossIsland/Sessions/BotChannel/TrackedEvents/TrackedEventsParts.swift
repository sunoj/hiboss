// Small pieces every tracked-event screen shares: the status pill (Active green, Suggested blue,
// Off grey), a list row (pill and name, the message shape in mono, what it does and how much),
// a field chip, the "changed under you" notice and the card surface.
// Exports TrackedEventStatusPill, TrackedEventRow, TrackedEventChip, TrackedEventsNotice and
// View.trackedEventsCard. Dependencies: SwiftUI, HibossKit ChannelTemplate, TodayStyle.

import HibossKit
import SwiftUI

struct TrackedEventStatusPill: View {
    let status: ChannelTemplate.Status

    var body: some View {
        HStack(spacing: 4) {
            Image(systemName: glyph).font(.caption2.weight(.bold)).accessibilityHidden(true)
            Text(verbatim: status.title).font(.caption.weight(.semibold))
        }
        .foregroundStyle(tint)
        .padding(.horizontal, 7)
        .padding(.vertical, 2)
        .background(fill, in: Capsule())
        .fixedSize()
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
        case .active: TodayStyle.settled
        case .proposed: TodayStyle.live
        case .disabled: TodayStyle.secondary
        }
    }

    private var fill: Color {
        switch status {
        case .active: TodayStyle.settledSoft
        case .proposed: TodayStyle.liveSoft
        case .disabled: Color(nsColor: .quaternarySystemFill)
        }
    }
}

/// One list row: pill and name, the message shape in mono, then what it does and how much.
struct TrackedEventRow: View {
    let template: ChannelTemplate
    let events: Int?
    var compact = false

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            TrackedEventStatusPill(status: template.status).frame(width: 92, alignment: .leading)
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: template.name).font(.body.weight(.semibold)).foregroundStyle(TodayStyle.ink)
                    .lineLimit(1)
                if !compact {
                    Text(verbatim: template.shapeLine).font(.caption.monospaced())
                        .foregroundStyle(TodayStyle.secondary).lineLimit(1).truncationMode(.tail)
                }
                Text(verbatim: template.summary(events: events)).font(.caption)
                    .foregroundStyle(TodayStyle.secondary).monospacedDigit().lineLimit(1)
            }
            Spacer(minLength: 8)
        }
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("tracked-event-\(template.id)")
    }
}

/// A field label as a mono chip; selected chips are filled.
struct TrackedEventChip: View {
    let text: String
    var selected = false

    var body: some View {
        Text(verbatim: text).font(.caption.monospaced())
            .foregroundStyle(selected ? TodayStyle.live : TodayStyle.secondary)
            .padding(.horizontal, 7)
            .padding(.vertical, 3)
            .background(selected ? TodayStyle.liveSoft : Color(nsColor: .quaternarySystemFill),
                        in: RoundedRectangle(cornerRadius: 5, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 5, style: .continuous)
                    .strokeBorder(selected ? TodayStyle.live.opacity(0.5) : .clear, lineWidth: 1)
            }
    }
}

/// A one-line notice above a form: the version shown changed under the boss.
struct TrackedEventsNotice: View {
    let text: String

    var body: some View {
        Label { Text(verbatim: text) } icon: { Image(systemName: "arrow.triangle.2.circlepath") }
            .font(.callout)
            .foregroundStyle(TodayStyle.ink)
            .padding(10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(TodayStyle.signalSoft,
                        in: RoundedRectangle(cornerRadius: DesignTokens.Radius.notice, style: .continuous))
            .accessibilityIdentifier("template-changed-notice")
    }
}

extension View {
    /// The surface a section of a tracked-event screen sits on.
    func trackedEventsCard() -> some View {
        padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(TodayStyle.surface, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(TodayStyle.hairline, lineWidth: 0.5)
            }
    }

    /// A section title inside a card.
    func trackedEventsSectionTitle() -> some View {
        font(.caption.weight(.semibold)).foregroundStyle(TodayStyle.secondary).textCase(.uppercase)
    }
}
