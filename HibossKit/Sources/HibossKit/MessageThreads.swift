// Shared history threads and derived decision outcomes for the native clients.
// Exports: MessageThread and ThreadOutcome; replies retain server order.
// Dependencies: Foundation and the HistoryMessage domain contract.

import Foundation

public struct MessageThread: Identifiable, Equatable, Sendable {
    public let message: HistoryMessage
    public let replies: [HistoryMessage]
    /// Every non-root member in chronological order; equal dates retain input order.
    public let entries: [HistoryMessage]

    public var id: MessageID { message.id }
    public var isBoss: Bool { message.direction == "boss_to_agent" }

    public init(message: HistoryMessage, replies: [HistoryMessage] = [],
                entries: [HistoryMessage]? = nil) {
        self.message = message
        self.replies = replies
        self.entries = Self.chronological(entries ?? replies)
    }

    public static func fold(_ history: [HistoryMessage]) -> [MessageThread] {
        let indices = Dictionary(history.indices.lazy.map { (history[$0].id.rawValue, $0) },
                                 uniquingKeysWith: { first, _ in first })
        var members: [String: [HistoryMessage]] = [:]
        let roots = rootIDs(history) { indices[$0].map { history[$0] } }
        for (message, root) in zip(history, roots) {
            if root != message.id.rawValue { members[root, default: []].append(message) }
        }
        return zip(history, roots).compactMap { message, root in
            guard root == message.id.rawValue else { return nil }
            let entries = members[message.id.rawValue] ?? []
            return MessageThread(message: message,
                                 replies: entries.filter { $0.direction == "boss_to_agent" },
                                 entries: entries)
        }
    }

    private enum Ancestry {
        case root(String)
        case cyclic
    }

    // Resolve each chain once per snapshot. A cycle has no common root, including for its descendants.
    static func rootIDs(_ history: [HistoryMessage], lookup: (String) -> HistoryMessage?) -> [String] {
        var resolved: [String: Ancestry] = [:]
        return history.map { message in
            let id = message.id.rawValue
            guard message.replyTo != nil else { return id }
            // A duplicate row may have a different parent. Only the first row defines shared ancestry.
            let canonical = lookup(id)?.replyTo == message.replyTo
            var path: Set<String> = []
            var current = message
            let result: Ancestry
            while true {
                let key = current.id.rawValue
                if canonical, let cached = resolved[key] {
                    result = cached
                    break
                }
                guard let parent = current.replyTo, let next = lookup(parent) else {
                    result = .root(key)
                    break
                }
                guard path.insert(key).inserted else {
                    result = .cyclic
                    break
                }
                current = next
            }
            if canonical {
                for key in path { resolved[key] = result }
            }
            switch result {
            case .root(let root): return root
            case .cyclic: return id
            }
        }
    }

    private static func chronological(_ messages: [HistoryMessage]) -> [HistoryMessage] {
        guard messages.count > 1 else { return messages }
        let dates = messages.map { replyDate($0) ?? .distantPast }
        return messages.indices.sorted { dates[$0] < dates[$1] }.map { messages[$0] }
    }

    public var newestReply: HistoryMessage? {
        guard replies.count > 1 else { return replies.first }
        var newest = replies[0]
        var newestDate = Self.replyDate(newest) ?? .distantPast
        for reply in replies.dropFirst() {
            let date = Self.replyDate(reply) ?? .distantPast
            if date > newestDate {
                newestDate = date
                newest = reply
            }
        }
        return newest
    }

    private static func replyDate(_ reply: HistoryMessage) -> Date? {
        ISODate.parse(reply.createdAt)
            ?? ISODate.parse(reply.createdAt.replacingOccurrences(of: " ", with: "T") + "Z")
    }

    public var outcome: ThreadOutcome { outcome(at: .now) }

    public func outcome(at now: Date) -> ThreadOutcome {
        guard message.direction == "agent_to_boss", !message.options.isEmpty else { return .none }
        if let reply = newestReply {
            return ThreadOutcome(reply: reply, options: message.options,
                                 optionsExpired: message.metadata?.isExpired == true)
        }
        if message.metadata?.isExpired == true {
            let option = message.defaultOption?.trimmingCharacters(in: .whitespacesAndNewlines)
            return .autoSelected(option: option.flatMap { $0.isEmpty ? nil : $0 })
        }
        guard message.status != "expired",
              message.expirationDate.map({ $0 > now }) ?? true else { return .expired }
        guard message.status != "replied" else { return .none }
        return .open
    }
}

public enum ThreadOutcome: Equatable, Sendable {
    case open
    case chosen(option: String, source: String?)
    case autoSelected(option: String?)
    case replied(text: String, source: String?)
    /// The boss closed the ask without choosing an option.
    case dismissed(reason: DismissReason, source: String?)
    case expired
    case none

    public init(reply: HistoryMessage, options: [String] = [], optionsExpired: Bool = false) {
        let text = reply.body.trimmingCharacters(in: .whitespacesAndNewlines)
        if let reason = reply.metadata?.dismissed {
            self = .dismissed(reason: reason, source: reply.metadata?.source)
        } else if reply.metadata?.isAutoDefault == true || optionsExpired {
            self = .autoSelected(option: text.isEmpty ? nil : text)
        } else if options.contains(where: { $0.trimmingCharacters(in: .whitespacesAndNewlines) == text }) {
            self = .chosen(option: text, source: reply.metadata?.source)
        } else {
            self = .replied(text: text, source: reply.metadata?.source)
        }
    }
}
