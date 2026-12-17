// Native Distribution: the hero count ("9 of 19 boxes"), one segmented bar in the segments'
// tones, and a legend that names each count; a warning or danger count is stressed in its tone.
// Exports: PanelNativeDistribution inside HibossKit.
// Dependencies: SwiftUI, PanelDistributionModel and PanelDisplayStyle.

import SwiftUI

struct PanelNativeDistribution: View {
    let model: PanelDistributionModel

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(verbatim: model.heroText).font(PanelStyle.hero).monospacedDigit()
                Text(verbatim: model.heroCaption).font(PanelStyle.cell).foregroundStyle(.secondary)
                Spacer(minLength: 8)
                Text(verbatim: model.label).font(PanelStyle.caption).foregroundStyle(.secondary)
            }
            bar.frame(height: 10)
            PanelFlowLayout(spacing: 14, lineSpacing: 6) {
                ForEach(model.segments) { segment in legend(segment) }
            }
        }
        .panelFigure()
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(model.label)
        .accessibilityValue(model.accessibilityText)
    }

    private var bar: some View {
        let shown = model.segments.filter { $0.value > 0 }
        let total = model.total
        return GeometryReader { proxy in
            let gaps = CGFloat(max(0, shown.count - 1)) * 2
            HStack(spacing: 2) {
                ForEach(shown) { segment in
                    Rectangle().fill(segment.tone.color)
                        .frame(width: max(2, (proxy.size.width - gaps) * segment.value / max(total, 1)))
                }
            }
        }
        .background(PanelStyle.track)
        .clipShape(Capsule())
    }

    private func legend(_ segment: PanelDistributionModel.Segment) -> some View {
        let stressed = segment.value > 0 && (segment.tone == .warning || segment.tone == .danger)
        return HStack(spacing: 5) {
            Circle().fill(segment.tone.color).frame(width: 7, height: 7)
            Text(verbatim: "\(segment.value.formatted()) \(segment.label)")
                .font(stressed ? PanelStyle.caption.weight(.semibold) : PanelStyle.caption)
                .foregroundStyle(stressed ? segment.tone.text : .secondary)
        }
    }
}

/// Lays its children out in rows, wrapping to a new row when the next one does not fit.
struct PanelFlowLayout: Layout {
    var spacing: CGFloat
    var lineSpacing: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let frames = frames(width: proposal.width ?? .infinity, subviews: subviews)
        let width = frames.map(\.maxX).max() ?? 0
        return CGSize(width: proposal.width.map { min($0, width) } ?? width, height: frames.map(\.maxY).max() ?? 0)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for (index, frame) in frames(width: bounds.width, subviews: subviews).enumerated() {
            subviews[index].place(at: CGPoint(x: bounds.minX + frame.minX, y: bounds.minY + frame.minY),
                                  proposal: ProposedViewSize(frame.size))
        }
    }

    private func frames(width: CGFloat, subviews: Subviews) -> [CGRect] {
        var frames: [CGRect] = []
        var x: CGFloat = 0, y: CGFloat = 0, rowHeight: CGFloat = 0
        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            if x > 0 && x + size.width > width {
                x = 0
                y += rowHeight + lineSpacing
                rowHeight = 0
            }
            frames.append(CGRect(origin: CGPoint(x: x, y: y), size: size))
            x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
        }
        return frames
    }
}
