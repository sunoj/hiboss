// Classifies one integration message as a fill, an alert or a status event.
// Exports BotEventKind, BotSeverity and BotChannelClass (the server's `metadata.channel`) plus the
// client fallback for messages stored before the server stamped a class.
// Dependencies: Foundation and MessageEmbed; mirrors server/src/integrations/channel-class.ts.

import Foundation

public enum BotEventKind: String, Codable, CaseIterable, Sendable {
    case fill, alert, status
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

    public init(kind: BotEventKind, severity: BotSeverity? = nil, suppressed: Bool = false) {
        self.kind = kind
        self.severity = severity
        self.suppressed = suppressed
    }

    public init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        kind = try values.decode(BotEventKind.self, forKey: .kind)
        severity = try? values.decodeIfPresent(BotSeverity.self, forKey: .severity)
        suppressed = (try? values.decodeIfPresent(Bool.self, forKey: .suppressed)) == true
    }

    private enum CodingKeys: String, CodingKey { case kind, severity, suppressed }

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
