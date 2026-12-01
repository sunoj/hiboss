// Colour tokens and fixed geometry for session cards. The Mac fills the palette from TodayStyle,
// iOS from Theme; `standard(for:)` is the design's asset values for previews and tests.
// Exports: SessionCardPalette, SessionCardDensity and SessionCardMetrics. Dependencies: SwiftUI.

import SwiftUI

/// Column: the Mac right column and the iPad column. Strip: the fixed band under the title.
public enum SessionCardDensity: String, CaseIterable, Sendable {
    case column, strip
}

public struct SessionCardPalette {
    public var ink: Color
    public var secondary: Color
    public var tertiary: Color
    /// The card face.
    public var surface: Color
    public var hairline: Color
    /// Empty bar track and pending segments.
    public var idle: Color
    public var live: Color
    public var settled: Color
    public var signal: Color
    public var signalSoft: Color
    public var critical: Color
    /// Text on a filled `signal` button.
    public var onSignal: Color

    public init(ink: Color, secondary: Color, tertiary: Color, surface: Color, hairline: Color, idle: Color,
                live: Color, settled: Color, signal: Color, signalSoft: Color, critical: Color, onSignal: Color) {
        self.ink = ink
        self.secondary = secondary
        self.tertiary = tertiary
        self.surface = surface
        self.hairline = hairline
        self.idle = idle
        self.live = live
        self.settled = settled
        self.signal = signal
        self.signalSoft = signalSoft
        self.critical = critical
        self.onSignal = onSignal
    }

    /// The design's values (session-cards mockups), resolved for one colour scheme.
    public static func standard(for scheme: ColorScheme) -> SessionCardPalette {
        let dark = scheme == .dark
        func hex(_ light: UInt32, _ night: UInt32) -> Color {
            let value = dark ? night : light
            return Color(red: Double((value >> 16) & 0xff) / 255, green: Double((value >> 8) & 0xff) / 255,
                         blue: Double(value & 0xff) / 255)
        }
        return SessionCardPalette(
            ink: hex(0x111317, 0xF2F3F5), secondary: hex(0x4A505A, 0xB4B9C2), tertiary: hex(0x5F6570, 0x9EA5AF),
            surface: hex(0xFFFFFF, 0x1A1C21), hairline: hex(0xE4E6EA, 0x2A2D34), idle: hex(0xC9CDD3, 0x3A3E46),
            live: hex(0x1D5FD8, 0x7FB0FF), settled: hex(0x15803D, 0x4ADE80), signal: hex(0xC2410C, 0xF97316),
            signalSoft: hex(0xFFF1E8, 0x3A2414), critical: hex(0xD70015, 0xFF453A), onSignal: hex(0xFFFFFF, 0x111317))
    }

    /// Row-strip colours: done settled, failed critical, in progress live, blocked signal, pending idle.
    public var rows: PanelMiniChartPalette {
        PanelMiniChartPalette(done: settled, failed: critical, active: live, needsYou: signal, other: idle)
    }
}

/// Heights at the default text size. Rows are slots, so data never changes a frame.
public enum SessionCardMetrics {
    /// The column card height for a shape (design §2.6).
    public static func columnHeight(for shape: PanelCardShape) -> CGFloat {
        switch shape {
        case .checklist: 268
        case .testSuite: 212
        case .progress: 148
        case .series: 148
        case .monitor: 172
        case .other: 120
        }
    }

    /// One strip height for every shape: Mac 132, iPhone and iPad 116.
    public static var stripHeight: CGFloat {
        #if os(macOS)
        132
        #else
        116
        #endif
    }

    public static func height(for shape: PanelCardShape, density: SessionCardDensity) -> CGFloat {
        density == .column ? columnHeight(for: shape) : stripHeight
    }

    /// The strip band's header line above the cards.
    public static let stripHeaderHeight: CGFloat = 24
    /// The page indicator under the cards (iOS), inside the band's fixed height.
    public static let pageIndicatorHeight: CGFloat = 14
    /// The column section's "+n more live cards" row and the zero-live header row.
    public static let moreRowHeight: CGFloat = 36
    public static let emptyHeaderHeight: CGFloat = 32
    /// The single summary row that replaces the strip at accessibility sizes or in short windows.
    public static let summaryRowHeight: CGFloat = 44
    /// Cards stacked in full in the column before the "+n more" row.
    public static let columnCardLimit = 3
    public static let cornerRadius: CGFloat = 10

    /// Checklist item slots: 6 in the column, 2 in the strip; an open question takes two.
    static func checklistSlots(_ density: SessionCardDensity, attention: Bool) -> Int {
        density == .column ? (attention ? 4 : 6) : (attention ? 1 : 2)
    }

    /// Test rows: 4 in the column (3 with a question), 1 in the strip.
    static func testSlots(_ density: SessionCardDensity, attention: Bool) -> Int {
        density == .column ? (attention ? 3 : 4) : (attention ? 0 : 1)
    }
}
