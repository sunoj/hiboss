// Reading a displayed number the way the server totals it: a signed decimal with an optional
// currency symbol before it or a short unit after it ("$49.00", "42 s", "-1,250.5 ms"), scaled to an
// integer by the template's decimals. Exports TemplateNumber. Dependencies: Foundation.

import Foundation

public enum TemplateNumber {
    public struct Format: Equatable, Sendable {
        public let unit: String
        public let decimals: Int
    }

    // Matching never mutates the regex, so one shared instance is safe across threads.
    nonisolated(unsafe) private static let pattern = /^\s*([+\-−]?)\s*([$€£¥]?)\s*([+\-−]?)\s*(\d[\d,]*(?:\.\d+)?)\s*([^\d\s.,+\-−]{0,8})\s*$/

    /// `text` as an integer scaled by `decimals` (rounded half away from zero); nil when it is not
    /// a number.
    public static func units(of text: String, decimals: Int) -> Int64? {
        guard let match = text.wholeMatch(of: pattern) else { return nil }
        let digits = match.output.4.replacingOccurrences(of: ",", with: "")
        guard var number = Decimal(string: digits, locale: Locale(identifier: "en_US_POSIX")) else { return nil }
        for _ in 0..<max(0, min(decimals, 9)) { number *= 10 }
        var rounded = Decimal()
        NSDecimalRound(&rounded, &number, 0, .plain)
        let negative = !match.output.1.isEmpty && match.output.1 != "+"
            || !match.output.3.isEmpty && match.output.3 != "+"
        let magnitude = NSDecimalNumber(decimal: rounded)
        guard magnitude.compare(NSDecimalNumber(value: Int64.max)) != .orderedDescending else { return nil }
        return negative ? -magnitude.int64Value : magnitude.int64Value
    }

    /// The unit and decimal places a sample shows: "$49.00" → ("$", 2), "42 s" → ("s", 0).
    public static func format(of text: String) -> Format? {
        guard let match = text.wholeMatch(of: pattern) else { return nil }
        let digits = String(match.output.4)
        let decimals = digits.firstIndex(of: ".").map { digits.distance(from: $0, to: digits.endIndex) - 1 } ?? 0
        let unit = match.output.2.isEmpty ? String(match.output.5) : String(match.output.2)
        return Format(unit: String(unit.prefix(ChannelTemplateLimits.unitLength)),
                      decimals: min(decimals, ChannelTemplateLimits.decimals.upperBound))
    }

    /// True when `text` reads as a number.
    public static func isNumber(_ text: String) -> Bool { text.wholeMatch(of: pattern) != nil }
}
