// Downloads a message attachment image once into the app's caches folder for the in-app viewer.
// Exports: AttachmentImageFile.local(for:reload:session:) returning the cached local file.
// Dependencies: Foundation and CryptoKit; attachment URLs are public message files.

import CryptoKit
import Foundation

enum AttachmentImageFile {
    static var folder: URL {
        FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
            .appendingPathComponent(Bundle.main.bundleIdentifier ?? "HibossIsland", isDirectory: true)
            .appendingPathComponent("attachment-images", isDirectory: true)
    }

    /// The cached copy named after the URL's hash, so the same attachment is fetched once;
    /// `reload` replaces it, because a copy that failed to decode may be truncated.
    static func local(for url: URL, reload: Bool = false, session: URLSession = .shared) async throws -> URL {
        if url.isFileURL { return url }
        let file = path(for: url)
        if !reload, FileManager.default.fileExists(atPath: file.path) { return file }
        let (download, response) = try await session.download(from: url)
        guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
            try? FileManager.default.removeItem(at: download)
            throw ImagePreviewFailure(message: L("Couldn't open this item."))
        }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        _ = try? FileManager.default.removeItem(at: file)
        try FileManager.default.moveItem(at: download, to: file)
        return file
    }

    static func path(for url: URL) -> URL {
        let digest = Data(SHA256.hash(data: Data(url.absoluteString.utf8))).base64EncodedString()
            .replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: "+", with: "-")
        let ext = url.pathExtension.isEmpty ? "img" : url.pathExtension.lowercased()
        return folder.appendingPathComponent("\(digest.prefix(32)).\(ext)")
    }
}
