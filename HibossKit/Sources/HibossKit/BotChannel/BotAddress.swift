// Finds EVM addresses and transaction hashes in bot text and shortens them for display.
// Exports BotAddress: detection, the "top up <address>" reading, middle truncation, spoken label.
// Dependencies: Foundation regular expressions only.

import Foundation

public struct BotAddress: Hashable, Sendable, Identifiable {
    public enum Kind: String, Sendable { case address, transaction }

    public let value: String
    public let kind: Kind
    public var id: String { value.lowercased() }

    public init(value: String, kind: Kind) {
        self.value = value
        self.kind = kind
    }

    /// `0x5EED…FEE1`: the first 6 and the last 4 characters.
    public var short: String { "\(value.prefix(6))…\(value.suffix(4))" }

    /// The last four characters, which VoiceOver reads instead of the whole value.
    public var ending: String { String(value.suffix(4)) }

    public var accessibilityLabel: String {
        kind == .transaction ? kitL("Transaction ending \(ending)") : kitL("Address ending \(ending)")
    }

    /// Every distinct address and transaction hash in `text`, in order of first appearance.
    public static func find(in text: String) -> [BotAddress] {
        var seen = Set<String>()
        return matches(in: text).compactMap { match in
            seen.insert(match.address.id).inserted ? match.address : nil
        }
    }

    /// The address named right after "top up" ("top up 0x…", "top-up: `0x…`"), if any.
    public static func topUp(in text: String) -> BotAddress? {
        let pattern = /(?i)top[\s-]?up[\s:`*\[]{1,4}(0x[0-9a-f]{40})(?![0-9a-f])/
        guard let match = text.firstMatch(of: pattern) else { return nil }
        return BotAddress(value: String(match.1), kind: .address)
    }

    /// Whether the whole of `text` reads as an identifier (address, hash or long hex) rather than words.
    static func looksLikeIdentifier(_ text: String) -> Bool {
        text.wholeMatch(of: /(?i)0x[0-9a-f]{16,}|[0-9a-f]{32,}|[1-9A-HJ-NP-Za-km-z]{32,}/) != nil
    }

    struct Match {
        let address: BotAddress
        let range: Range<String.Index>
    }

    /// Hex runs of exactly 40 (address) or 64 (transaction) digits after `0x`.
    static func matches(in text: String) -> [Match] {
        text.matches(of: /0x[0-9a-fA-F]+/).compactMap { match in
            let digits = match.output.count - 2
            if match.range.lowerBound > text.startIndex,
               text[text.index(before: match.range.lowerBound)].isLetter || text[text.index(before: match.range.lowerBound)].isNumber {
                return nil
            }
            let kind: Kind? = digits == 40 ? .address : digits == 64 ? .transaction : nil
            return kind.map { Match(address: BotAddress(value: String(match.output), kind: $0), range: match.range) }
        }
    }
}
