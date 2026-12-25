// Inline note drafts with photo selection and retry-safe submission. The
// character count shows only near the limit. Uses PhotosUI, HibossKit and image preparation.
import HibossKit
import PhotosUI
import SwiftUI

struct SessionNoteComposer<ModePicker: View>: View {
    let sessionID: String
    let api: any SessionNotesServing
    @ObservedObject var thread: SessionThreadState
    let onSent: (SessionNote) -> Void
    let onCommandSent: () -> Void
    @ViewBuilder let modePicker: () -> ModePicker
    @FocusState private var editing: Bool
    @State private var selection: [PhotosPickerItem] = []
    @State private var loading = false
    /// The count appears from 90% of the 4000-character limit.
    private static var countShownFrom: Int { 3600 }
    private var trimmed: String { thread.noteText.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var invocation: SessionCommandInvocation? { thread.commands.invocation(in: thread.noteText) }
    private var canSend: Bool {
        if let invocation { return !invocation.lacksRequiredInput && thread.images.isEmpty }
        if thread.commands.refused != nil { return false }
        // A half-typed command name must not go out as a note.
        return thread.commands.suggestions(for: thread.noteText).isEmpty
            && (!trimmed.isEmpty || !thread.images.isEmpty)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Space.xs) {
            SessionCommandSuggestions(thread: thread) { editing = true }
            thumbnails
            if let error = thread.sendError { Text(verbatim: error).font(.caption).foregroundStyle(Theme.ink2) }
            HStack(alignment: .center, spacing: 4) {
                modePicker()
                PhotosPicker(selection: $selection,
                             maxSelectionCount: max(1, 4 - thread.images.count), matching: .images) {
                    Image(systemName: "plus")
                        .frame(width: 36, height: 36)
                        .background(.primary.opacity(0.08), in: Circle())
                        .frame(width: 44, height: 48)
                        .contentShape(Rectangle())
                }.accessibilityLabel("Add images").disabled(thread.sending || loading || thread.images.count == 4)
                draftField
                Button(action: send) {
                    Group {
                        if thread.sending { ProgressView() }
                        else { Image(systemName: "arrow.up") }
                    }
                    .frame(width: 36, height: 36)
                    .background(.primary.opacity(0.08), in: Circle())
                    .frame(width: 44, height: 48)
                    .contentShape(Rectangle())
                }.buttonStyle(.plain).accessibilityLabel(invocation == nil ? Text("Send note") : Text("Send command"))
                    .disabled(thread.sending || loading || !canSend)
                    .accessibilityIdentifier("send-session-note")
            }
            .background(Theme.surface, in: Capsule())
            .overlay { Capsule().strokeBorder(.primary.opacity(0.09)) }
            .fixedSize(horizontal: false, vertical: true)
            if thread.noteText.unicodeScalars.count >= Self.countShownFrom {
                Text(verbatim: "\(thread.noteText.unicodeScalars.count) / 4000")
                    .font(.caption2).foregroundStyle(Theme.ink2)
            }
        }
            .onChange(of: thread.noteText) { _, text in
                // Not `.task(id:)`: the next keystroke would cancel the request.
                if text == "/" { Task { await thread.loadCommands(sessionID: sessionID, api: api as? any SessionCommandsServing) } }
            }
            .onChange(of: selection) { _, items in
                if !items.isEmpty { Task { await loadImages(items) } }
            }
    }

    @ViewBuilder
    private var thumbnails: some View {
        if !thread.images.isEmpty {
            ScrollView(.horizontal) {
                HStack(spacing: Space.xs) {
                    ForEach(thread.images.indices, id: \.self) { index in
                        if let image = UIImage(data: thread.images[index].data) {
                            Image(uiImage: image).resizable().scaledToFill().frame(width: 64, height: 64)
                                .clipped().overlay(alignment: .topTrailing) {
                                    Button { thread.images.remove(at: index) } label: {
                                        Image(systemName: "xmark.circle.fill")
                                            .frame(width: ControlMetric.minTap, height: ControlMetric.minTap,
                                                   alignment: .topTrailing)
                                            .contentShape(Rectangle())
                                    }.buttonStyle(.plain).accessibilityLabel("Remove image")
                                        .disabled(thread.sending || loading)
                                }
                        }
                    }
                }
            }.accessibilityIdentifier("session-note-thumbnails")
        }
    }

    private var draftField: some View {
        TextField("", text: $thread.noteText,
                  prompt: Text("Write a note…").foregroundStyle(Theme.ink2), axis: .vertical)
            .lineLimit(editing ? 1...5 : 1...1).textFieldStyle(.plain)
            .padding(.horizontal, Space.s).padding(.vertical, Space.xs)
            .frame(minHeight: 48)
            .accessibilityIdentifier("session-note-body").disabled(thread.sending).focused($editing)
            .onChange(of: thread.noteText) { _, value in
                if value.unicodeScalars.count > 4000 {
                    thread.noteText = String(String.UnicodeScalarView(value.unicodeScalars.prefix(4000)))
                }
            }
    }

    private func loadImages(_ items: [PhotosPickerItem]) async {
        loading = true
        defer {
            loading = false
            selection = []
        }
        do {
            for item in items where thread.images.count < 4 {
                guard let data = try await item.loadTransferable(type: Data.self) else { continue }
                thread.images.append(try SessionNoteImagePreparation.prepare(data))
            }
        } catch { thread.sendError = error.localizedDescription }
    }

    private func send() {
        guard !thread.sending, canSend else { return }
        if let invocation {
            Task {
                guard await thread.send(invocation, sessionID: sessionID, api: api) else { return }
                editing = false
                onCommandSent()
            }
            return
        }
        guard trimmed.unicodeScalars.count <= 4000 else { return }
        if thread.attempt?.body != trimmed || thread.attempt?.images != thread.images {
            thread.attempt = (trimmed, thread.images, UUID().uuidString)
        }
        guard let attempt = thread.attempt else { return }
        thread.sending = true
        thread.sendError = nil
        Task {
            defer { thread.sending = false }
            do {
                let note = try await api.createSessionNote(
                    sessionID: sessionID, body: attempt.body, images: attempt.images,
                    idempotencyKey: attempt.key)
                onSent(note)
                editing = false
                thread.noteText = ""
                thread.images = []
                thread.attempt = nil
            } catch { thread.sendError = error.localizedDescription }
        }
    }
}
