// One pane choice in the Settings toolbar: icon over label, evenly spaced, highlighted only when selected.
// Exports: SettingsPaneButton (SwiftUI) and SettingsPaneButton.Metrics.
// Dependencies: SwiftUI and SettingsPane's title and SF Symbol.

import SwiftUI

struct SettingsPaneButton: View {
    let pane: SettingsPane
    let isSelected: Bool
    let choose: () -> Void

    enum Metrics {
        /// Wide enough for "Notifications" at the toolbar label size, so every choice gets the same slot.
        static let width: CGFloat = 84
        static let height: CGFloat = 48
    }

    var body: some View {
        Button(action: choose) {
            VStack(spacing: 3) {
                Image(systemName: pane.icon)
                    .font(.system(size: 16, weight: .regular))
                    .frame(height: 20)
                Text(verbatim: pane.title)
                    .font(.system(size: 11))
                    .lineLimit(1)
            }
            .foregroundStyle(isSelected ? Color.primary : Color.secondary)
            .frame(width: Metrics.width, height: Metrics.height)
            .background {
                if isSelected {
                    RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Color.primary.opacity(0.08))
                }
            }
            .contentShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(verbatim: pane.title))
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}
