// "Write one by hand", step one: the channel's recent message shapes (GET …/templates/shapes,
// grouped by title and field labels, with counts); the boss picks one and Next opens the same form
// with its title prefix and fields, the name empty and every role None. Works without the
// Typesafe key and says so when suggestions are off. Also exports NothingRepeatsView, shown when
// Suggest finds no shape with at least 3 messages. Exports StartFromMessageView, NothingRepeatsView.
// Dependencies: SwiftUI, HibossKit ChannelTemplatesStore, TemplateShape.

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
    @Binding var path: [TrackedEventsRoute]
    @StateObject private var loader = ShapesLoader()
    @State private var selection: TemplateShape?

    var body: some View {
        List {
            Section { Text(verbatim: reason).font(.footnote).foregroundStyle(Theme.ink2) }
            Section {
                if let shapes = loader.shapes {
                    if shapes.isEmpty { Text("This channel has no messages with fields yet.").foregroundStyle(Theme.ink2) }
                    ForEach(shapes) { shape in row(shape) }
                } else if let error = loader.error {
                    Text(verbatim: error).font(.footnote).foregroundStyle(Theme.ink2)
                    Button("Retry") { Task { await loader.load(templates) } }
                } else {
                    ProgressView().frame(maxWidth: .infinity, minHeight: ControlMetric.fullWidth)
                }
            } header: {
                Text("Start from a message")
            } footer: {
                Text("Grouped by title and field names from the last 200 messages. The title prefix and field names are taken from the message you pick.")
            }
        }
        .navigationTitle(Text("Write by hand"))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button("Next") { if let selection { path.append(.create(selection)) } }
                    .disabled(selection == nil)
                    .accessibilityIdentifier("shapes-next")
            }
        }
        .task { await loader.load(templates) }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("start-from-message")
    }

    private var reason: String {
        switch templates.suggest {
        case .unavailable:
            String(localized: "Suggestions are off on this server (no Typesafe key). Pick a message to start from; you then fill in the same form by hand.")
        case .dailyLimit:
            String(localized: "This channel used its suggestions for today. Pick a message to start from; you then fill in the same form by hand.")
        case .ready, .working:
            String(localized: "Pick a message to start from; you then fill in the same form by hand.")
        }
    }

    private func row(_ shape: TemplateShape) -> some View {
        Button { selection = shape } label: {
            HStack(spacing: Space.s) {
                Image(systemName: selection == shape ? "checkmark.circle.fill" : "circle")
                    .foregroundStyle(selection == shape ? Theme.live : Theme.ink3).accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: shape.example.title.isEmpty ? shape.titlePrefix : shape.example.title)
                        .foregroundStyle(Theme.ink).lineLimit(1)
                    Text(verbatim: shape.labels.joined(separator: " · ")).font(.hbMono).foregroundStyle(Theme.ink2)
                        .lineLimit(2)
                }
                Spacer(minLength: Space.xs)
                Text(verbatim: "\(shape.count.formatted()) ×").font(.footnote.weight(.semibold))
                    .foregroundStyle(Theme.ink2).monospacedDigit()
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selection == shape ? .isSelected : [])
        .accessibilityIdentifier("shape-\(shape.titlePrefix)")
    }
}

struct NothingRepeatsView: View {
    @ObservedObject var templates: ChannelTemplatesStore
    @Binding var path: [TrackedEventsRoute]
    @StateObject private var loader = ShapesLoader()

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Space.m) {
                Image(systemName: "rectangle.stack.badge.minus").font(.system(size: 40)).foregroundStyle(Theme.ink3)
                    .accessibilityHidden(true)
                Text("Nothing repeats enough yet").font(.hbH3)
                Text("A suggestion needs at least 3 messages with the same fields in the last 200 messages of this channel.")
                    .fixedSize(horizontal: false, vertical: true)
                closest
                Text("Try again after more messages arrive, or write one by hand from any message.")
                    .foregroundStyle(Theme.ink2).fixedSize(horizontal: false, vertical: true)
                Button("Write by hand") {
                    if !path.isEmpty { path.removeLast() }
                    path.append(.shapes)
                }
                .hbButton(.primary, alignment: .center)
                .accessibilityIdentifier("nothing-repeats-write")
                Button("OK") { if !path.isEmpty { path.removeLast() } }
                    .hbButton(.secondary, alignment: .center)
            }
            .padding(Space.m)
            .frame(maxWidth: ReadableWidth.maximum)
            .frame(maxWidth: .infinity)
        }
        .background(Theme.paper.ignoresSafeArea())
        .navigationTitle(Text("Suggestions"))
        .navigationBarTitleDisplayMode(.inline)
        .task { await loader.load(templates) }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("nothing-repeats")
    }

    @ViewBuilder private var closest: some View {
        if let shape = loader.shapes?.first {
            VStack(alignment: .leading, spacing: Space.xs) {
                Text("The most common shape appeared \(shape.count) times:").font(.footnote).foregroundStyle(Theme.ink2)
                Text(verbatim: shape.titlePrefix).font(.body.weight(.semibold))
                BotFlowLayout(spacing: 6, lineSpacing: 6) {
                    ForEach(shape.labels, id: \.self) { TrackedEventChip(text: $0) }
                }
            }
            .hbCard()
        } else {
            Color.clear.frame(height: 96)
        }
    }
}
