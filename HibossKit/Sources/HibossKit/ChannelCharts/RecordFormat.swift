// Number and count wording for record charts and grouped rows: amounts from a template's unit and
// decimals ("$1,305.00", "3,206 s"), counts named by the template ("74 deploys"), "3 × Deploys".
// Exports RecordFormat. Dependencies: Foundation and the package catalog.
import Foundation

public enum RecordFormat {
    /// A thin space between a number and a suffix unit ("42 s").
    static let thinSpace = "\u{2009}"

    /// Currency symbols written before the number; any other unit follows it after a thin space.
    public static let prefixUnits: Set<String> = ["$", "€", "£", "¥"]

    /// `units` scaled by `decimals`, grouped for the locale. `$ € £ ¥` are prefixes; any other unit a suffix.
    public static func value(units: Int64, unit: String, decimals: Int, locale: Locale = .current) -> String {
        let places = max(0, min(decimals, 9))
        var magnitude = Decimal(units.magnitude)
        for _ in 0..<places { magnitude /= 10 }
        let number = magnitude.formatted(.number.precision(.fractionLength(places)).locale(locale))
        let sign = units < 0 ? "-" : ""
        let unit = unit.trimmingCharacters(in: .whitespaces)
        if unit.isEmpty { return sign + number }
        return prefixUnits.contains(unit) ? "\(sign)\(unit)\(number)" : "\(sign)\(number)\(thinSpace)\(unit)"
    }

    /// "74 deploys" / "1 deploy" when the name reads as an English plural (ends in "s"); otherwise
    /// the localized "74 events", so a name such as "Billing" never reads "74 billing".
    public static func count(_ count: Int, _ name: String, locale: Locale = .current) -> String {
        let noun = name.trimmingCharacters(in: .whitespaces).lowercased()
        guard noun.count > 1, noun.hasSuffix("s"), noun.allSatisfy({ $0.isASCII }) else {
            return kitL("\(count) events")
        }
        return "\(count.formatted(.number.locale(locale))) \(count == 1 ? String(noun.dropLast()) : noun)"
    }

    /// The grouped-row heading: "3 × Deploys".
    public static func times(_ count: Int, _ name: String) -> String {
        "\(count) × \(name)"
    }
}
