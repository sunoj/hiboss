// One integration (webhook bot) message, read for the bot-channel screen.
// Exports BotEvent and BotKeyField. Everything here depends only on the message itself, never on
// which other messages are loaded, so a row never changes when another page arrives.
// Dependencies: HistoryMessage, MessageMarkdown, MessageEmbed, BotChannelClass, BotRecord, BotAddress, BotExplorer.

import Foundation

/// A short field value shown as a chip under the title. `isTag` marks the coloured discriminator tag.
public struct BotKeyField: Hashable, Sendable {
    public let name: String
    public let value: String
    public let isTag: Bool

    public init(name: String, value: String, isTag: Bool) {
        self.name = name
        self.value = value
        self.isTag = isTag
    }
}

public struct BotEvent: Identifiable, Equatable, Sendable {
    public let id: MessageID
    /// `.record` only while its template is active; the timeline reads other records as status.
    public internal(set) var kind: BotEventKind
    public let severity: BotSeverity?
    /// The sender asked not to notify; the event still shows.
    public let isSuppressed: Bool
    /// The server counts it as an alert (stamped, or unstamped at high or critical priority), so it can
    /// be marked handled. False for an older unstamped card the client alone reads as an alert.
    public let isMarkable: Bool
    public let title: String
    /// When the server received the message.
    public let time: Date
    /// The first card's description, or the message text for a text-only message.
    public let description: String?
    /// Every field of every card, in embed order.
    public let fields: [MessageEmbed.Field]
    /// Up to three short inline values; discriminators (network, chain, …) first.
    public let keyFields: [BotKeyField]
    public let footer: String?
    /// The time the sender put on the card, if any.
    public let cardTime: Date?
    /// The decoded cards (not text-only blocks), for fallbacks such as `MessageEmbedCard`.
    public let cards: [MessageEmbed]
    /// EVM addresses and transaction hashes in the description, fields and text, in that order.
    public let addresses: [BotAddress]
    /// One entry per stamped record, in embed order; empty unless `kind == .record`.
    public internal(set) var records: [BotRecord]
    /// The network named by a discriminator field, when it is in the built-in explorer table.
    public let network: BotExplorer?
    let links: [String: URL]

    public init(message: HistoryMessage) {
        let content = BotEventContent(message.content ?? message.body)
        let cards = content.cards
        let channel = message.metadata?.channelClass
            ?? BotChannelClass.classify(cards: cards, priority: message.priority)
        id = message.id
        kind = channel.kind
        severity = channel.kind == .alert ? channel.severity : nil
        isSuppressed = channel.suppressed
        isMarkable = ChannelAlertsStore.isAlert(message)
        let fallback = content.titleAndRest(body: message.body)
        title = cards.lazy.compactMap(\.title).first ?? fallback.title
        time = ISODate.parse(message.createdAt) ?? .distantPast
        description = cards.lazy.compactMap(\.description).first ?? (cards.isEmpty ? fallback.rest : content.text)
        fields = cards.flatMap(\.fields)
        keyFields = Self.keyFields(from: fields)
        footer = cards.lazy.compactMap(\.footer).first
        cardTime = cards.lazy.compactMap(\.timestamp).first
        self.cards = cards
        let searchable = [description] + fields.map(\.value) + [content.text]
        addresses = BotAddress.find(in: searchable.compactMap { $0 }.joined(separator: "\n"))
        links = BotEventContent.explorerLinks(in: searchable.compactMap { $0 } + cards.compactMap(\.url?.absoluteString))
        let receivedAt = time
        records = channel.kind == .record ? channel.records.map {
            BotRecord(stamp: $0, cards: cards, messageID: message.id, time: receivedAt)
        } : []
        network = Self.network(in: fields)
        // A record stamp without records (an older or partial stamp) reads as status.
        if channel.kind == .record, records.isEmpty { kind = .status }
    }

    /// The template of the first record: a message groups under one template.
    public var templateID: String? { records.first?.templateID }

    /// The same event shown as a status row (its template is not active).
    func asStatus() -> BotEvent {
        var copy = self
        copy.kind = .status
        copy.records = []
        return copy
    }

