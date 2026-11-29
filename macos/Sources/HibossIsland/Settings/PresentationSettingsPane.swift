// Presentation pane for local option-surface preferences.
// Exports: PresentationSettingsPane.
// Dependencies: SwiftUI, HibossKit MessagePriority, AppSettings, and SoundPlaying.

import HibossKit
import SwiftUI

struct PresentationSettingsPane: View {
    @ObservedObject var settings: AppSettings
    let soundPlayer: any SoundPlaying

    var body: some View {
        Group {
            Section {
                Toggle(L("Play sounds"), isOn: $settings.playsSound)
                ForEach(MessagePriority.allCases, id: \.self) { priority in
                    Picker(selection: soundBinding(for: priority)) {
                        ForEach(OptionSound.allCases) { sound in
                            Text(sound.label).tag(sound)
                        }
                    } label: {
                        let style = priorityStyle(priority)
                        Label(priority.localizedTitle, systemImage: style.symbol)
                            .foregroundStyle(style.color)
                    }
                    .disabled(!settings.playsSound)
                    .accessibilityIdentifier("settings.sound.\(priority.rawValue)")
                }
            } header: {
                Text(L("Alerts"))
            }
        }
    }

    private func priorityStyle(_ priority: MessagePriority) -> (symbol: String, color: Color) {
        switch priority {
        case .critical: ("exclamationmark.triangle.fill", DesignTokens.Priority.critical)
        case .high: ("exclamationmark.circle", DesignTokens.Priority.high)
        case .normal: ("circle", DesignTokens.Priority.normal)
        case .low: ("arrow.down.circle", DesignTokens.Priority.low)
        }
    }

    private func soundBinding(for priority: MessagePriority) -> Binding<OptionSound> {
        Binding {
            settings.sound(for: priority)
        } set: { sound in
            settings.setSound(sound, for: priority)
            soundPlayer.play(sound)
        }
    }
}
