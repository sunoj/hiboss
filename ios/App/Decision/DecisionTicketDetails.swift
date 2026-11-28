// On-demand decision evidence, including option images and the agent's context.
// Dependencies: SwiftUI and the shared decision evidence views.

import HibossKit
import SwiftUI

struct DecisionTicketDetails: View {
    let message: HistoryMessage
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: Space.m) {
                    DecisionContextCard(message: message)
                    if let attachment = message.metadata?.attachment {
                        MessageAttachmentView(attachment: attachment)
                    }
                    OptionMediaComparison(options: message.options,
                                          media: message.metadata?.optionMedia ?? [],
                                          metadata: message.metadata)
                    ForEach(message.metadata?.files ?? [], id: \.self) { file in
                        Text(verbatim: file).font(.footnote)
                    }
                    MessageReactions(message: message)
                }
                .padding(Space.m)
            }
            .accessibilityIdentifier("decision-ticket-details")
            .navigationTitle("Details").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
        }
    }
}
