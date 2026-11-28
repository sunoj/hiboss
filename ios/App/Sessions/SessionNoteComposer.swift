// Inline note drafts with photo selection and retry-safe submission. The
// character count shows only near the limit. Uses PhotosUI, HibossKit and image preparation.
import HibossKit
import PhotosUI
import SwiftUI

struct SessionNoteComposer<ModePicker: View>: View {
    let sessionID: String
    let api: any SessionNotesServing
    let onSent: (SessionNote) -> Void
    @ViewBuilder let modePicker: () -> ModePicker
    @State private var bodyText = ""
    @FocusState private var editing: Bool
    @State private var sending = false
    @State private var error: String?
    @State private var attempt: (body: String, images: [SessionNoteUpload], key: String)?
    @State private var selection: [PhotosPickerItem] = []
    @State private var images: [SessionNoteUpload] = []
    @State private var loading = false
    /// The count appears from 90% of the 4000-character limit.
    private static var countShownFrom: Int { 3600 }
    private var trimmed: String { bodyText.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        VStack(alignment: .leading, spacing: Space.xs) {
            thumbnails
            if let error { Text(verbatim: error).font(.caption).foregroundStyle(Theme.ink2) }
            HStack(alignment: .center, spacing: 4) {
                modePicker()
                PhotosPicker(selection: $selection,
                             maxSelectionCount: max(1, 4 - images.count), matching: .images) {
                    Image(systemName: "plus")
                        .frame(width: 36, height: 36)
                        .background(.primary.opacity(0.08), in: Circle())
                        .frame(width: 44, height: 48)
                        .contentShape(Rectangle())
                }.accessibilityLabel("Add images").disabled(sending || loading || images.count == 4)
                draftField
                Button(action: send) {
                    Group {
                        if sending { ProgressView() }
                        else { Image(systemName: "arrow.up") }
                    }
                    .frame(width: 36, height: 36)
                    .background(.primary.opacity(0.08), in: Circle())
                    .frame(width: 44, height: 48)
                    .contentShape(Rectangle())
                }.buttonStyle(.plain).accessibilityLabel("Send note")
                    .disabled(sending || loading || (trimmed.isEmpty && images.isEmpty))
                    .accessibilityIdentifier("send-session-note")
            }
            .background(Theme.surface, in: Capsule())
            .overlay { Capsule().strokeBorder(.primary.opacity(0.09)) }
            .fixedSize(horizontal: false, vertical: true)
            if bodyText.unicodeScalars.count >= Self.countShownFrom {
                Text(verbatim: "\(bodyText.unicodeScalars.count) / 4000")
                    .font(.caption2).foregroundStyle(Theme.ink2)
            }
        }
            .onChange(of: selection) { _, items in
                if !items.isEmpty { Task { await loadImages(items) } }
            }
    }

    @ViewBuilder
    private var thumbnails: some View {
        if !images.isEmpty {
            ScrollView(.horizontal) {
                HStack(spacing: Space.xs) {
                    ForEach(images.indices, id: \.self) { index in
                        if let image = UIImage(data: images[index].data) {
                            Image(uiImage: image).resizable().scaledToFill().frame(width: 64, height: 64)
                                .clipped().overlay(alignment: .topTrailing) {
                                    Button { images.remove(at: index) } label: {
                                        Image(systemName: "xmark.circle.fill")
                                            .frame(width: ControlMetric.minTap, height: ControlMetric.minTap,
                                                   alignment: .topTrailing)
                                            .contentShape(Rectangle())
                                    }.buttonStyle(.plain).accessibilityLabel("Remove image")
                                        .disabled(sending || loading)
                                }
                        }
                    }
                }
            }.accessibilityIdentifier("session-note-thumbnails")
        }
    }

    private var draftField: some View {
        TextField("", text: $bodyText,
                  prompt: Text("Write a note…").foregroundStyle(Theme.ink2), axis: .vertical)
            .lineLimit(editing ? 1...5 : 1...1).textFieldStyle(.plain)
            .padding(.horizontal, Space.s).padding(.vertical, Space.xs)
            .frame(minHeight: 48)
            .accessibilityIdentifier("session-note-body").disabled(sending).focused($editing)
            .onChange(of: bodyText) { _, value in
                if value.unicodeScalars.count > 4000 {
                    bodyText = String(String.UnicodeScalarView(value.unicodeScalars.prefix(4000)))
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
            for item in items where images.count < 4 {
                guard let data = try await item.loadTransferable(type: Data.self) else { continue }
                images.append(try SessionNoteImagePreparation.prepare(data))
            }
        } catch { self.error = error.localizedDescription }
    }

    private func send() {
        guard !sending, (!trimmed.isEmpty || !images.isEmpty),
              trimmed.unicodeScalars.count <= 4000 else { return }
        if attempt?.body != trimmed || attempt?.images != images {
            attempt = (trimmed, images, UUID().uuidString)
        }
        guard let attempt else { return }
        sending = true
        error = nil
        Task {
            defer { sending = false }
            do {
                let note = try await api.createSessionNote(
                    sessionID: sessionID, body: attempt.body, images: attempt.images,
                    idempotencyKey: attempt.key)
                onSent(note)
                editing = false
                bodyText = ""
                images = []
                self.attempt = nil
            } catch { self.error = error.localizedDescription }
        }
    }
}
