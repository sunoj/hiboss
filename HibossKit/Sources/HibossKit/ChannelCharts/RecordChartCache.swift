// The last charts each bot channel showed, kept in memory and on disk so reopening a channel draws
// at once and refreshes behind it. Both apps clear it on sign-out or an account switch.
// Exports RecordChartCache. Dependencies: Foundation, CryptoKit, RecordChart.
import CryptoKit
import Foundation

public final class RecordChartCache: @unchecked Sendable {
    public static let shared = RecordChartCache(directory: FileManager.default
        .urls(for: .cachesDirectory, in: .userDomainMask).first?
        .appendingPathComponent("hiboss/channel-records", isDirectory: true))

    private let directory: URL?
    private let lock = NSLock()
    private var memory: [String: [RecordChart]] = [:]

    public init(directory: URL?) {
        self.directory = directory
    }

    /// The charts this channel last loaded, if any; reading never touches the network.
    public func charts(sessionID: String) -> [RecordChart]? {
        lock.lock()
        defer { lock.unlock() }
        if let cached = memory[sessionID] { return cached }
        guard let file = file(sessionID), let data = try? Data(contentsOf: file),
              let charts = try? JSONDecoder().decode([RecordChart].self, from: data) else { return nil }
        memory[sessionID] = charts
        return charts
    }

    public func store(_ charts: [RecordChart], sessionID: String) {
        lock.lock()
        defer { lock.unlock() }
        guard memory[sessionID] != charts else { return }
        memory[sessionID] = charts
        guard let directory, let file = file(sessionID), let data = try? JSONEncoder().encode(charts) else { return }
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try? data.write(to: file, options: .atomic)
    }

    /// Signing out or switching accounts drops every cached chart.
    public func removeAll() {
        lock.lock()
        defer { lock.unlock() }
        memory = [:]
        if let directory { try? FileManager.default.removeItem(at: directory) }
    }

    private func file(_ sessionID: String) -> URL? {
        let name = SHA256.hash(data: Data(sessionID.utf8)).map { String(format: "%02x", $0) }.joined()
        return directory?.appendingPathComponent("\(name).json")
    }
}