    /// The bot's own link for this address first, else the built-in explorer for the event's network.
    public func explorerURL(for address: BotAddress) -> URL? {
        links[address.id] ?? network?.url(for: address)
    }

    /// The address the warning actions copy: the first address, else the first transaction.
    public var actionAddress: BotAddress? {
        addresses.first { $0.kind == .address } ?? addresses.first
    }

    /// Events fold into one row only when this matches: title, key-field values and kind.
    public var foldKey: String {
        ([kind.rawValue, title] + keyFields.map(\.value)).joined(separator: "\u{1F}")
    }

    /// The whole message as plain text: per card the title, description, "name: value" for every
    /// field and the footer; for "Copy message text".
    public var messageText: String {
        guard !cards.isEmpty else { return [title, description].compactMap { $0 }.joined(separator: "\n") }
        return cards.map { card in
            ([card.title, card.description].compactMap { $0 }.map(BotFormat.plain)
             + card.fields.map { "\(BotFormat.plain($0.name)): \(BotFormat.plain($0.value))" }
             + [card.footer].compactMap { $0 }.map(BotFormat.plain)).joined(separator: "\n")
        }.joined(separator: "\n\n")
    }

    /// Whether a row has anything beyond its collapsed lines to show when expanded.
    public var hasDetails: Bool {
        fields.count > keyFields.count || footer != nil || cardTime != nil
            || (kind != .alert && description != nil)
    }
}

extension BotEvent {
    /// Field names that tell same-title events apart; matched as whole words, case-insensitively.
    static let discriminators: Set<String> = ["network", "chain", "net", "env", "environment", "host",
                                              "region", "service", "pair", "symbol", "market"]
    static let maxKeyFields = 3
    static let maxKeyFieldLength = 24

    static func isDiscriminator(_ name: String) -> Bool {
        name.lowercased().split { !$0.isLetter }.contains { discriminators.contains(String($0)) }
    }

    /// Per message only: short inline values in embed order, discriminators first; never compared
    /// across messages, so loading another page cannot change them.
    static func keyFields(from fields: [MessageEmbed.Field]) -> [BotKeyField] {
        let short = fields.filter(\.inline).compactMap { field -> (MessageEmbed.Field, String)? in
            chipValue(field).map { (field, $0) }
        }
        let ordered = short.filter { isDiscriminator($0.0.name) } + short.filter { !isDiscriminator($0.0.name) }
        var tagged = false
        return ordered.prefix(maxKeyFields).map { field, value in
            let isTag = !tagged && isDiscriminator(field.name)
            tagged = tagged || isTag
            return BotKeyField(name: field.name, value: value, isTag: isTag)
        }
    }

    /// The plain value when it fits a chip: one line, at most 24 characters, not an address, URL or hash.
    static func chipValue(_ field: MessageEmbed.Field) -> String? {
        let raw = field.value.trimmingCharacters(in: .whitespacesAndNewlines)
        let plain = String(MessageMarkdown.inline(raw).characters).trimmingCharacters(in: .whitespaces)
        guard !plain.isEmpty, plain.count <= maxKeyFieldLength, !plain.contains("\n"),
              !raw.contains("]("), !plain.contains("://"), !plain.lowercased().hasPrefix("www."),
              BotAddress.matches(in: plain).isEmpty, !BotAddress.looksLikeIdentifier(plain) else { return nil }
        if field.name.lowercased().contains("version"), plain.first?.isNumber == true { return "v" + plain }
        // A bare count or amount ("3", "$50") reads as nothing without its name; it stays expanded-only.
        if !isDiscriminator(field.name), isBareNumber(plain) { return nil }
        return plain
    }

    static func isBareNumber(_ value: String) -> Bool {
        let digits = value.filter { !"$€£¥%+-−.,  ".contains($0) }
        return !digits.isEmpty && digits.allSatisfy(\.isNumber)
    }

    static func network(in fields: [MessageEmbed.Field]) -> BotExplorer? {
        let names: Set<String> = ["network", "chain", "blockchain"]
        return fields.lazy.filter { field in
            field.name.lowercased().split { !$0.isLetter }.contains { names.contains(String($0)) }
        }.compactMap { BotExplorer.match(String(MessageMarkdown.inline($0.value).characters)) }.first
    }
}
