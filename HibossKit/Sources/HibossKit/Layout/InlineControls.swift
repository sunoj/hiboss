// Inline controls: buttons and chips that sit side by side keep one-line labels at their ideal
// width. When a line runs out, the row wraps or stacks; a label is never squeezed into syllables.
// A bar that cannot grow (a header, a toolbar) drops titles and keeps icons instead.
// Exports View.inlineControlLabel(), ActionRow and AdaptiveLabel. Dependencies: SwiftUI, FlowLayout.

import SwiftUI

extension View {
    /// One line at the label's ideal width, whatever narrower width a stack offers. At
    /// accessibility text sizes a label wider than its whole line may wrap between words instead.
    public func inlineControlLabel() -> some View { modifier(InlineControlLabel()) }
}

private struct InlineControlLabel: ViewModifier {
    @Environment(\.dynamicTypeSize) private var typeSize

    func body(content: Content) -> some View {
        if typeSize.isAccessibilitySize {
            content.fixedSize(horizontal: false, vertical: true)
        } else {
            content.lineLimit(1).fixedSize(horizontal: true, vertical: false)
        }
    }
}

/// Inline actions, then an optional trailing control. One line when everything fits at its ideal
/// width; otherwise the actions wrap onto as many lines as they need and the trailing control
/// takes its own line at the trailing edge.
public struct ActionRow<Actions: View, Trailing: View>: View {
    private let spacing: CGFloat
    private let actions: Actions
    private let trailing: Trailing

    public init(spacing: CGFloat = 8, @ViewBuilder actions: () -> Actions, @ViewBuilder trailing: () -> Trailing) {
        self.spacing = spacing
        self.actions = actions()
        self.trailing = trailing()
    }

    public var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .center, spacing: spacing) {
                actions
                Spacer(minLength: spacing)
                trailing
            }
            VStack(alignment: .trailing, spacing: spacing) {
                FlowLayout(spacing: spacing, lineSpacing: spacing) { actions }
                    .frame(maxWidth: .infinity, alignment: .leading)
                trailing
            }
        }
    }
}

extension ActionRow where Trailing == EmptyView {
    public init(spacing: CGFloat = 8, @ViewBuilder actions: () -> Actions) {
        self.init(spacing: spacing, actions: actions, trailing: { EmptyView() })
    }
}

/// A title and icon that falls back to the icon alone when its bar has no room for the title.
/// The title stays the accessibility label and the pointer help, so nothing is lost.
public struct AdaptiveLabel: View {
    private let title: String
    private let systemImage: String

    public init(_ title: String, systemImage: String) {
        self.title = title
        self.systemImage = systemImage
    }

    public var body: some View {
        ViewThatFits(in: .horizontal) {
            Label(title, systemImage: systemImage).labelStyle(.titleAndIcon).inlineControlLabel()
            Label(title, systemImage: systemImage).labelStyle(.iconOnly)
        }
        .help(title)
        .accessibilityLabel(title)
    }
}
