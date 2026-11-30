// Inline attachment preview and native links to public message files.
// Exports: MessageAttachmentView, with a bounded thumbnail and a persistent filename link.
// Dependencies: SwiftUI, HibossKit MessageAttachment, and public Markdown attachment metadata.

import HibossKit
import SwiftUI

struct MessageAttachmentView: View {
    let attachment: MessageAttachment
    @State private var documentInfo: MarkdownAttachmentInfo?
    @State private var previewPresented = false

    init(attachment: MessageAttachment) {
        self.attachment = attachment
        // Start from what is already known, so every copy of this view (ViewThatFits builds one per
        // branch) has the same rows and height; copies that disagreed made the Island bounce.
        _documentInfo = State(initialValue: MarkdownAttachmentDocument.cachedInfo(for: attachment.url))
    }

    private var info: MarkdownAttachmentInfo {
        documentInfo ?? MarkdownAttachmentInfo(url: attachment.url)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if attachment.kind == .image {
                Link(destination: attachment.url) {
                    AsyncImage(url: attachment.url) { phase in
                        switch phase {
                        case .success(let image):
                            image.resizable().scaledToFit()
                        case .failure:
                            Label(L("Image unavailable"), systemImage: "photo.badge.exclamationmark")
                                .foregroundStyle(.secondary)
                        case .empty:
                            ProgressView()
                        @unknown default:
                            Image(systemName: "photo").foregroundStyle(.secondary)
                        }
                    }
                    .frame(minWidth: 0, maxWidth: .infinity, minHeight: 0, maxHeight: .infinity)
                    .frame(maxWidth: 280)
                    .frame(height: 180)
                    .background(Color(nsColor: .controlBackgroundColor))
                }
                .accessibilityLabel(L("Open image for \(attachment.filename)"))
                .accessibilityIdentifier("message.attachment.image")
            }
            Link(destination: attachment.url) {
                Label(info.filename, systemImage: "paperclip")
                    .font(.callout)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .accessibilityIdentifier("message.attachment.file")
            if info.isMarkdown {
                Button(L("Preview Markdown"), systemImage: "doc.text.magnifyingglass") {
                    previewPresented = true
                }
                .accessibilityIdentifier("message.attachment.markdown.preview")
            }
        }
        .task(id: attachment.url) {
            documentInfo = MarkdownAttachmentDocument.cachedInfo(for: attachment.url)
            if documentInfo == nil, attachment.kind == .file && attachment.url.pathExtension.isEmpty {
                let resolved = try? await MarkdownAttachmentDocument.inspect(attachment.url)
                if !Task.isCancelled { documentInfo = resolved }
            }
        }
        .sheet(isPresented: $previewPresented) {
            MarkdownAttachmentPreview(url: attachment.url, filename: info.filename)
        }
    }
}
