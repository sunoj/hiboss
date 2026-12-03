// Checklist and test-suite card bodies. Active items fill fixed slots (blocked, in progress,
// next pending); done items are one folded count row that opens the detail, never listed.
// Exports: ChecklistCardBody, TestSuiteCardBody (internal). Dependencies: SwiftUI, CardParts.

import SwiftUI

struct ChecklistCardBody: View {
    let list: ChecklistDigest
    let density: SessionCardDensity
    let attention: Bool
    let parts: CardParts
    let onAction: (SessionCardAction) -> Void

    private var slots: Int { SessionCardMetrics.checklistSlots(density, attention: attention) }
    /// Blocked items keep their note (the reason) while the note budget lasts: 3, or 1 under a question.
    private var noteBudget: Int { density == .column ? (attention ? 1 : 3) : 0 }

    var body: some View {
        VStack(alignment: .leading, spacing: parts.spacing) {
            HStack(alignment: .firstTextBaseline) {
                parts.summary("\(list.done)", kitL("of \(list.total) done"), strip: density == .strip)
                if density == .strip, list.blocked > 0 {
                    Spacer(minLength: 4)
                    parts.chip("xmark.circle.fill", kitL("\(list.blocked) blocked"), parts.palette.signal, emphasised: true)
                }
            }
            parts.rowBar(list.rows)
            if density == .column { chips }
            items
            if density == .column { folds }
        }
    }

    private var chips: some View {
        HStack(spacing: 10 * parts.scale) {
            parts.chip("circle.lefthalf.filled", kitL("\(list.inProgress) in progress"), parts.palette.live)
            parts.chip("xmark.circle.fill", kitL("\(list.blocked) blocked"), parts.palette.signal,
                       emphasised: list.blocked > 0)
            parts.chip("circle", kitL("\(list.pending) pending"), parts.palette.tertiary)
        }
        .frame(height: 15 * parts.scale)
    }

    private var items: some View {
        let shown = Array((density == .column ? list.active : list.stripActive).prefix(slots))
        let noted = Set(shown.filter { $0.note != nil }.prefix(noteBudget).map(\.index))
        return VStack(alignment: .leading, spacing: 0) {
            ForEach(shown, id: \.index) { item in
                parts.itemRow(glyph: glyph(item.status), color: color(item.status), title: item.title,
                              note: noted.contains(item.index) ? item.note : nil)
            }
            if shown.isEmpty, list.total == 0 { parts.emptyRow }
        }
        .frame(height: CGFloat(slots) * parts.rowHeight + CGFloat(noteBudget) * parts.noteHeight, alignment: .top)
        .clipped()
    }

    private var folds: some View {
        VStack(alignment: .leading, spacing: 0) {
            Divider().overlay(parts.palette.hairline)
            fold(glyph: "checkmark", color: parts.palette.settled, text: kitL("\(list.done) done"), action: .openDone)
            // The slot stays so the card keeps its height; it only reads "+n more" when items are hidden.
            if list.hiddenCount(slots: slots) > 0 {
                fold(glyph: "circle", color: parts.palette.tertiary, text: moreText, action: .open)
            } else {
                Color.clear.frame(height: parts.rowHeight).accessibilityHidden(true)
            }
        }
    }

    private var moreText: String {
        let hidden = list.active.dropFirst(slots)
        return hidden.allSatisfy({ $0.status == .pending })
            ? kitL("+\(hidden.count) more pending") : kitL("+\(hidden.count) more open")
    }

    private func fold(glyph: String, color: Color, text: String, action: SessionCardAction) -> some View {
        Button { onAction(action) } label: {
            HStack(spacing: 7 * parts.scale) {
                Image(systemName: glyph).font(parts.font(10, .bold)).foregroundStyle(color)
                    .frame(width: 14 * parts.scale)
                Text(verbatim: text).font(parts.font(12)).foregroundStyle(parts.palette.secondary).lineLimit(1)
                Spacer(minLength: 0)
                Image(systemName: "chevron.right").font(parts.font(10, .semibold)).foregroundStyle(parts.palette.tertiary)
            }
            .frame(height: parts.rowHeight)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func glyph(_ status: ChecklistItemStatus) -> String {
        switch status {
        case .blocked: "xmark.circle.fill"
        case .inProgress: "circle.lefthalf.filled"
        case .done: "checkmark"
        case .pending, .other: "circle"
        }
    }

    private func color(_ status: ChecklistItemStatus) -> Color {
        switch status {
        case .blocked: parts.palette.signal
        case .inProgress: parts.palette.live
        case .done: parts.palette.settled
        case .pending, .other: parts.palette.tertiary
        }
    }
}

struct TestSuiteCardBody: View {
    let suite: TestSuiteDigest
    let density: SessionCardDensity
    let attention: Bool
    let parts: CardParts

    private var slots: Int { SessionCardMetrics.testSlots(density, attention: attention) }

    var body: some View {
        VStack(alignment: .leading, spacing: parts.spacing) {
            parts.summary("\(suite.passed)", kitL("of \(suite.total) passed"), strip: density == .strip)
            chips
            parts.rowBar(suite.rows)
            if slots > 0 { rows }
        }
    }

    private var chips: some View {
        HStack(spacing: 10 * parts.scale) {
            parts.chip("xmark.circle.fill", kitL("\(suite.failed) failed"), parts.palette.critical,
                       emphasised: suite.failed > 0)
            parts.chip("circle.lefthalf.filled", kitL("\(suite.running) running"), parts.palette.live)
            parts.chip("circle", kitL("\(suite.pending) pending"), parts.palette.tertiary)
        }
        .frame(height: 15 * parts.scale)
    }

    private var rows: some View {
        let shown = Array(suite.attention.prefix(slots))
        return VStack(alignment: .leading, spacing: 0) {
            ForEach(shown, id: \.index) { test in
                let failed = test.status == .failed
                parts.itemRow(glyph: failed ? "xmark.circle.fill" : "circle.lefthalf.filled",
                              color: failed ? parts.palette.critical : parts.palette.live, title: test.name,
                              detail: failed ? test.duration : kitL("running"), bold: failed)
            }
            if shown.isEmpty { parts.emptyRow }
        }
        .frame(height: CGFloat(slots) * parts.rowHeight, alignment: .top)
        .clipped()
    }
}
