// Destinations shared by the native tracked-event editors.
// Each app owns presentation of the stack and its back and close actions.

public enum TrackedEventsRoute: Hashable, Sendable {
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

extension BotChannelTimeline {
    /// Every card in the loaded messages, newest first.
    public var templateExamples: [TemplateExample] {
        events.sorted { $0.time > $1.time }.flatMap { event in
            event.cards.compactMap { TemplateExample(embed: $0, time: event.time) }
        }
    }
}

extension RecordChartLoadState {
    /// Events in 24 hours per template, for the list's "73 in 24 h".
    public var eventsByTemplate: [String: Int] {
        guard case let .loaded(charts) = self else { return [:] }
        return Dictionary(charts.map { ($0.templateID, $0.events) }, uniquingKeysWith: { first, _ in first })
    }
}
