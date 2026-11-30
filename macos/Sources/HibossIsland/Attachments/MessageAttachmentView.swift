// Inline attachment preview and native links to public message files.
// Exports: MessageAttachmentView, with a bounded thumbnail and a persistent filename link.
// Dependencies: SwiftUI, HibossKit MessageAttachment, and public Markdown attachment metadata.

import HibossKit
import SwiftUI

struct MessageAttachmentView: View {
    /// Who resolves an extensionless upload's real name: this view, or a parent that shows several
    /// copies of it (a ViewThatFits builds one per branch) and must give them one answer.
    enum Resolution {
        case own
        case shared(MarkdownAttachmentInfo?)
    }

    let attachment: MessageAttachment
    private let resolution: Resolution
    @State private var documentInfo: MarkdownAttachmentInfo?
    @State private var previewPresented = false

    init(attachment: MessageAttachment, resolution: Resolution = .own) {
        self.attachment = attachment
        self.resolution = resolution
        _documentInfo = State(initialValue: MarkdownAttachmentDocument.cachedInfo(for: attachment.url))
    }

    private var info: MarkdownAttachmentInfo {
        let known: MarkdownAttachmentInfo? = switch resolution {
        case .own: documentInfo
        case let .shared(shared): shared
        }
        return known ?? MarkdownAttachmentInfo(url: attachment.url)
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
            guard case .own = resolution else { return }
            documentInfo = await Self.resolve(attachment)
        }
        .sheet(isPresented: $previewPresented) {
            MarkdownAttachmentPreview(url: attachment.url, filename: info.filename)
        }
    }

    /// The real name of an extensionless upload, once per URL; a failure keeps whatever is known.
    static func resolve(_ attachment: MessageAttachment) async -> MarkdownAttachmentInfo? {
        if let cached = MarkdownAttachmentDocument.cachedInfo(for: attachment.url) { return cached }
        guard attachment.kind == .file, attachment.url.pathExtension.isEmpty else { return nil }
        let resolved = try? await MarkdownAttachmentDocument.inspect(attachment.url)
        return resolved ?? MarkdownAttachmentDocument.cachedInfo(for: attachment.url)
    }
}
