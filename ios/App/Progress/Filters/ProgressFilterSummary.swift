// Removable active filters in the timeline, including at accessibility text sizes.
// Uses the same bindings as the project and tag menu.

import SwiftUI

struct ProgressFilterSummary: View {
    @Binding var project: String?
    @Binding var tag: String?
    @Environment(\.dynamicTypeSize) private var textSize

    var body: some View {
        let layout = textSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading))
                                                : AnyLayout(HStackLayout())
        layout {
            if let project { chip(project) { self.project = nil } }
            if let tag { chip("#" + tag) { self.tag = nil } }
        }
        .listRowSeparator(.hidden)
    }

    private func chip(_ label: String, clear: @escaping () -> Void) -> some View {
        Button(action: clear) {
            HStack(spacing: Space.xxs) {
                Text(verbatim: label)
                Image(systemName: "xmark.circle.fill")
            }
            .font(.footnote.weight(.medium))
            .padding(.horizontal, Space.s)
            .padding(.vertical, Space.xxs)
            .background(Theme.surface2, in: Capsule())
            .frame(minHeight: ControlMetric.minTap)
        }
        .buttonStyle(.borderless)
        .accessibilityLabel(Text("Remove filter: \(label)"))
        .accessibilityIdentifier("progress-remove-" + label)
    }
}
