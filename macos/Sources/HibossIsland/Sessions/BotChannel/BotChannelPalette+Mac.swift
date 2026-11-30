// Fills the shared bot-channel palette from the Mac design-v4 assets (TodayStyle). The Mac has no
// critical asset, so critical uses the system red, which adapts to light and dark like the assets.
// Exports BotChannelPalette.mac. Dependencies: AppKit, SwiftUI, HibossKit, TodayStyle.

import AppKit
import HibossKit
import SwiftUI

extension BotChannelPalette {
    static var mac: BotChannelPalette {
        BotChannelPalette(
            signal: TodayStyle.signal, signalSoft: TodayStyle.signalSoft,
            critical: Color(nsColor: .systemRed), criticalSoft: Color(nsColor: .systemRed).opacity(0.14),
            settled: TodayStyle.settled, live: TodayStyle.live, liveSoft: TodayStyle.liveSoft,
            surface: TodayStyle.surface, hairline: TodayStyle.hairline,
            secondary: TodayStyle.secondary, tertiary: TodayStyle.tertiary,
            chipFill: Color(nsColor: .quaternarySystemFill), onSignal: TodayStyle.surface)
    }
}
