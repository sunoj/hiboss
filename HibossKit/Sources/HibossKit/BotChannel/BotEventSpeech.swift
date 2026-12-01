// What VoiceOver reads for bot-channel rows: one sentence per row, addresses as "address ending FEE1".
// Exports BotEventSpeech: labels and hints for fold groups and records groups.
// Dependencies: BotEvent, BotEventGrouping, BotAddress and the package catalog.

import Foundation

public enum BotEventSpeech {
    /// "Warning. Executor gas balance low, Arbitrum 42161, 3 times, last at 2:20 PM".
    public static func label(for group: BotFoldGroup) -> String {
        let event = group.latest
        let time = BotFormat.time(event.time)
        var parts = [BotFormat.plain(event.title)]
        parts += event.keyFields.map { spoken($0.value) }
        if group.count > 1 {
            parts.append(kitL("\(group.count) times"))
            parts.append(kitL("last at \(time)"))
        } else {
            parts.append(kitL("at \(time)"))
        }
        return kitL("\(severityWord(for: event)). \(list(parts))")
    }

    /// The description, with each address read by its ending.
    public static func hint(for group: BotFoldGroup) -> String? {
        group.latest.description.map { readable(BotFormat.plain($0), addresses: group.latest.addresses) }
    }

    /// "3 × Deploys, 131 s, last at 2:12 PM".
    public static func label(for group: BotRecordsGroup) -> String {
        let total = group.totalUnits.flatMap { units in group.template.map { $0.format(units: units) } }
        return list([RecordFormat.times(group.records.count, group.name)] + [total].compactMap { $0 }
                    + [kitL("last at \(BotFormat.time(group.latestTime))")])
    }

    /// One phrase per record: its columns in order, then the time.
    public static func hint(for group: BotRecordsGroup) -> String {
        group.records.map { record in
            list(record.columns(orderedBy: group.template?.columns).map(\.value).filter { !$0.isEmpty }
                 + [BotFormat.time(record.time)])
        }.joined(separator: "; ")
    }

    static func severityWord(for event: BotEvent) -> String {
        switch (event.kind, event.severity) {
        case (.alert, .critical): kitL("Critical")
        case (.alert, _): kitL("Warning")
        case (.record, _), (.status, _): kitL("Status")
        }
    }

    /// Parentheses read as a pause in VoiceOver, so "Arbitrum (42161)" is read "Arbitrum 42161".
    static func spoken(_ value: String) -> String {
        value.replacingOccurrences(of: "(", with: "").replacingOccurrences(of: ")", with: "")
    }

    static func readable(_ text: String, addresses: [BotAddress]) -> String {
        addresses.reduce(text) { $0.replacingOccurrences(of: $1.value, with: $1.accessibilityLabel) }
    }

    /// Comma-separated phrases without a final "and": each is its own fact, not an enumeration.
    static func list(_ parts: [String]) -> String {
        guard let first = parts.first else { return "" }
        return parts.dropFirst().reduce(first) { kitL("\($0), \($1)") }
    }
}
