// Today’s large title and one localized line of counts.
// Dependencies: SwiftUI and the shared theme.

import SwiftUI

struct TodayHeader: View {
    let requestCount: Int
    let working: Int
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
                    if working > 0 || requestCount > 0 || allClear {
                        if requestCount > 0 || allClear || checking { Text(verbatim: "·") }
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
