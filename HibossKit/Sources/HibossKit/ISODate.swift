// Memoized parsing of server timestamps (ISO 8601 or SQLite UTC) read on every render.
// Exports: ISODate.parse — each distinct string is parsed once per process — and ISODate.string.
// Dependencies: Foundation (date formatters parse thread-safely; NSCache is too).

import Foundation

public enum ISODate {
    // NSCache and ISO8601DateFormatter are documented thread-safe, so shared statics are sound.
    nonisolated(unsafe) private static let cache: NSCache<NSString, NSDate> = {
        let cache = NSCache<NSString, NSDate>()
        cache.countLimit = 20_000
        return cache
    }()
    /// Sentinel for strings that do not parse, so failures are not retried per render.
    nonisolated(unsafe) private static let invalid = NSDate(timeIntervalSince1970: -.greatestFiniteMagnitude)
    nonisolated(unsafe) private static let fractional: ISO8601DateFormatter = {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return formatter
    }()
    nonisolated(unsafe) private static let whole: ISO8601DateFormatter = {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime]
        return formatter
    }()

    nonisolated(unsafe) private static let sqlite: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(identifier: "UTC")
        formatter.dateFormat = "yyyy-MM-dd HH:mm:ss"
        return formatter
    }()

    /// `2026-09-30T08:00:00.000Z`, the form the server returns.
    public static func string(from date: Date) -> String { fractional.string(from: date) }

    /// Parses `2026-09-30T08:00:00Z`, with or without fractional seconds, and SQLite's
    /// `2026-09-30 08:00:00`, which the server stores in UTC.
    public static func parse(_ value: String?) -> Date? {
        guard let value, !value.isEmpty else { return nil }
        let key = value as NSString
        if let hit = cache.object(forKey: key) { return hit === invalid ? nil : hit as Date }
        let parsed = parseOnce(value)
        cache.setObject(parsed.map { $0 as NSDate } ?? invalid, forKey: key)
        return parsed
    }

    public static func format(_ date: Date) -> String {
        whole.string(from: date)
    }

    /// One attempt per string: a failed ICU parse costs as much as a successful one, and
    /// heartbeats bring many new strings at once.
    private static func parseOnce(_ value: String) -> Date? {
        if value.utf8.dropFirst(10).first == UInt8(ascii: " ") { return sqlite.date(from: value) }
        if value.utf8.contains(UInt8(ascii: ".")) { return fractional.date(from: value) }
        return whole.date(from: value)
    }
}
