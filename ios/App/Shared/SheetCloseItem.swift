// The close control of a sheet: a symbol at the leading edge, labelled "Close" for VoiceOver.
// Exports: SheetCloseItem.
// Dependencies: SwiftUI.

import SwiftUI

struct SheetCloseItem: ToolbarContent {
    let action: () -> Void

    var body: some ToolbarContent {
        ToolbarItem(placement: .topBarLeading) {
            Button("Close", systemImage: "xmark", action: action)
                .labelStyle(.iconOnly)
        }
    }
}
