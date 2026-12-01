// The bot channel header's tracked-event controls. The quiet hint chip ("✦ 1 suggestion · Review ×")
// shows only to bosses who can confirm while a suggestion waits; × is Not now (the suggestion stays
// listed; the chip returns only for a new one). "Tracked events ⌄" opens a popup listing every
// tracked event (click one to open it), then "Suggest from recent messages…" and "Manage…".
// Exports TrackedEventsHintChip, TrackedEventsButton and TrackedEventsPopupList.
// Dependencies: SwiftUI, HibossKit ChannelTemplatesStore, TrackedEventsRoute, TrackedEventsParts.

import HibossKit
import SwiftUI

struct TrackedEventsHintChip: View {
    let waiting: [ChannelTemplate]
    let onReview: () -> Void
    let onDismiss: () -> Void

    private var text: String {
        L("\(waiting.count) suggestions")
    }

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: "sparkles").font(.caption.weight(.semibold)).accessibilityHidden(true)
            Text(verbatim: text).font(.caption.weight(.semibold)).lineLimit(1)
            Text(verbatim: "·").font(.caption).accessibilityHidden(true)
            Button(L("Review"), action: onReview)
                .buttonStyle(.plain).font(.caption.weight(.semibold)).underline()
                .accessibilityIdentifier("tracked-events-hint-review")
            Button(action: onDismiss) {
                Image(systemName: "xmark").font(.caption2.weight(.bold)).frame(width: 14, height: 14)
            }
            .buttonStyle(.plain)
            .help(L("Not now"))
            .accessibilityLabel(L("Not now"))
            .accessibilityIdentifier("tracked-events-hint-dismiss")
        }
        .foregroundStyle(TodayStyle.live)
        .padding(.leading, 9)
        .padding(.trailing, 6)
        .padding(.vertical, 4)
        .background(TodayStyle.liveSoft, in: Capsule())
        .fixedSize()
        .help(waiting.first.map { L("Suggested: \($0.name)") } ?? "")
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("tracked-events-hint")
    }
}

/// "Tracked events ⌄" in the header: opens the popup list.
struct TrackedEventsButton: View {
    @ObservedObject var templates: ChannelTemplatesStore
    let events: [String: Int]
    let onOpen: (TrackedEventsRequest) -> Void
    @State private var showsPopup = false

    var body: some View {
        Button { showsPopup.toggle() } label: {
            HStack(spacing: 4) {
                Text(L("Tracked events"))
                Image(systemName: "chevron.down").font(.caption2.weight(.semibold)).accessibilityHidden(true)
            }
        }
        .fixedSize()
        .help(L("Tracked events turn messages that repeat into a chart and grouped rows in this channel."))
        .accessibilityIdentifier("bot-channel.tracked-events")
        .popover(isPresented: $showsPopup, arrowEdge: .bottom) {
            TrackedEventsPopupList(templates: templates, events: events) { request in
                showsPopup = false
                onOpen(request)
            }
        }
    }
}

/// The popup's content: every tracked event, then the actions.
struct TrackedEventsPopupList: View {
    @ObservedObject var templates: ChannelTemplatesStore
    let events: [String: Int]
    let onOpen: (TrackedEventsRequest) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(L("Tracked events")).trackedEventsSectionTitle()
                .padding(.horizontal, 14).padding(.top, 12).padding(.bottom, 6)
            rows
            Divider().padding(.vertical, 4)
            if templates.canConfirm {
                action(L("Suggest from recent messages…"), symbol: "sparkles",
                       id: "tracked-events-popup-suggest") { onOpen(TrackedEventsRequest(suggests: true)) }
                    .disabled(templates.suggest != .ready)
            }
            action(L("Manage…"), symbol: "slider.horizontal.3", id: "tracked-events-popup-manage") {
                onOpen(TrackedEventsRequest())
            }
            .padding(.bottom, 6)
        }
        .frame(width: 380)
        .accessibilityIdentifier("tracked-events-popup")
    }

    @ViewBuilder private var rows: some View {
        switch templates.phase {
        case .loading:
            ProgressView().controlSize(.small).frame(maxWidth: .infinity, minHeight: 44)
        case let .failed(message):
            Text(verbatim: message).font(.caption).foregroundStyle(TodayStyle.secondary)
                .padding(.horizontal, 14).padding(.vertical, 6)
        case .loaded where templates.templates.isEmpty:
            Text(L("No tracked events yet.")).font(.callout).foregroundStyle(TodayStyle.secondary)
                .padding(.horizontal, 14).padding(.vertical, 6)
        case .loaded:
            ForEach(templates.templates) { template in
                Button { onOpen(TrackedEventsRequest(path: [.template(template.id)])) } label: {
                    TrackedEventRow(template: template, events: events[template.id], compact: true)
                        .padding(.horizontal, 14).padding(.vertical, 5)
                }
                .buttonStyle(TrackedEventsPopupRowStyle())
            }
        }
    }

    private func action(_ title: String, symbol: String, id: String, perform: @escaping () -> Void) -> some View {
        Button(action: perform) {
            Label(title, systemImage: symbol)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 14).padding(.vertical, 5)
                .contentShape(Rectangle())
        }
        .buttonStyle(TrackedEventsPopupRowStyle())
        .accessibilityIdentifier(id)
    }
}

/// A popup row that highlights under the pointer, like a menu item.
private struct TrackedEventsPopupRowStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        Row(configuration: configuration)
    }

    private struct Row: View {
        let configuration: ButtonStyleConfiguration
        @State private var hovering = false
        @Environment(\.isEnabled) private var isEnabled

        var body: some View {
            configuration.label
                .foregroundStyle(isEnabled ? TodayStyle.ink : TodayStyle.tertiary)
                .background(hovering && isEnabled ? TodayStyle.liveSoft : .clear,
                            in: RoundedRectangle(cornerRadius: 5, style: .continuous))
                .padding(.horizontal, 5)
                .onHover { hovering = $0 }
        }
    }
}
