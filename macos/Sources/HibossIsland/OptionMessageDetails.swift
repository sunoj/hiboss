// Collapsible message details under the live question: a short preview that expands to Markdown.
// Exports: OptionMessageDetails and OptionDetailsPolicy (the pure length policy).
// Dependencies: SwiftUI and HibossKit's MessageMarkdown parser and view.

import AppKit
import HibossKit
import SwiftUI

/// Decides whether details need a toggle: more than `previewLineCount` visual lines in the
/// island's text column. Wide (CJK, kana, Hangul, fullwidth) characters take two units.
enum OptionDetailsPolicy {
    static let previewLineCount = 3
    static let unitsPerLine = 56

    static func isLong(_ text: String, unitsPerLine: Int = OptionDetailsPolicy.unitsPerLine,
                       lineCount: Int = OptionDetailsPolicy.previewLineCount) -> Bool {
        let lines = text.components(separatedBy: .newlines)
        guard lines.count <= lineCount else { return true }
        let visual = lines.reduce(0) { total, line in
            total + max(1, (widthUnits(line) + unitsPerLine - 1) / unitsPerLine)
        }
        return visual > lineCount
    }

    /// A single Text owns the full selection range. Keep block controls and tables interactive.
    static func continuousProse(_ text: String) -> AttributedString? {
        if text.contains("|") && text.contains("---") { return nil }
        let blocks = MessageMarkdown.blocks(text)
        guard blocks.count > 1, blocks.allSatisfy({ $0.kind == .paragraph }) else { return nil }
        return MessageMarkdown.inline(text)
    }

    static func widthUnits(_ line: String) -> Int {
        line.unicodeScalars.reduce(0) { $0 + (isWide($1) ? 2 : 1) }
    }

    private static func isWide(_ scalar: Unicode.Scalar) -> Bool {
        switch scalar.value {
        case 0x1100...0x115F, 0x2E80...0x303E, 0x3041...0x33FF, 0x3400...0x4DBF,
             0x4E00...0x9FFF, 0xA960...0xA97F, 0xAC00...0xD7A3, 0xF900...0xFAFF,
             0xFE30...0xFE4F, 0xFF00...0xFF60, 0xFFE0...0xFFE6, 0x20000...0x3FFFD:
            return true
        default:
            return false
        }
    }
}

/// The asker's `--content`, collapsed to a short preview when it is long.
/// The expanded flag is owned by the caller so both `ViewThatFits` branches agree.
/// The defaults are the Island's dark surface; window cards pass their own column and colours.
struct OptionMessageDetails: View {
    let text: String
    @Binding var isExpanded: Bool
    var unitsPerLine = OptionDetailsPolicy.unitsPerLine
    var previewLineCount = OptionDetailsPolicy.previewLineCount
    var textColor: Color = .white.opacity(0.72)
    var toggleColor: Color = .white.opacity(0.6)
    var identifier = "island.details"
    /// Embed cards; the Island is itself a card, so only window cards turn them on.
    var cards = false
    @State private var copied = false

    var body: some View {
        let isLong = OptionDetailsPolicy.isLong(text, unitsPerLine: unitsPerLine, lineCount: previewLineCount)
        VStack(alignment: .leading, spacing: 6) {
            details(showsAll: isExpanded || !isLong)
                .font(.callout)
                .foregroundStyle(textColor)
                .accessibilityIdentifier(identifier)
            if isLong {
                HStack(spacing: 12) {
                    toggle
                    if isExpanded {
                        Spacer()
                        copyButton
                    }
                }
            }
        }
    }

    @ViewBuilder
    private func details(showsAll: Bool) -> some View {
        if showsAll, let prose = OptionDetailsPolicy.continuousProse(text) {
            Text(prose)
                .textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
        } else if showsAll {
            MessageMarkdownView(text, cards: cards)
        } else {
            Text(MessageMarkdown.inline(MessageCardFences.plainText(text)))
                .lineLimit(previewLineCount)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    func copyDetails(to board: NSPasteboard) -> Bool {
        board.clearContents()
        return board.setString(text, forType: .string)
    }

    private var copyButton: some View {
        Button {
            copied = copyDetails(to: .general)
        } label: {
            Label(L("Copy text"), systemImage: copied ? "checkmark" : "doc.on.doc")
                .font(.caption.weight(.medium))
                .foregroundStyle(toggleColor)
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("\(identifier).copy")
        .onChange(of: text) { _, _ in copied = false }
        .task(id: copied) {
            guard copied else { return }
            try? await Task.sleep(for: .seconds(1.5))
            if !Task.isCancelled { copied = false }
        }
    }

    private var toggle: some View {
        Button { isExpanded.toggle() } label: {
            Label(isExpanded ? L("Collapse message") : L("Show full message"),
                systemImage: isExpanded ? "chevron.up" : "chevron.down")
                .font(.caption.weight(.medium))
                .foregroundStyle(toggleColor)
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("\(identifier).toggle")
        .accessibilityValue(isExpanded ? L("Expanded") : L("Collapsed"))
    }
}
