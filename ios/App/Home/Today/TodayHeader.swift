// One localized line of counts, under a large title where the navigation bar does not carry it.
// Dependencies: SwiftUI and the shared theme.

import SwiftUI

struct TodayHeader: View {
    let requestCount: Int
    let working: Int
    let allClear: Bool
    let firstRun: Bool
    let checking: Bool
    let showsTitle: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            if showsTitle { Text("Today").font(.largeTitle.bold()).accessibilityAddTraits(.isHeader) }
            HStack(spacing: 4) {
                if firstRun { Text("No agents yet") }
                else if requestCount > 0 {
                    Text("\(String(requestCount)) need you").fontWeight(.semibold).foregroundStyle(Theme.ink)
                } else if allClear {
                    Text("All clear").fontWeight(.semibold).foregroundStyle(Theme.ink)
                } else if checking {
                    Text("Checking…")
                }
                if !firstRun, working > 0 {
                    if requestCount > 0 || allClear || checking { Text(verbatim: "·") }
                    Text("\(String(working)) working")
                }
            }
            .font(.subheadline).foregroundStyle(Theme.ink2).lineLimit(1)
            .frame(minHeight: 20, alignment: .leading)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
