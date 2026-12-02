// Localized Box metadata used by iOS rows, details and viewer captions.
// Formats titles, attachments, sizes and relative timestamps.

import HibossKit
import Foundation

extension BoxItem {
    var provenanceLabel: String? {
        guard case let .agent(_, name) = author else { return nil }
        guard let name = name?.trimmingCharacters(in: .whitespacesAndNewlines), !name.isEmpty else {
            return String(localized: "Agents")
        }
        return String(localized: "Agents · \(name)")
    }

    var boxTitle: String {
        if let text, !text.isEmpty { return text }
        return url ?? note ?? kindLabel
    }

    var kindLabel: String {
        switch kind {
        case .link: String(localized: "Link")
        case .text: String(localized: "Text")
        case .image: String(localized: "Image")
        case .video: String(localized: "Video")
        case .file: String(localized: "File")
        }
    }

    var symbol: String {
        switch kind {
        case .link: "globe"
        case .text: "text.alignleft"
        case .image: "photo"
        case .video: "video"
        case .file: "doc"
        }
    }

    var authorLabel: String { provenanceLabel ?? String(localized: "Me") }

    var sizeLabel: String? {
        mediaBytes.map { ByteCountFormatter.string(fromByteCount: Int64($0), countStyle: .file) }
    }

    var formatLabel: String { mediaType ?? kindLabel }

    var durationLabel: String? {
        guard let durationMs else { return nil }
        let formatter = DateComponentsFormatter()
        formatter.allowedUnits = [.minute, .second]
        formatter.zeroFormattingBehavior = .pad
        return formatter.string(from: Double(durationMs) / 1000)
    }

    var relativeTime: String? {
        relativeTime(now: .now)
    }

    func relativeTime(now: Date, locale: Locale = .current, calendar: Calendar = .current) -> String? {
        guard let date = ISOTimestamp.date(from: createdAt) else { return nil }
        return RelativeTime.short(from: date, now: now, locale: locale, calendar: calendar)
    }

    var metadata: String {
        [kindLabel, sizeLabel, relativeTime, authorLabel, project]
            .compactMap { $0 }.joined(separator: " · ")
    }

    var summary: String? {
        kind == .link ? url.flatMap { URL(string: $0)?.host } : note
    }

    var fileExtension: String {
        ((text ?? "") as NSString).pathExtension.uppercased()
    }
}
