// Ways forward on the connect screen for someone without a server yet.
// Exports: ConnectAlternatives (self-hosting guide link and the sample-data demo).
// Dependencies: SwiftUI and theme tokens.

import SwiftUI

struct ConnectAlternatives: View {
    static var selfHostGuide: URL? {
        let isChinese = Locale.preferredLanguages.first?.hasPrefix("zh") == true
        return URL(string: isChinese
            ? "https://hiboss.org/zh/docs/self-host/"
            : "https://hiboss.org/docs/self-host/")
    }

    let onExploreDemo: () -> Void

    var body: some View {
        VStack(spacing: 4) {
            Button(action: onExploreDemo) {
                Label("Explore the demo", systemImage: "play.rectangle")
                    .frame(maxWidth: .infinity, minHeight: 44)
            }
            .accessibilityIdentifier("connect-explore-demo")
            Text("The demo uses sample data and never contacts a server.")
                .font(.hbCaption)
                .foregroundStyle(Theme.ink3)
                .multilineTextAlignment(.center)
                .frame(maxWidth: .infinity)
            if let guide = Self.selfHostGuide {
                Link(destination: guide) {
                    Label("Don't have a server? Set one up", systemImage: "arrow.up.right.square")
                        .frame(maxWidth: .infinity, minHeight: 44)
                }
                .accessibilityIdentifier("connect-self-host")
            }
        }
        .font(.hbCallout)
        .buttonStyle(.borderless)
    }
}

/// The preview records only a local choice. Neither branch has a connection or a send action.
struct SampleDecision: View {
    @State private var answer: LocalizedStringResource?
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        VStack(alignment: .leading, spacing: Space.s) {
            Label("Try a sample question", systemImage: "bubble.left.and.bubble.right.fill")
                .font(.hbFootnote.weight(.medium))
                .foregroundStyle(Theme.ink2)
            Text("The draft is ready. Send it for review?").font(.hbBodyStrong)
            if let answer {
                HStack {
                    Label {
                        Text(verbatim: String(localized: answer))
                    } icon: {
                        Image(systemName: "checkmark.circle.fill")
                    }
                    .foregroundStyle(Theme.positive)
                    .accessibilityIdentifier("sample-answer")
                    Spacer()
                    Button("Try again") { self.answer = nil }
                        .accessibilityIdentifier("sample-again")
                }
                .frame(minHeight: ControlMetric.minTap)
            } else {
                let layout = typeSize.isAccessibilitySize
                    ? AnyLayout(VStackLayout()) : AnyLayout(HStackLayout())
                layout {
                    Button { answer = "Approve" } label: {
                        Text("Approve").frame(maxWidth: .infinity, minHeight: ControlMetric.minTap)
                    }
                    .accessibilityIdentifier("sample-approve")
                    Button { answer = "Not now" } label: {
                        Text("Not now").frame(maxWidth: .infinity, minHeight: ControlMetric.minTap)
                    }
                    .accessibilityIdentifier("sample-defer")
                }
                .buttonStyle(.bordered)
            }
        }
        .font(.hbSmall)
        .hbCard()
    }
}
