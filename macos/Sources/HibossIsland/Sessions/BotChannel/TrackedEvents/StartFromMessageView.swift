// "Write by hand", step one: the channel's recent message shapes (grouped by title and field
// labels, with counts); the boss picks one and Next opens the same form with its title prefix and
// fields, the name empty and every role None. Works without the Typesafe key and says so when
// suggestions are off. Also NothingRepeatsView, shown when Suggest finds no shape with at least 3
// messages: the rule, the closest shape, Write by hand / OK.
// Exports StartFromMessageView, NothingRepeatsView. Dependencies: SwiftUI, HibossKit ChannelTemplatesStore.

import HibossKit
import SwiftUI

/// Loads the channel's shapes once per screen.
@MainActor
private final class ShapesLoader: ObservableObject {
    @Published var shapes: [TemplateShape]?
    @Published var error: String?

    func load(_ templates: ChannelTemplatesStore) async {
        error = nil
        do {
            shapes = try await templates.shapes()
        } catch {
            self.error = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
        }
    }
}

struct StartFromMessageView: View {
    @ObservedObject var templates: ChannelTemplatesStore
    let context: TrackedEventsContext
    @ObservedObject var navigator: TrackedEventsNavigator
    @StateObject private var loader = ShapesLoader()
    @State private var selection: TemplateShape?

    var body: some View {
        TrackedEventsScreen(title: L("Write by hand"), channel: context.channel,
                            onBack: navigator.canGoBack ? { navigator.back() } : nil) {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    Text(verbatim: reason).font(.callout).foregroundStyle(TodayStyle.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    Text(L("Start from a message")).trackedEventsSectionTitle()
                    shapes
                    Text(L("Grouped by title and field names from the last 200 messages. The title prefix and field names are taken from the message you pick."))
                        .font(.caption).foregroundStyle(TodayStyle.secondary).fixedSize(horizontal: false, vertical: true)
                }
                .padding(20)
            }
        } footer: {
            Button(L("Cancel")) { navigator.back() }.keyboardShortcut(.cancelAction)
            Spacer(minLength: 0)
            Button(L("Next")) { if let selection { navigator.push(.create(selection)) } }
                .keyboardShortcut(.defaultAction)
                .disabled(selection == nil)
                .accessibilityIdentifier("shapes-next")
        }
        .task { await loader.load(templates) }
        .accessibilityIdentifier("start-from-message")
    }

    @ViewBuilder private var shapes: some View {
        if let shapes = loader.shapes {
            VStack(spacing: 0) {
                if shapes.isEmpty {
                    Text(L("This channel has no messages with fields yet.")).foregroundStyle(TodayStyle.secondary)
                        .frame(maxWidth: .infinity, minHeight: 80)
                }
                ForEach(Array(shapes.enumerated()), id: \.element.id) { index, shape in
                    if index > 0 { Divider().padding(.leading, 40) }
                    row(shape)
                }
            }
            .background(TodayStyle.surface, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        } else if let error = loader.error {
            VStack(alignment: .leading, spacing: 8) {
                Text(verbatim: error).font(.callout).foregroundStyle(TodayStyle.secondary)
                Button(L("Retry")) { Task { await loader.load(templates) } }
            }
            .trackedEventsCard()
        } else {
            ProgressView().controlSize(.small).frame(maxWidth: .infinity, minHeight: 120)
        }
    }

    private var reason: String {
        switch templates.suggest {
        case .unavailable:
            L("Suggestions are off on this server (no Typesafe key). Pick a message to start from; you then fill in the same form by hand.")
        case .dailyLimit:
            L("This channel used its suggestions for today. Pick a message to start from; you then fill in the same form by hand.")
        case .ready, .working:
            L("Pick a message to start from; you then fill in the same form by hand.")
        }
    }

    private func row(_ shape: TemplateShape) -> some View {
        Button { selection = shape } label: {
            HStack(spacing: 12) {
                Image(systemName: selection == shape ? "checkmark.circle.fill" : "circle")
                    .foregroundStyle(selection == shape ? TodayStyle.live : TodayStyle.tertiary)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: shape.example.title.isEmpty ? shape.titlePrefix : shape.example.title)
                        .foregroundStyle(TodayStyle.ink).lineLimit(1)
                    Text(verbatim: shape.labels.joined(separator: " · ")).font(.caption.monospaced())
                        .foregroundStyle(TodayStyle.secondary).lineLimit(1)
                }
                Spacer(minLength: 8)
                Text(verbatim: "\(shape.count.formatted()) ×").font(.callout.weight(.semibold))
                    .foregroundStyle(TodayStyle.secondary).monospacedDigit()
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 9)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selection == shape ? .isSelected : [])
        .accessibilityIdentifier("shape-\(shape.titlePrefix)")
    }
}

struct NothingRepeatsView: View {
    @ObservedObject var templates: ChannelTemplatesStore
    let context: TrackedEventsContext
    @ObservedObject var navigator: TrackedEventsNavigator
    @StateObject private var loader = ShapesLoader()

    var body: some View {
        TrackedEventsScreen(title: L("Nothing repeats enough yet"), channel: context.channel) {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    Text(L("A suggestion needs at least 3 messages with the same fields in the last 200 messages of this channel."))
                        .fixedSize(horizontal: false, vertical: true)
                    closest
                    Text(L("Try again after more messages arrive, or write one by hand from any message."))
                        .foregroundStyle(TodayStyle.secondary).fixedSize(horizontal: false, vertical: true)
                }
                .padding(20)
                .frame(maxWidth: 620)
                .frame(maxWidth: .infinity)
            }
        } footer: {
            Spacer(minLength: 0)
            Button(L("Write by hand")) {
                navigator.back()
                navigator.push(.shapes)
            }
            .accessibilityIdentifier("nothing-repeats-write")
            Button(L("OK")) { navigator.back() }.keyboardShortcut(.defaultAction)
        }
        .task { await loader.load(templates) }
        .accessibilityIdentifier("nothing-repeats")
    }

    /// The closest shape; the space is held while it loads, so the text below never moves down.
    @ViewBuilder private var closest: some View {
        if let shape = loader.shapes?.first {
            VStack(alignment: .leading, spacing: 6) {
                Text(L("The most common shape appeared \(shape.count) times:")).font(.caption)
                    .foregroundStyle(TodayStyle.secondary)
                Text(verbatim: shape.titlePrefix).font(.body.weight(.semibold))
                BotFlowLayout(spacing: 5, lineSpacing: 5) {
                    ForEach(shape.labels, id: \.self) { TrackedEventChip(text: $0) }
                }
            }
            .trackedEventsCard()
        } else {
            Color.clear.frame(height: 96)
        }
    }
}
