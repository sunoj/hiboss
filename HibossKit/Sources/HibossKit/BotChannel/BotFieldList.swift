// Every field of a card as name/value: a three-column grid on wide layouts, one row per field on
// iPhone. Addresses and hashes inside values are AddressChips; markdown links stay tappable.
// Shared by expanded status rows and expanded record lines. Exports internal BotFieldList.
// Dependencies: SwiftUI, MessageEmbed, BotEvent, BotFieldValue, BotChannelPalette.

import SwiftUI

struct BotFieldList: View {
    let fields: [MessageEmbed.Field]
    let event: BotEvent
    let palette: BotChannelPalette
    let layout: BotRowLayout

    var body: some View {
        let fields = Array(fields.enumerated())
        if layout == .wide {
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), alignment: .topLeading), count: 3),
                      alignment: .leading, spacing: 8) {
                ForEach(fields, id: \.offset) { _, field in
                    VStack(alignment: .leading, spacing: 2) {
                        name(field)
                        BotFieldValue(value: field.value, event: event, palette: palette)
                    }
                }
            }
        } else {
            VStack(alignment: .leading, spacing: 0) {
                ForEach(fields, id: \.offset) { _, field in
                    HStack(alignment: .firstTextBaseline, spacing: 12) {
                        name(field)
                        Spacer(minLength: 8)
                        BotFieldValue(value: field.value, event: event, palette: palette)
                            .multilineTextAlignment(.trailing)
                    }
                    .padding(.vertical, 6)
                    .overlay(alignment: .top) { Rectangle().fill(palette.hairline).frame(height: 0.5) }
                }
            }
        }
    }

    private func name(_ field: MessageEmbed.Field) -> some View {
        Text(MessageMarkdown.inline(field.name)).font(.caption).foregroundStyle(palette.secondary)
    }
}
