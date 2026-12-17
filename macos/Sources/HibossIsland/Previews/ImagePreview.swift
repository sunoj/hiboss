// In-app image viewer for a downloaded original: fit, zoom, retry, open original and Escape/Close.
// Exports: ImagePreview (shared by Box items and message attachments) and ImagePreviewFailure.
// Dependencies: SwiftUI, AppKit and ImageIO; callers supply the local file and the close action.

import AppKit
import ImageIO
import SwiftUI

/// A load failure with the text the viewer shows under "Image unavailable".
struct ImagePreviewFailure: Error {
    let message: String
}

struct ImagePreview: View {
    let title: String
    /// Prefix of the accessibility identifiers ("box" keeps box.image.preview and friends).
    let identifier: String
    /// The local original; `reload` is true on Retry, when a cached copy may be the broken one.
    let source: (_ reload: Bool) async throws -> URL
    let close: () -> Void
    /// A sheet keeps the viewer bounded; a window of its own lets it grow with the window.
    var maxSize = CGSize(width: 1200, height: 900)
    @State private var image: NSImage?
    @State private var file: URL?
    @State private var error: String?
    @State private var zoom: CGFloat?
    @State private var fittedScale: CGFloat = 1
    @State private var attempt = 0

    var body: some View {
        VStack(spacing: 0) {
            toolbar.padding()
            Divider()
            content.frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .frame(minWidth: 480, idealWidth: 900, maxWidth: maxSize.width,
               minHeight: 360, idealHeight: 650, maxHeight: maxSize.height)
        .background(TodayStyle.surface)
        .task(id: attempt) { await load() }
        .accessibilityIdentifier("\(identifier).image.preview")
    }

    private var toolbar: some View {
        HStack {
            Text(verbatim: title).font(.headline).lineLimit(1)
            Spacer()
            Button(L("Fit")) { zoom = nil }.disabled(image == nil)
            Button { zoom = max(0.1, (zoom ?? fittedScale) / 1.5) } label: {
                Image(systemName: "minus.magnifyingglass")
            }.disabled(image == nil).accessibilityLabel(L("Zoom out"))
            Button { zoom = min(4, (zoom ?? fittedScale) * 1.5) } label: {
                Image(systemName: "plus.magnifyingglass")
            }.disabled(image == nil).accessibilityLabel(L("Zoom in"))
            if let file { Link(L("Open original"), destination: file) }
            Button(L("Close"), action: close).keyboardShortcut(.cancelAction)
                .accessibilityIdentifier("\(identifier).preview.close")
        }
    }

    @ViewBuilder private var content: some View {
        if let image {
            GeometryReader { geometry in
                let fit = min(1, geometry.size.width / image.size.width,
                              geometry.size.height / image.size.height)
                let scale = zoom ?? fit
                ScrollView([.horizontal, .vertical]) {
                    PreviewImageView(image: image, identifier: "\(identifier).preview.image")
                        .frame(width: image.size.width * scale, height: image.size.height * scale)
                        .frame(minWidth: geometry.size.width, minHeight: geometry.size.height)
                }
                .onAppear { fittedScale = fit }
                .onChange(of: geometry.size) { fittedScale = fit }
            }
        } else if let error {
            VStack(spacing: 12) {
                Label(L("Image unavailable"), systemImage: "photo")
                Text(verbatim: error).foregroundStyle(.secondary)
                Button(L("Retry image")) { attempt += 1 }
            }.padding()
        } else { ProgressView(L("Loading image…")) }
    }

    private func load() async {
        error = nil
        let url: URL
        do { url = try await source(attempt > 0) } catch {
            if !Task.isCancelled {
                self.error = (error as? ImagePreviewFailure)?.message ?? L("Couldn't open this item.")
            }
            return
        }
        let decoded = await Task.detached(priority: .userInitiated) {
            guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil as CGImage? }
            return CGImageSourceCreateImageAtIndex(source, 0, nil)
        }.value
        guard !Task.isCancelled else { return }
        guard let decoded else {
            error = L("Image unavailable")
            return
        }
        image = NSImage(cgImage: decoded, size: NSSize(width: decoded.width, height: decoded.height))
        file = url
    }
}

private struct PreviewImageView: NSViewRepresentable {
    let image: NSImage
    let identifier: String

    func makeNSView(context: Context) -> NSImageView {
        let view = NSImageView()
        view.imageScaling = .scaleProportionallyUpOrDown
        view.identifier = NSUserInterfaceItemIdentifier(identifier)
        return view
    }

    func updateNSView(_ view: NSImageView, context: Context) { view.image = image }

    func sizeThatFits(_ proposal: ProposedViewSize, nsView: NSImageView, context: Context) -> CGSize? {
        guard let width = proposal.width, let height = proposal.height else { return nil }
        return CGSize(width: width, height: height)
    }
}
