// The last chart each bot channel showed, kept in memory and on disk so reopening a channel draws
// at once and refreshes behind it. Exports FillChartCache. Dependencies: Foundation, CryptoKit.
import CryptoKit
import Foundation

public final class FillChartCache: @unchecked Sendable {
    public static let shared = FillChartCache(directory: FileManager.default
        .urls(for: .cachesDirectory, in: .userDomainMask).first?
        .appendingPathComponent("hiboss/channel-charts", isDirectory: true))

    private let directory: URL?
    private let lock = NSLock()
    private var memory: [String: FillChart] = [:]

    public init(directory: URL?) {
        self.directory = directory
    }

    /// The chart this channel last loaded, if any; reading never touches the network.
    public func chart(sessionID: String) -> FillChart? {
        lock.lock()
        defer { lock.unlock() }
        if let cached = memory[sessionID] { return cached }
        guard let file = file(sessionID), let data = try? Data(contentsOf: file),
              let chart = try? JSONDecoder().decode(FillChart.self, from: data) else { return nil }
        memory[sessionID] = chart
        return chart
    }

    public func store(_ chart: FillChart, sessionID: String) {
        lock.lock()
        defer { lock.unlock() }
        guard memory[sessionID] != chart else { return }
        memory[sessionID] = chart
        guard let directory, let file = file(sessionID), let data = try? JSONEncoder().encode(chart) else { return }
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
