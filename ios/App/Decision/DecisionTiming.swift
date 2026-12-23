// The deadline and timeout default of a pending decision, as a pure projection.
// Exports: DecisionTiming; DecisionTicketClock and DecisionTicketDefault draw it.
// Dependencies: SwiftUI and HibossKit HistoryMessage.

import HibossKit
import SwiftUI

/// One reading of a message's clock, so Home and detail never word it differently.
struct DecisionTiming: Equatable {
    let deadline: Date?
    let expiresAt: Date?
    let createdAt: Date?
    /// The option the server picks on timeout — only while a live expiration exists.
    let autoDefault: String?
    let declaredDefault: String?

    init(message: HistoryMessage, now: Date = Date()) {
        let live = message.expirationDate.flatMap { $0 > now ? $0 : nil }
        let trimmed = message.defaultOption?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        deadline = message.expirationDate
        expiresAt = live
        createdAt = message.createdDate
        declaredDefault = trimmed.isEmpty ? nil : message.defaultOption
        autoDefault = live != nil && !trimmed.isEmpty ? message.defaultOption : nil
    }

    /// The only moments the projection can change: now, and the live deadline passing.
    static func refreshDates(for message: HistoryMessage, now: Date = Date()) -> [Date] {
        [now] + [message.expirationDate].compactMap { $0 }.filter { $0 > now }
    }

    /// Whether an agent option is the live timeout default (trim-normalized).
    func isAutoDefault(_ option: String) -> Bool {
        autoDefault != nil && option.trimmingCharacters(in: .whitespacesAndNewlines)
            == autoDefault?.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
