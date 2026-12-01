// One tracked event that is on or off: its status, what it does in sentences, and the actions.
// Active: Edit and Turn off (one confirmation that says what leaves the channel, what stays, and
// that turning on rebuilds the last 24 hours). Off: Turn on and Delete. Viewers read only.
// Exports TemplateDetailView. Dependencies: SwiftUI, HibossKit ChannelTemplatesStore.

import HibossKit
import SwiftUI

struct TemplateDetailView: View {
    @ObservedObject var templates: ChannelTemplatesStore
    let templateID: String
    let context: TrackedEventsContext
    @Binding var path: [TrackedEventsRoute]
    @State private var confirmsOff = false
    @State private var confirmsDelete = false
    @State private var saving = false
    @State private var error: String?
    @State private var notice: String?

    var body: some View {
        Group {
            if let template = templates.template(id: templateID) {
                form(template)
            } else {
                Text("This tracked event no longer exists.").foregroundStyle(Theme.ink2)
            }
        }
        .navigationTitle(Text(verbatim: templates.template(id: templateID)?.name ?? ""))
        .navigationBarTitleDisplayMode(.inline)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("template-detail")
    }

    private func form(_ template: ChannelTemplate) -> some View {
        Form {
            if let notice { Section { TrackedEventsNotice(text: notice) } }
            Section {
                LabeledContent { TrackedEventStatusPill(status: template.status) } label: { Text("Status") }
                    .accessibilityElement(children: .combine)
                    .accessibilityIdentifier("template-status")
                if let since = template.updated {
                    LabeledContent { Text(since, format: .dateTime.day().month(.abbreviated)) } label: { Text("Since") }
                }
                LabeledContent { Text(verbatim: template.summary(events: context.events[template.id])) }
                    label: { Text("Volume") }
            }
            Section {
                ForEach(template.spec.sentences(examples: context.examples)) { sentence in
                    Text(sentence.attributed).font(.callout)
                }
            } header: {
                Text("What it will do")
            }
            if templates.canConfirm { actions(template) }
        }
        .disabled(saving)
        .alert(Text("Turn off “\(template.name)”?"), isPresented: $confirmsOff) {
            Button("Turn off", role: .destructive) { Task { await turnOff(template) } }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("The chart and the “× \(template.name)” rows leave this channel. The messages stay. Turning it on again rebuilds the last 24 hours.")
        }
        .alert(Text("Delete “\(template.name)”?"), isPresented: $confirmsDelete) {
            Button("Delete", role: .destructive) { Task { await delete(template) } }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Its chart history is deleted too. The messages stay.")
        }
    }

    @ViewBuilder private func actions(_ template: ChannelTemplate) -> some View {
        Section {
            if template.status == .active {
                Button("Edit") { path.append(.edit(template.id)) }
                    .accessibilityIdentifier("template-detail-edit")
                Button("Turn off", role: .destructive) { confirmsOff = true }
                    .accessibilityIdentifier("template-turn-off")
            } else {
                Button { Task { await turnOn(template) } } label: {
                    HStack {
                        Text("Turn on")
                        if saving { Spacer(); ProgressView() }
                    }
                }
                .accessibilityIdentifier("template-turn-on")
                Button("Delete", role: .destructive) { confirmsDelete = true }
                    .accessibilityIdentifier("template-delete")
            }
        } footer: {
            if let error {
                Text(verbatim: error).foregroundStyle(Theme.negative).accessibilityIdentifier("template-error")
            } else if template.status == .disabled {
                Text("Turning it on rebuilds the last 24 hours from the channel’s messages.")
            }
        }
    }

    private func turnOff(_ template: ChannelTemplate) async {
        await run { await templates.turnOff(template) }
    }

    private func turnOn(_ template: ChannelTemplate) async {
        await run { await templates.activate(template) }
    }

    private func run(_ change: () async -> ChannelTemplatesStore.SaveOutcome) async {
        saving = true
        error = nil
        defer { saving = false }
        switch await change() {
        case .saved: notice = nil
        case .changed: notice = ChannelTemplateError.changed.errorDescription
        case let .failed(message): error = message
        }
    }

    private func delete(_ template: ChannelTemplate) async {
        saving = true
        defer { saving = false }
        if let failure = await templates.delete(template) {
            error = failure
        } else if !path.isEmpty {
            path.removeLast()
        }
    }
}
