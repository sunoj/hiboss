// One tracked event (record) the server stamped on a webhook message, read for the bot channel.
// Exports BotRecordStamp (`metadata.channel.records[]`), BotRecordColumn, BotRecord and
// BotRecordTemplate (what a row needs from its chart). The client never re-reads message shapes:
// the server's stamp carries the column values; only their order comes from the message.
// Dependencies: Foundation, MessageEmbed.

import Foundation

/// One entry of `metadata.channel.records`: the template, the embed it came from, the displayed
/// column values and the amount scaled by the template's decimals.
public struct BotRecordStamp: Codable, Equatable, Sendable {
    public let template: String
    public let embed: Int
    public let columns: [String: String]
    public let units: Int64?

    public init(template: String, embed: Int, columns: [String: String], units: Int64? = nil) {
        self.template = template
        self.embed = embed
        self.columns = columns
        self.units = units
    }

    public init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        template = try values.decode(String.self, forKey: .template)
        embed = (try? values.decodeIfPresent(Int.self, forKey: .embed)) ?? 0
        columns = (try? values.decodeIfPresent([String: String].self, forKey: .columns)) ?? [:]
        units = try? values.decodeIfPresent(Int64.self, forKey: .units)
    }

    private enum CodingKeys: String, CodingKey { case template, embed, columns, units }
}

/// A column label and its displayed value. Numbers ("42 s", "$49.00") align right and never truncate.
public struct BotRecordColumn: Hashable, Sendable {
    public let name: String
    public let value: String

    public init(name: String, value: String) {
        self.name = name
        self.value = value
    }

    public var isNumber: Bool {
        value.wholeMatch(of: /[+\-−]?\s?[$€£¥]?\s?[+\-−]?\d[\d.,]*\s?[^\d\s.,]{0,4}/) != nil
    }
}

public struct BotRecord: Identifiable, Equatable, Sendable {
    /// `<message id>#<embed index>`: stable, because it depends only on the message.
    public let id: String
    public let messageID: MessageID
    /// The index of the embed this record came from, in the message's cards.
    public let embed: Int
    public let templateID: String
    /// In the template's order when the chart names it, else in the order the message shows them.
    public let columns: [BotRecordColumn]
    public let units: Int64?
    public let time: Date

    public init(messageID: MessageID, embed: Int, templateID: String, columns: [BotRecordColumn], units: Int64?,
                time: Date) {
        id = "\(messageID.rawValue)#\(embed)"
        self.messageID = messageID
        self.embed = embed
        self.templateID = templateID
        self.columns = columns
        self.units = units
        self.time = time
    }

    init(stamp: BotRecordStamp, cards: [MessageEmbed], messageID: MessageID, time: Date) {
        let card = Self.card(stamp.embed, in: cards)
        id = "\(messageID.rawValue)#\(stamp.embed)"
        self.messageID = messageID
        embed = stamp.embed
        templateID = stamp.template
        columns = Self.ordered(stamp.columns, card: card)
        units = stamp.units
        self.time = card?.timestamp ?? time
    }

    /// The embed a record came from; the first card when the index does not match a card.
    static func card(_ embed: Int, in cards: [MessageEmbed]) -> MessageEmbed? {
        cards.indices.contains(embed) ? cards[embed] : cards.first
    }

    /// The message's own order: title parts by where they appear in the title, then fields in
    /// field order; anything else last, by name. JSON objects carry no order a client can rely on.
    static func ordered(_ columns: [String: String], card: MessageEmbed?) -> [BotRecordColumn] {
        let fields = card?.fields.map { $0.name.trimmingCharacters(in: .whitespaces).lowercased() } ?? []
        let title = card?.title ?? ""
        func rank(_ name: String, _ value: String) -> (Int, Int) {
            if let index = fields.firstIndex(of: name) { return (1, index) }
            if !value.isEmpty, let range = title.range(of: value) {
                return (0, title.distance(from: title.startIndex, to: range.lowerBound))
            }
            return (2, 0)
        }
        return columns.map { BotRecordColumn(name: $0.key, value: $0.value) }.sorted { lhs, rhs in
            let left = rank(lhs.name, lhs.value), right = rank(rhs.name, rhs.value)
            return left != right ? left < right : lhs.name < rhs.name
        }
    }

    /// The columns in `order` (the template's), with any it does not name kept after them.
    public func columns(orderedBy order: [String]?) -> [BotRecordColumn] {
        guard let order, !order.isEmpty else { return columns }
        let named = order.compactMap { name in columns.first { $0.name == name } }
        return named + columns.filter { !order.contains($0.name) }
    }
}

/// What a grouped row needs from its template's chart: the name, number format and series values.
public struct BotRecordTemplate: Identifiable, Equatable, Sendable {
    public let id: String
    public let name: String
    public let unit: String
    public let decimals: Int
    public let hasValue: Bool
    /// The split-by values in the chart's table; a column holding one is drawn as a tag.
    public let seriesNames: Set<String>
    /// The template's column order, when the server sends it.
    public let columns: [String]?

    public init(id: String, name: String, unit: String = "", decimals: Int = 0, hasValue: Bool = false,
                seriesNames: Set<String> = [], columns: [String]? = nil) {
        self.id = id
        self.name = name
        self.unit = unit
        self.decimals = decimals
        self.hasValue = hasValue
        self.seriesNames = seriesNames
        self.columns = columns
    }

    public init(chart: RecordChart) {
        self.init(id: chart.templateID, name: chart.name, unit: chart.unit, decimals: chart.decimals,
                  hasValue: chart.hasValue, seriesNames: Set(chart.series.map(\.series)), columns: chart.columns)
    }

    public func format(units: Int64) -> String {
        RecordFormat.value(units: units, unit: unit, decimals: decimals)
    }
}
