// Toolbar action that resumes live following and shows the pending event count.
// Used by both navigation bars and the folded Duo rail.

import SwiftUI

struct JumpToLiveButton: View {
    /// Events that arrived while the reader was scrolled away.
    let pending: Int
    let newestAtTop: Bool
    let action: () -> Void

    private var title: String {
        pending > 0 ? String(localized: "Jump to live (\(pending))") : String(localized: "Jump to live")
    }

    var body: some View {
        Button(action: action) {
            Image(systemName: newestAtTop ? "arrow.up.to.line" : "arrow.down.to.line")
                .frame(minWidth: 44, minHeight: 44)
        }
        .badge(pending)
        .accessibilityLabel(Text(verbatim: title))
        .accessibilityIdentifier("jump-to-live")
    }
}
