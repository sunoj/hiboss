// Formats message identity and supplemental content for iOS decision surfaces.
// The original session fields and message body remain available for inspection.
import Foundation
import HibossKit

enum MessagePresentation {
    static func clean(_ value: String?) -> String? {
        guard let value = value?.trimmingCharacters(in: .whitespacesAndNewlines), !value.isEmpty else {
            return nil
        }
        return value
    }

    /// Only complete path components can describe a branch embedded in a session label.
    static func additionalBranch(_ branch: String?, in title: String?) -> String? {
        guard let branch = clean(branch) else { return nil }
        let parts = (title ?? "").components(separatedBy: "/").map { clean($0) ?? "" }
        let suffix = branch.components(separatedBy: "/")
        return parts.suffix(suffix.count).elementsEqual(suffix) ? nil : branch
    }

    static func agentLine(agent: String?, host: String?, title: String) -> String? {
        let name = clean(agent)
        let machine = clean(host)
        let embedded = name?.split(separator: "@", maxSplits: 1).last.map(String.init)
        let duplicate = embedded?.caseInsensitiveCompare(machine ?? "") == .orderedSame
        let parts = [name == title ? nil : name, duplicate || machine == title ? nil : machine]
        return clean(parts.compactMap { $0 }.joined(separator: " · "))
    }
}

extension HistoryMessage {
    var detailNavigationTitle: String {
        MessagePresentation.clean(sessionLabel) ?? MessagePresentation.clean(project) ?? displayName
    }

    var supplementalContent: String? {
        let titleSource = MessagePresentation.clean(body)
        if let titleSource, titleSource == MessagePresentation.clean(content) {
            return MessageText(body: titleSource, content: nil).content
        }
        return messageText.content
    }
}
