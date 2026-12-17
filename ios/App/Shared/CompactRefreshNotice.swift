// Compact refresh feedback for cached native surfaces: one reserved row that wraps when the text needs it.
// Exports CompactRefreshNotice; delayed progress and escalation stay inside the status row.
// Dependencies: SwiftUI, PendingTiming, RetryButton, and semantic Theme roles.

import HibossKit
import SwiftUI

struct CompactRefreshNotice: View {
    let isRefreshing: Bool
    var error: String? = nil
    let title: String
    /// A second line the notice keeps visible, such as the age of the data it is waiting to replace.
    var detail: String? = nil
    var source: PendingNoticeSource? = nil
    var onRetry: (() async -> Void)? = nil
    var statusIdentifier = "refresh-status"
    var retryIdentifier = "pending-retry"
    var retryTitle: LocalizedStringKey = "Retry"
    /// For surfaces that already show refresh progress: the row appears only at escalation.
    var revealsWhenSlow = false
    @ScaledMetric(relativeTo: .footnote) private var rowHeight: CGFloat = 44
    @State private var visible = false
    @State private var slow = false

    private var active: Bool { error != nil || (isRefreshing && (revealsWhenSlow ? slow : visible)) }

    var body: some View {
        // Reserves one row while hidden; a wrapped notice grows past it instead of truncating.
        ZStack {
            Color.clear.frame(height: rowHeight)
            if active { notice }
        }
        .allowsHitTesting(active)
        .task(id: isRefreshing) {
            visible = false
            slow = false
            guard isRefreshing else { return }
            do {
                try await Task.sleep(for: PendingTiming.revealDelay)
                visible = true
                try await Task.sleep(for: PendingTiming.escalationDelay)
                slow = true
            } catch { return }
        }
    }

    private var notice: some View {
        HStack(spacing: 8) {
            ProgressView().opacity(isRefreshing && visible && error == nil && !slow ? 1 : 0)
                .accessibilityHidden(!isRefreshing || !visible || error != nil || slow)
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: error ?? (slow
                    ? (source?.slowTitle ?? title + " " + PendingNoticeSource.refresh.slowTitle) : title))
                    .font(.footnote).foregroundStyle(Theme.ink2)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier(statusIdentifier)
                if let detail {
                    Text(verbatim: detail).font(.caption).foregroundStyle(Theme.ink2)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityIdentifier(statusIdentifier + "-detail")
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if let onRetry {
                RetryButton(title: retryTitle, compact: true, action: onRetry)
                    .accessibilityIdentifier(retryIdentifier)
                    .opacity(error != nil || slow ? 1 : 0)
                    .allowsHitTesting(error != nil || slow)
                    .accessibilityHidden(error == nil && !slow)
            }
        }
        .padding(.horizontal, 12)
        .frame(minHeight: rowHeight)
        // Sideways the slab stays in the content column, never under a side rail (the Duo's).
        .background(.bar, ignoresSafeAreaEdges: .bottom)
    }

}
