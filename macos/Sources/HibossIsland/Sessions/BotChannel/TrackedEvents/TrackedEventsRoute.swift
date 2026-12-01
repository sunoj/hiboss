// Navigation inside the Tracked events sheet and what every screen in it reads: the screens, one
// presentation request (opened at Manage, at a template, or asking for a suggestion at once), the
// navigator that pushes, goes back and closes, and the channel context (recent cards as examples,
// each active template's 24-hour count, the palette).
// Exports TrackedEventsRoute, TrackedEventsRequest, TrackedEventsNavigator, TrackedEventsContext.
// Dependencies: SwiftUI, HibossKit BotChannelTimeline, RecordChartLoadState, TemplateExample.

import HibossKit
import SwiftUI

enum TrackedEventsRoute: Hashable {
    /// A template: the proposal for a suggestion, else its detail.
    case template(String)
    /// The form for an existing template, opened on its controls.
    case edit(String)
    /// "Write by hand": pick a message shape first.
    case shapes
    /// The form for a new template from a picked shape.
    case create(TemplateShape)
    /// Suggest found no shape with at least 3 messages.
    case nothingRepeats
}

/// One presentation of the sheet. `path` empty opens Manage; `suggests` asks for a suggestion at once.
struct TrackedEventsRequest: Identifiable {
    let id = UUID()
    var path: [TrackedEventsRoute] = []
    var suggests = false
}

/// The sheet's stack. A sheet opened straight at a template closes when that screen is left;
/// one opened at Manage returns to the list.
@MainActor
final class TrackedEventsNavigator: ObservableObject {
    @Published var path: [TrackedEventsRoute]
    /// Popup's "Suggest from recent messages…": Manage runs it once on appear.
    @Published var suggestsOnOpen: Bool
    let startedDeep: Bool
    private let onClose: () -> Void

    init(request: TrackedEventsRequest, onClose: @escaping () -> Void) {
        path = request.path
        suggestsOnOpen = request.suggests
        startedDeep = !request.path.isEmpty
        self.onClose = onClose
    }

    /// True when Back has a screen to return to inside the sheet.
    var canGoBack: Bool { path.count > 1 || (!path.isEmpty && !startedDeep) }

    func push(_ route: TrackedEventsRoute) { path.append(route) }

    func back() {
        if !path.isEmpty { path.removeLast() }
        if path.isEmpty, startedDeep { onClose() }
    }

    /// After a save: back to the list, or closed when the sheet opened on this template.
    func finish() {
        if startedDeep { onClose() } else { path.removeAll() }
    }

    func close() { onClose() }
}

/// What the tracked-event screens read besides the store.
struct TrackedEventsContext {
    /// The channel's bot name, shown under each screen's title.
    let channel: String
    /// The channel's recent cards, newest first: the found example and the preview rows.
    let examples: [TemplateExample]
    /// Each active template's events in the chart's 24 hours.
    let events: [String: Int]
    var palette: BotChannelPalette = .mac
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
