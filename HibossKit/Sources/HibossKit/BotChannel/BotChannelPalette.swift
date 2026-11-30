// Colour tokens and shared formatting for the bot-channel views. iOS fills the palette from
// Theme, the Mac from TodayStyle; `standard(for:)` is the design-v4 asset values for previews and tests.
// Exports BotChannelPalette and BotRowLayout. Dependencies: SwiftUI.

import SwiftUI

/// Compact: iPhone (one field per line, tx only when expanded). Wide: Mac and iPad (three columns).
public enum BotRowLayout: Sendable {
    case compact, wide
}

public struct BotChannelPalette {
    public var signal: Color
    public var signalSoft: Color
    public var critical: Color
    public var criticalSoft: Color
    public var settled: Color
    public var live: Color
    public var liveSoft: Color
    public var surface: Color
    public var hairline: Color
    public var secondary: Color
    public var tertiary: Color
    /// Neutral chip and button fill.
    public var chipFill: Color
    /// Text on a filled `signal` button.
    public var onSignal: Color

    public init(signal: Color, signalSoft: Color, critical: Color, criticalSoft: Color, settled: Color,
                live: Color, liveSoft: Color, surface: Color, hairline: Color, secondary: Color,
                tertiary: Color, chipFill: Color, onSignal: Color) {
        self.signal = signal
        self.signalSoft = signalSoft
        self.critical = critical
        self.criticalSoft = criticalSoft
        self.settled = settled
        self.live = live
        self.liveSoft = liveSoft
        self.surface = surface
        self.hairline = hairline
        self.secondary = secondary
        self.tertiary = tertiary
        self.chipFill = chipFill
        self.onSignal = onSignal
    }

    /// The design-v4 values from the mockups, resolved for one colour scheme.
    public static func standard(for scheme: ColorScheme) -> BotChannelPalette {
        let dark = scheme == .dark
        func hex(_ light: UInt32, _ night: UInt32) -> Color {
            let value = dark ? night : light
            return Color(red: Double((value >> 16) & 0xff) / 255, green: Double((value >> 8) & 0xff) / 255,
                         blue: Double(value & 0xff) / 255)
        }
        return BotChannelPalette(
            signal: hex(0xC2410C, 0xF97316), signalSoft: hex(0xFFF1E8, 0x3A2414),
            critical: hex(0xB91C1C, 0xF87171), criticalSoft: hex(0xFDECEC, 0x3A1717),
            settled: hex(0x15803D, 0x4ADE80), live: hex(0x1D5FD8, 0x7FB0FF), liveSoft: hex(0xEAF1FD, 0x18243A),
            surface: hex(0xFFFFFF, 0x1A1C21), hairline: hex(0xE4E6EA, 0x2A2D34),
            secondary: hex(0x4A505A, 0xB4B9C2), tertiary: hex(0x5F6570, 0x9EA5AF),
            chipFill: Color(.sRGB, red: 118 / 255, green: 118 / 255, blue: 128 / 255, opacity: dark ? 0.24 : 0.12),
            onSignal: hex(0xFFFFFF, 0x111317))
    }

    func tint(for event: BotEvent) -> Color {
        switch (event.kind, event.severity) {
        case (.alert, .critical): critical
        case (.alert, _): signal
        case (.fill, _): settled
        case (.status, _): tertiary
        }
    }

    func soft(for event: BotEvent) -> Color {
        switch (event.kind, event.severity) {
        case (.alert, .critical): criticalSoft
        case (.alert, _): signalSoft
        default: surface
        }
    }

    func edge(for event: BotEvent) -> Color {
        event.kind == .status ? hairline : tint(for: event)
    }
}

enum BotFormat {
    static func glyph(for event: BotEvent) -> String {
        switch (event.kind, event.severity) {
        case (.alert, .critical): "exclamationmark.octagon.fill"
        case (.alert, _): "exclamationmark.triangle.fill"
        case (.fill, _): "checkmark.circle.fill"
        case (.status, _): "info.circle.fill"
        }
    }

    /// `+$0.0619` / `-$0.0100`, four decimals like the bot's own values.
    /// Always "$", whatever the device region: the bot reports "$", and "US$" would misquote it.
    static func money(units: Int64) -> String {
        let sign = units > 0 ? "+" : units < 0 ? "-" : ""
        let whole = abs(units) / 10_000, fraction = abs(units) % 10_000
        return "\(sign)$\(whole).\(String(format: "%04lld", fraction))"
    }

    static func time(_ date: Date) -> String { date.formatted(date: .omitted, time: .shortened) }

    static func span(_ range: ClosedRange<Date>) -> String {
        (range.lowerBound..<range.upperBound).formatted(date: .omitted, time: .shortened)
    }

    static func plain(_ markdown: String) -> String { String(MessageMarkdown.inline(markdown).characters) }
}
