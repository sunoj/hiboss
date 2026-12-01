// A channel template's spec (version 1), the JSON the server validates on write: which messages it
// matches (a literal title prefix plus field labels), optional named title parts, the fields that
// identify one event, the split-by field, the number to total and the row columns.
// Exports TemplateSpec. Encoding writes the server's own keys, so a decoded spec round-trips.
// Dependencies: Foundation.

import Foundation

public struct TemplateSpec: Codable, Hashable, Sendable {
    public struct Match: Codable, Hashable, Sendable {
        public var titlePrefix: String
        /// Labels that must all be present; the server lowercases them.
        public var fields: [String]

        public init(titlePrefix: String, fields: [String]) {
            self.titlePrefix = titlePrefix
            self.fields = fields
        }

        public init(from decoder: Decoder) throws {
            let values = try decoder.container(keyedBy: CodingKeys.self)
            titlePrefix = try values.decodeIfPresent(String.self, forKey: .titlePrefix) ?? ""
            fields = try values.decodeIfPresent([String].self, forKey: .fields) ?? []
        }

        private enum CodingKeys: String, CodingKey { case titlePrefix, fields }
    }

    /// Splits the title on any of the separators and names the parts in order; `_` ignores a part.
    public struct Title: Codable, Hashable, Sendable {
        public static let ignored = "_"
        public var separators: [String]
        public var names: [String]

        public init(separators: [String], names: [String]) {
            self.separators = separators
            self.names = names
        }
    }

    public struct Value: Codable, Hashable, Sendable {
        public var field: String
        /// A display string: `$ € £ ¥` go before the number, anything else after it.
        public var unit: String
        public var decimals: Int

        public init(field: String, unit: String = "", decimals: Int = 0) {
            self.field = field
            self.unit = unit
            self.decimals = decimals
        }

        public init(from decoder: Decoder) throws {
            let values = try decoder.container(keyedBy: CodingKeys.self)
            field = try values.decode(String.self, forKey: .field)
            unit = try values.decodeIfPresent(String.self, forKey: .unit) ?? ""
            decimals = try values.decodeIfPresent(Int.self, forKey: .decimals) ?? 0
        }

        private enum CodingKeys: String, CodingKey { case field, unit, decimals }
    }

    public static let currentVersion = 1

    public var version: Int
    public var name: String
    public var match: Match
    public var title: Title?
    /// Empty: every message counts (the server keys on message id plus embed index).
    public var identity: [String]
    public var series: String?
    /// Nil: the template only counts events.
    public var value: Value?
    public var columns: [String]

    public init(version: Int = TemplateSpec.currentVersion, name: String, match: Match, title: Title? = nil,
                identity: [String] = [], series: String? = nil, value: Value? = nil, columns: [String] = []) {
        self.version = version
        self.name = name
        self.match = match
        self.title = title
        self.identity = identity
        self.series = series
        self.value = value
        self.columns = columns
    }

    public init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        version = try values.decodeIfPresent(Int.self, forKey: .version) ?? Self.currentVersion
        name = try values.decode(String.self, forKey: .name)
        match = try values.decode(Match.self, forKey: .match)
        title = try values.decodeIfPresent(Title.self, forKey: .title)
        identity = try values.decodeIfPresent([String].self, forKey: .identity) ?? []
        series = try values.decodeIfPresent(String.self, forKey: .series)
        value = try values.decodeIfPresent(Value.self, forKey: .value)
        columns = try values.decodeIfPresent([String].self, forKey: .columns) ?? []
    }

    private enum CodingKeys: String, CodingKey {
        case version, name, match, title, identity, series, value, columns
    }

    /// The encoded size the server's 2 KiB limit applies to.
    public var encodedSize: Int {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        return (try? encoder.encode(self).count) ?? Int.max
    }
}
