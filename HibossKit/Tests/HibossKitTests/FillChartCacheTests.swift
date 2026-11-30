// Verifies the bot-channel chart cache: memory and disk round trips, per channel, and clearing.
import XCTest
@testable import HibossKit

final class FillChartCacheTests: XCTestCase {
    private var directory: URL!

    override func setUp() {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent("chart-cache-\(UUID().uuidString)")
    }

    override func tearDown() {
        try? FileManager.default.removeItem(at: directory)
    }

    private func chart(fills: Int) -> FillChart {
        FillChart(buckets: [.init(hour: "2026-11-30T10", fills: fills, priced: fills, netUnits: 1234)],
                  providers: [.init(provider: "alpha", priced: fills, fills: fills, netUnits: 1234)],
                  lastFillAt: Date(timeIntervalSince1970: 1_796_000_400))
    }

    func testAStoredChartReadsBackFromDiskInANewCache() {
        FillChartCache(directory: directory).store(chart(fills: 3), sessionID: "channel-a")
        let reopened = FillChartCache(directory: directory)
        XCTAssertEqual(reopened.chart(sessionID: "channel-a"), chart(fills: 3))
        XCTAssertNil(reopened.chart(sessionID: "channel-b"), "each channel has its own chart")
    }

    func testANewerChartReplacesTheOldOneAndRemoveAllClears() {
        let cache = FillChartCache(directory: directory)
        cache.store(chart(fills: 3), sessionID: "channel-a")
        cache.store(chart(fills: 5), sessionID: "channel-a")
        XCTAssertEqual(FillChartCache(directory: directory).chart(sessionID: "channel-a")?.fills, 5)
        cache.removeAll()
        XCTAssertNil(cache.chart(sessionID: "channel-a"))
        XCTAssertNil(FillChartCache(directory: directory).chart(sessionID: "channel-a"))
    }

    func testWithoutADirectoryItStillCachesInMemory() {
        let cache = FillChartCache(directory: nil)
        cache.store(chart(fills: 2), sessionID: "channel-a")
        XCTAssertEqual(cache.chart(sessionID: "channel-a")?.fills, 2)
    }
}
