// Keyed choices for message detail and transcript decisions, with shared ticket styling.
// Dependencies: SwiftUI, HibossKit, DecisionTiming, and DecisionTicketOption.

import HibossKit
import SwiftUI

struct DecisionOptions: View {
    let options: [String]
    var metadata: MessageMetadata? = nil
    let timing: DecisionTiming
    var submitting: String?
    var locksControls = true
    let onChoose: (String) -> Void

    var body: some View {
        DecisionTicketOptionStack {
            ForEach(Array(options.enumerated()), id: \.offset) { index, option in
                let choice = option.trimmingCharacters(in: .whitespacesAndNewlines)
                DecisionTicketOption(key: DecisionTicketOption.key(at: index), option: choice,
                                     detail: metadata?.optionDescription(for: choice),
                                     isDefault: timing.isAutoDefault(choice), submitting: submitting == choice) {
                    onChoose(choice)
                }
            }
        }
        .disabled(submitting != nil && locksControls)
    }
}

/// Native buttons retain their ideal width until a row runs out of room.
struct DecisionOptionFlow: Layout {
    var layoutDirection: LayoutDirection = .leftToRight

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let frames = frames(proposal: proposal, subviews: subviews)
        return CGSize(width: proposal.width ?? frames.map(\.maxX).max() ?? 0,
                      height: frames.map(\.maxY).max() ?? 0)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let frames = frames(proposal: ProposedViewSize(width: bounds.width, height: nil), subviews: subviews)
        for (subview, frame) in zip(subviews, frames) {
            let x = layoutDirection == .rightToLeft ? bounds.width - frame.maxX : frame.minX
            subview.place(at: CGPoint(x: bounds.minX + x, y: bounds.minY + frame.minY),
                          anchor: .topLeading, proposal: ProposedViewSize(frame.size))
        }
    }

    private func frames(proposal: ProposedViewSize, subviews: Subviews) -> [CGRect] {
        let width = proposal.width ?? .infinity
        let sizes = subviews.map { subview in
            let ideal = subview.sizeThatFits(.unspecified)
            return subview.sizeThatFits(ProposedViewSize(width: min(ideal.width, width), height: nil))
        }
        return Self.frames(sizes: sizes, width: width)
    }

    static func frames(sizes: [CGSize], width: CGFloat, spacing: CGFloat = Space.xs) -> [CGRect] {
        var frames: [CGRect] = []
        var x: CGFloat = 0
        var y: CGFloat = 0
        var rowHeight: CGFloat = 0
        var rowStart = 0
        for size in sizes {
            let itemWidth = min(size.width, width)
            if x > 0 && x + itemWidth > width {
                for index in rowStart..<frames.count { frames[index].size.height = rowHeight }
                y += rowHeight + spacing
                x = 0
                rowHeight = 0
                rowStart = frames.count
            }
            frames.append(CGRect(x: x, y: y, width: itemWidth, height: size.height))
            rowHeight = max(rowHeight, size.height)
            x += itemWidth + spacing
        }
        for index in rowStart..<frames.count { frames[index].size.height = rowHeight }
        return frames
    }
}

// Secondary plain text shared by resolved options and image comparisons.
// Dependencies: SwiftUI semantic caption and Theme secondary label colour.
struct OptionDescriptionText: View {
    let text: String?

    var body: some View {
        if let text {
            Text(verbatim: text).font(.caption).foregroundStyle(Theme.ink2)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

struct AskDismissMenu: View {
    let message: HistoryMessage
    @ObservedObject var store: InboxStore
    @State private var failure: String?

    var body: some View {
        if message.isPendingDecision, message.type != "channel_create_request",
           message.metadata?.source != "webhook", message.metadata?.form == nil,
           store.answerability(for: message.id) == .open {
            Menu {
                ForEach(DismissReason.allCases, id: \.rawValue) { reason in
                    Button {
                        Task {
                            failure = await store.replyWithFeedback(reason.outcomeTitle, dismiss: reason,
                                                                    to: message.id)
                        }
                    } label: { Text(verbatim: reason.label) }
                }
            } label: {
                Text(verbatim: DismissReason.menuTitle)
                    .font(.subheadline).frame(minHeight: ControlMetric.minTap)
            }
            .tint(Theme.ink2)
            .disabled(store.replying[message.id] != nil)
            .accessibilityIdentifier("ask-dismiss")
            if let failure { Text(verbatim: failure).font(.footnote).foregroundStyle(Theme.warn) }
        }
    }
}
