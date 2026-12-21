// Finds hiboss-card fences exactly as MessageMarkdown.blocks and the server do
// (panel-runtime/fixtures/message-cards/fences.json), and replaces closed cards with a
// one-line placeholder for surfaces that show details as plain text.
// Exports MessageCardFences. Dependencies: Foundation and MessageCard.label.

import Foundation

public enum MessageCardFences {
    public static let info = "hiboss-card"

    public struct Fence: Equatable, Sendable {
        public let body: String
        public let startLine: Int
        /// nil when the details end inside the fence.
        public let endLine: Int?
    }

    static func lines(_ source: String) -> [String] {
        source.replacingOccurrences(of: "\r\n", with: "\n").components(separatedBy: .newlines)
    }

    /// The first word of a fence's info string, as MessageMarkdown reads it.
    static func infoWord(_ info: Substring) -> String {
        let words = info.trimmingCharacters(in: .whitespaces)
        return words.split(maxSplits: 1, whereSeparator: \.isWhitespace).first.map(String.init) ?? ""
    }

    public static func scan(_ source: String) -> [Fence] {
        let lines = lines(source)
        var fences: [Fence] = []
        var marker: String?
        var isCard = false
        var start = 0
        for (index, line) in lines.enumerated() {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if let open = marker {
                guard trimmed.hasPrefix(open) else { continue }
                if isCard { fences.append(Fence(body: lines[(start + 1)..<index].joined(separator: "\n"),
                                                startLine: start, endLine: index)) }
                marker = nil
            } else if trimmed.hasPrefix("```") || trimmed.hasPrefix("~~~") {
                marker = String(trimmed.prefix(3))
                isCard = infoWord(trimmed.dropFirst(3)) == info
                start = index
            }
        }
        if marker != nil, isCard {
            fences.append(Fence(body: lines[(start + 1)...].joined(separator: "\n"), startLine: start, endLine: nil))
        }
        return fences
    }

    /// The details with each closed card replaced by a localized `[Card: label]` line.
    public static func plainText(_ source: String) -> String {
        let fences = scan(source).filter { $0.endLine != nil }
        guard !fences.isEmpty else { return source }
        let lines = lines(source)
        var out: [String] = []
        var next = 0
        for fence in fences {
            out.append(contentsOf: lines[next..<fence.startLine])
            out.append(placeholder(MessageCard.label(fence.body)))
            next = (fence.endLine ?? lines.count - 1) + 1
        }
        out.append(contentsOf: lines[min(next, lines.count)...])
        return out.joined(separator: "\n")
    }

    public static func placeholder(_ label: String?) -> String {
        guard let label else { return "[\(kitL("Card"))]" }
        return "[\(kitL("Card")): \(label)]"
    }
}
