// Splitting a displayed title into parts on literal separators, as the server does for a template's
// `title`, and the separators the form offers: only those that occur in the channel's own titles.
// Exports TemplateTitle. Dependencies: Foundation.

import Foundation

public enum TemplateTitle {
    /// Symbols the form may offer, in display order. Two spaces stand in for "|" in a title the
    /// server moved out of a single embed.
    public static let symbols = ["|", "—", "–", "-", ":", "·", "/", ",", "  "]

    /// Splits `title` at every occurrence of any separator, left to right; parts are trimmed.
    public static func parts(of title: String, separators: [String]) -> [String] {
        let separators = separators.filter { !$0.isEmpty }
        guard !separators.isEmpty else { return [title.trimmingCharacters(in: .whitespaces)] }
        var parts: [String] = []
        var rest = Substring(title)
        while let cut = separators.compactMap({ rest.range(of: $0) }).min(by: { $0.lowerBound < $1.lowerBound }) {
            parts.append(String(rest[..<cut.lowerBound]))
            rest = rest[cut.upperBound...]
        }
        parts.append(String(rest))
        return parts.map { $0.trimmingCharacters(in: .whitespaces) }
    }

    /// The separators found in `titles`, written as they occur: " | " when every occurrence has a
    /// space on both sides, else the bare symbol.
    public static func candidates(in titles: [String]) -> [String] {
        symbols.compactMap { symbol in
            let found = titles.filter { $0.contains(symbol) }
            guard !found.isEmpty else { return nil }
            if symbol == "  " { return symbol }
            let spaced = " \(symbol) "
            return found.allSatisfy { occurrences(of: symbol, in: $0) == occurrences(of: spaced, in: $0) }
                ? spaced : symbol
        }
    }

    /// The chip text for a separator: the symbol without its spaces; two spaces have a name.
    public static func display(_ separator: String) -> String {
        let trimmed = separator.trimmingCharacters(in: .whitespaces)
        return trimmed.isEmpty ? kitL("two spaces") : trimmed
    }

    private static func occurrences(of needle: String, in text: String) -> Int {
        text.components(separatedBy: needle).count - 1
    }
}
