// What a tapped notification or Live Activity opens: the decision while it is open, otherwise the
// whole message from the iPhone, with the notification's own text until it arrives.
// Exports MessageDetailView. Dependencies: SwiftUI, WatchStore, DecisionDetailView, WatchStyle.

import SwiftUI

struct MessageDetailView: View {
    let id: String
    let choice: String?
    @Environment(WatchStore.self) private var store
    /// The notification button's option opens the confirm sheet once, not on every rebuild.
    @State private var choiceOffered = false

    var body: some View {
        Group {
            if store.decision(id) != nil || store.answers[id] != nil {
                DecisionDetailView(id: id, initialChoice: choiceOffered ? nil : choice) { choiceOffered = true }
            } else if let message = store.messages[id] {
                ScrollView { MessageText(message: message, load: store.messageLoads[id]) }
            } else if store.messageLoads[id] == .failed {
                WatchNotice(symbol: "iphone.slash", title: "Message unavailable",
                            message: "Open it in HiBoss on the iPhone.")
            } else {
                ProgressView()
            }
        }
        .task(id: [store.activated, store.reachable]) { store.loadMessage(id) }
    }
}

private struct MessageText: View {
    let message: WatchMessage
    let load: MessageLoad?

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if !message.origin.isEmpty {
                Text(verbatim: message.origin).font(.footnote).foregroundStyle(.secondary)
            }
            Text(verbatim: message.title).font(.body.weight(.semibold))
            if let content = message.content {
                Text(watchMarkdown(content)).font(.footnote)
            }
            if let sentAt = message.sentAt {
                Text(sentAt, format: .relative(presentation: .named))
                    .font(.footnote).foregroundStyle(.secondary)
            }
            if !message.complete { partial }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder
    private var partial: some View {
        switch load {
        case .loading:
            ProgressView().frame(maxWidth: .infinity)
        case .failed:
            Label("Only the notification's text. The whole message shows once the iPhone is reachable.",
                  systemImage: "iphone.slash")
                .font(.footnote).foregroundStyle(.orange)
        case .loaded, nil:
            EmptyView()
        }
    }
}
