// A channel template as GET /api/sessions/:id/templates lists it, and a recent message shape from
// GET …/templates/shapes. `updated_at` is kept as the server's string: PUT status "active" echoes it
// verbatim in `if_updated_at`. Exports ChannelTemplate, TemplateShape and TemplateExample.
// Dependencies: Foundation, TemplateSpec, ISODate, MessageEmbed.

import Foundation

public struct ChannelTemplate: Codable, Hashable, Identifiable, Sendable {
    public enum Status: String, Codable, Sendable, CaseIterable {
        case proposed, active, disabled

        /// List order: active, suggested, off.
        public var rank: Int {
            switch self {
            case .active: 0
            case .proposed: 1
            case .disabled: 2
            }
        }
    }

    public enum Source: String, Codable, Sendable {
        case ai, boss, agent
    }

    public let id: String
    public let name: String
    public let status: Status
    public let source: Source
    public let spec: TemplateSpec
    public let createdAt: String
    /// Echo this string unchanged as `if_updated_at` when activating.
    public let updatedAt: String
    /// Matching embeds in the channel's last 200 messages.
    public let seen: Int

    public var created: Date? { ISODate.parse(createdAt) }
    public var updated: Date? { ISODate.parse(updatedAt) }
    /// One version of this template: a new suggestion or an edit gets a new key.
    public var versionKey: String { "\(id)@\(updatedAt)" }

    public init(id: String, name: String, status: Status, source: Source, spec: TemplateSpec,
                createdAt: String, updatedAt: String, seen: Int = 0) {
        self.id = id
        self.name = name
        self.status = status
        self.source = source
        self.spec = spec
        self.createdAt = createdAt
        self.updatedAt = updatedAt
        self.seen = seen
    }

    public init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        id = try values.decode(String.self, forKey: .id)
        spec = try values.decode(TemplateSpec.self, forKey: .spec)
        name = try values.decodeIfPresent(String.self, forKey: .name) ?? spec.name
        status = try values.decode(Status.self, forKey: .status)
        source = try values.decodeIfPresent(Source.self, forKey: .source) ?? .boss
        createdAt = try values.decodeIfPresent(String.self, forKey: .createdAt) ?? ""
        updatedAt = try values.decode(String.self, forKey: .updatedAt)
        seen = try values.decodeIfPresent(Int.self, forKey: .seen) ?? 0
    }

    private enum CodingKeys: String, CodingKey {
        case id, name, status, source, spec, seen
        case createdAt = "created_at", updatedAt = "updated_at"
    }

    /// Active, then suggested, then off; creation order within each.
    public static func listOrder(_ templates: [ChannelTemplate]) -> [ChannelTemplate] {
        templates.enumerated().sorted { lhs, rhs in
            lhs.element.status.rank != rhs.element.status.rank
                ? lhs.element.status.rank < rhs.element.status.rank : lhs.offset < rhs.offset
        }.map(\.element)
    }
}

/// One message as the form reads it: the displayed title and field values.
public struct TemplateExample: Codable, Hashable, Sendable {
    public struct Field: Codable, Hashable, Sendable {
        public let name: String
        public let value: String

        public init(name: String, value: String) {
            self.name = name
            self.value = value
        }
    }

    public let title: String
    public let fields: [Field]
    /// When the message arrived; the shapes endpoint does not say.
    public let time: Date?

    public init(title: String, fields: [Field], time: Date? = nil) {
        self.title = title
        self.fields = fields
        self.time = time
    }

    /// A card from a channel message; nil for a text-only block.
    public init?(embed: MessageEmbed, time: Date?) {
        guard !embed.isTextOnly else { return nil }
        self.init(title: embed.title ?? "", fields: embed.fields.map { Field(name: $0.name, value: $0.value) },
                  time: embed.timestamp ?? time)
    }

    /// The value of `label` among the fields (labels compare trimmed and lowercased).
    public func field(_ label: String) -> String? {
        let key = TemplateLabel.normalized(label)
        return fields.first { TemplateLabel.normalized($0.name) == key }?.value
    }

    public var labels: [String] { fields.map { TemplateLabel.normalized($0.name) } }

    private enum CodingKeys: String, CodingKey { case title, fields }

    public init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        title = try values.decodeIfPresent(String.self, forKey: .title) ?? ""
        fields = try values.decodeIfPresent([Field].self, forKey: .fields) ?? []
        time = nil
    }

    public func encode(to encoder: Encoder) throws {
        var values = encoder.container(keyedBy: CodingKeys.self)
        try values.encode(title, forKey: .title)
        try values.encode(fields, forKey: .fields)
    }
}

/// A message shape seen in the channel's last 200 messages, grouped by sorted field labels.
public struct TemplateShape: Codable, Hashable, Identifiable, Sendable {
    public let titlePrefix: String
    public let labels: [String]
    public let count: Int
    public let example: TemplateExample

    public var id: String { "\(titlePrefix)\u{1F}\(labels.joined(separator: "\u{1F}"))" }

    public init(titlePrefix: String, labels: [String], count: Int, example: TemplateExample) {
        self.titlePrefix = titlePrefix
        self.labels = labels
        self.count = count
        self.example = example
    }
}

/// Field labels compare trimmed and lowercased, as the server stores them.
public enum TemplateLabel {
    public static func normalized(_ label: String) -> String {
        label.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }
}
