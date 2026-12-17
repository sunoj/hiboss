// Shared look of native panel displays: the five tones, the hairline figure frame, fonts sized per
// platform, and the caption row that names a figure and states what it holds.
// Exports: PanelTone, PanelStyle, PanelCaption and View.panelFigure() inside HibossKit.
// Dependencies: SwiftUI.

import SwiftUI

/// Catalog v3 tones. Each also differs in lightness, so a distribution still reads without colour.
enum PanelTone: String, CaseIterable, Equatable, Sendable {
    case positive, active, warning, danger, muted

    init(_ name: String?, fallback: PanelTone) {
        self = name.flatMap(PanelTone.init(rawValue:)) ?? fallback
    }

    var color: Color {
        switch self {
        case .positive: return .green
        case .active: return .blue
        case .warning: return .orange
        case .danger: return .red
        case .muted: return .gray
        }
    }

    /// Text drawn in the tone: muted text uses the secondary label colour for contrast.
    var text: Color { self == .muted ? .secondary : color }
    var fill: Color { color.opacity(self == .muted ? 0.18 : 0.15) }
}

enum PanelStyle {
    static let radius: CGFloat = 12
    static let track = Color.secondary.opacity(0.13)

    static var hairline: Color {
        #if os(macOS)
        Color(nsColor: .separatorColor)
        #else
        Color(uiColor: .separator)
        #endif
    }

    #if os(macOS)
    static let title = Font.body.weight(.semibold)
    static let caption = Font.callout
    static let cell = Font.body
    static let metric = Font.title.bold()
    static let hero = Font.largeTitle.bold()
    #else
    static let title = Font.subheadline.weight(.semibold)
    static let caption = Font.caption
    static let cell = Font.subheadline
    static let metric = Font.title2.bold()
    static let hero = Font.title.bold()
    #endif
    static let header = Font.caption.weight(.semibold)
    static let pill = Font.caption.weight(.semibold)
}

/// A figure's first row: its name, its unit, and on the right what it holds.
struct PanelCaption: View {
    let title: String
    var unit: String?
    var note: String?

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Text(verbatim: title).font(PanelStyle.title).lineLimit(2)
            if let unit, !unit.isEmpty {
                Text(verbatim: unit).font(PanelStyle.caption).foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer(minLength: 8)
            if let note {
                Text(verbatim: note).font(PanelStyle.caption).foregroundStyle(.secondary).lineLimit(1)
            }
        }
    }
}

private struct PanelFigureFrame: ViewModifier {
    var vertical: CGFloat
    var horizontal: CGFloat

    func body(content: Content) -> some View {
        content
            .padding(.vertical, vertical).padding(.horizontal, horizontal)
            .frame(maxWidth: .infinity, alignment: .leading)
            .overlay(RoundedRectangle(cornerRadius: PanelStyle.radius, style: .continuous)
                .strokeBorder(PanelStyle.hairline))
    }
}

extension View {
    /// The hairline-bordered box every chart, table, metric and distribution sits in.
    func panelFigure(vertical: CGFloat = 14, horizontal: CGFloat = 16) -> some View {
        modifier(PanelFigureFrame(vertical: vertical, horizontal: horizontal))
    }
}
