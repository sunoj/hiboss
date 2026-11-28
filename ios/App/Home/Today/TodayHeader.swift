// Today’s large title and one localized line of counts.
// Dependencies: SwiftUI and the shared theme.

import SwiftUI

struct TodayHeader: View {
    let requestCount: Int
    let working: Int
    let missed: Int
    let allClear: Bool
    let firstRun: Bool
    let checking: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("Today").font(.largeTitle.bold()).accessibilityAddTraits(.isHeader)
            HStack(spacing: 4) {
                if firstRun { Text("No agents yet") }
                else if requestCount > 0 {
                    Text("\(String(requestCount)) need you").fontWeight(.semibold).foregroundStyle(Theme.ink)
                } else if allClear {
                    Text("All clear").fontWeight(.semibold).foregroundStyle(Theme.ink)
                } else if checking {
                    Text("Checking…")
                }
                if !firstRun {
                    if missed > 0 {
                        if requestCount > 0 || allClear || checking { Text(verbatim: "·") }
                        Text("\(String(missed)) missed")
                    }
                    if working > 0 || requestCount > 0 || allClear {
                        if requestCount > 0 || allClear || checking || missed > 0 { Text(verbatim: "·") }
                        Text("\(String(working)) working")
                    }
                }
            }
            .font(.subheadline).foregroundStyle(Theme.ink2).lineLimit(1)
            .frame(minHeight: 20, alignment: .leading)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// Today's header on a short container: below the threshold the date leaves the content for the
/// navigation subtitle, so the first decision starts higher. Keyed on size, never on device.
enum TodayHeaderLayout {
    /// Full container height, safe areas included, at or below which the header compacts.
    static let compactHeight: CGFloat = 700

    static func isCompact(containerHeight: CGFloat) -> Bool {
        containerHeight > 0 && containerHeight <= compactHeight
    }

    /// Whether the date moves: it needs both a short container and a navigation subtitle.
    static func movesDate(containerHeight: CGFloat) -> Bool {
        guard #available(iOS 26, *) else { return false }
        return isCompact(containerHeight: containerHeight)
    }
}
