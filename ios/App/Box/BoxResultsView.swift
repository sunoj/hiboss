// Native sectioned grid for Box results, with one column at accessibility text sizes.
// Exports BoxResultsView, with a recent-items section and pagination.
// Dependencies: SwiftUI, HibossKit and the shared theme.

import HibossKit
import SwiftUI

struct BoxResultsView<Header: View, Row: View, Footer: View>: View {
    let items: [BoxItem]
    let searching: Bool
    @ViewBuilder let header: () -> Header
    @ViewBuilder let row: (BoxItem) -> Row
    @ViewBuilder let footer: () -> Footer
    @Environment(\.dynamicTypeSize) private var textSize

    private var columns: [GridItem] {
        Array(repeating: GridItem(.flexible(), spacing: Space.s, alignment: .top),
              count: searching || textSize.isAccessibilitySize ? 1 : 2)
    }

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: Space.m) {
                header()
                if !items.isEmpty {
                    Section {
                        LazyVGrid(columns: columns, spacing: Space.s) {
                            ForEach(items) { row($0) }
                        }
                    } header: {
                        if !searching { Text("Recent").font(.headline).accessibilityAddTraits(.isHeader) }
                    }
                }
                footer()
                    .frame(maxWidth: .infinity)
            }
            .padding(.horizontal, Space.m)
            .padding(.vertical, Space.s)
        }
        .accessibilityIdentifier("box-grid")
    }
}
