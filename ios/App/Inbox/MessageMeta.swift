// Localized message attributes displayed by the detail card.
// Unknown wire values retain a readable fallback.

import Foundation

enum MessageMeta {
    static func typeGlyph(_ raw: String?) -> (icon: String, label: String) {
        switch (raw ?? "").lowercased() {
        case "task_update": return ("checkmark.seal", String(localized: "Update"))
        case "approval_request": return ("checkmark.shield", String(localized: "Approval"))
        case "steer_command": return ("arrow.turn.up.right", String(localized: "Steer"))
        case "forwarded": return ("arrowshape.turn.up.forward", String(localized: "Forwarded"))
        case "text", "": return ("text.bubble", String(localized: "Message"))
        default:
            let label = (raw ?? String(localized: "Message")).replacingOccurrences(of: "_", with: " ").capitalized
            return ("tag", label)
        }
    }

    static func localizedPriorityName(_ raw: String) -> String {
        switch raw.lowercased() {
        case "critical": String(localized: "Critical")
        case "high": String(localized: "High")
        case "normal": String(localized: "Normal")
        case "low": String(localized: "Low")
        default: raw.capitalized
        }
    }

    static func localizedModeName(_ raw: String) -> String {
        switch raw.lowercased() {
        case "blocking": String(localized: "Blocking")
        case "async": String(localized: "Async")
        default: raw.capitalized
        }
    }

    static func localizedStatusName(_ raw: String) -> String {
        switch raw.lowercased() {
        case "delivered": String(localized: "Delivered")
        case "read": String(localized: "Read")
        case "sent": String(localized: "Sent")
        case "queued": String(localized: "Queued")
        case "pending": String(localized: "Pending")
        case "replied": String(localized: "Replied")
        case "expired": String(localized: "Expired")
        case "failed": String(localized: "Failed")
        case "resolved": String(localized: "Resolved")
        default: raw.capitalized
        }
    }
}
