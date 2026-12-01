// Classifies one integration message as a record (a tracked event), an alert or a status event.
// Exports BotEventKind, BotSeverity and BotChannelClass (the server's `metadata.channel`) plus the
// client fallback for messages stored before the server stamped a class.
// Dependencies: Foundation, MessageEmbed, BotRecordStamp; mirrors server/src/integrations/channel-class.ts.

import Foundation

public enum BotEventKind: String, Codable, CaseIterable, Sendable {
    case record, alert, status

    /// Messages stamped "fill" on 2026-11-30, before records replaced it, read as status.
    public init(from decoder: Decoder) throws {
        let raw = try decoder.singleValueContainer().decode(String.self)
        guard let kind = raw == "fill" ? .status : Self(rawValue: raw) else {
            throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: raw))
        }
        self = kind
    }
}

public enum BotSeverity: String, Codable, Comparable, Sendable {
    case warning, critical

    private var rank: Int { self == .warning ? 1 : 2 }
    public static func < (lhs: Self, rhs: Self) -> Bool { lhs.rank < rhs.rank }
}

public struct BotChannelClass: Codable, Equatable, Sendable {
    public let kind: BotEventKind
    public let severity: BotSeverity?
    /// The sender asked Discord not to notify: the message never pushes.
    public let suppressed: Bool
    /// One entry per embed that matched an active template; empty unless `kind == .record`.
    public let records: [BotRecordStamp]

    public init(kind: BotEventKind, severity: BotSeverity? = nil, suppressed: Bool = false,
                records: [BotRecordStamp] = []) {
        self.kind = kind
        self.severity = severity
        self.suppressed = suppressed
        self.records = records
    }

    public init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        kind = try values.decode(BotEventKind.self, forKey: .kind)
        severity = try? values.decodeIfPresent(BotSeverity.self, forKey: .severity)
        suppressed = (try? values.decodeIfPresent(Bool.self, forKey: .suppressed)) == true
        records = (try? values.decodeIfPresent([BotRecordStamp].self, forKey: .records)) ?? []
    }

    public func encode(to encoder: Encoder) throws {
        var values = encoder.container(keyedBy: CodingKeys.self)
        try values.encode(kind, forKey: .kind)
        try values.encodeIfPresent(severity, forKey: .severity)
        try values.encode(suppressed, forKey: .suppressed)
        if !records.isEmpty { try values.encode(records, forKey: .records) }
    }

    private enum CodingKeys: String, CodingKey { case kind, severity, suppressed, records }

    /// The client fallback for a message without a stamped class. The worst card colour wins;
    /// a message without a card is an alert only when its priority is high or critical.
    public static func classify(cards: [MessageEmbed], priority: String) -> BotChannelClass {
        guard !cards.isEmpty else {
            switch priority.lowercased() {
            case "critical": return BotChannelClass(kind: .alert, severity: .critical)
            case "high": return BotChannelClass(kind: .alert, severity: .warning)
            default: return BotChannelClass(kind: .status)
            }
        }
        let severity = cards.compactMap { severity(ofColor: $0.color) }.max()
        return BotChannelClass(kind: severity == nil ? .status : .alert, severity: severity)
    }

    /// Red hues (340°–20°) are critical, amber to yellow (20°–60°) a warning; greys and dark colours none.
    public static func severity(ofColor color: Int?) -> BotSeverity? {
        guard let color else { return nil }
        let r = Double((color >> 16) & 0xff) / 255
        let g = Double((color >> 8) & 0xff) / 255
        let b = Double(color & 0xff) / 255
        let high = max(r, g, b)
        let delta = high - min(r, g, b)
        if high < 0.25 || delta / high < 0.35 { return nil }
        let sector: Double
        if high == r {
            sector = ((g - b) / delta).truncatingRemainder(dividingBy: 6)
        } else if high == g {
            sector = (b - r) / delta + 2
        } else {
            sector = (r - g) / delta + 4
        }
        let hue = (sector * 60 + 360).truncatingRemainder(dividingBy: 360)
        if hue >= 340 || hue < 20 { return .critical }
        if hue < 60 { return .warning }
        return nil
    }
}
