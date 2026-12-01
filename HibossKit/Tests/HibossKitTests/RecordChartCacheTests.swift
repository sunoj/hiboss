// Verifies the bot-channel chart cache: memory and disk round trips, per channel, and clearing.
import XCTest
@testable import HibossKit

final class RecordChartCacheTests: XCTestCase {
    private var directory: URL!

    override func setUp() {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent("record-cache-\(UUID().uuidString)")
    }

    override func tearDown() {
        try? FileManager.default.removeItem(at: directory)
    }

    func testStoredChartsReadBackFromDiskInANewCache() {
        let charts = [RecordChartFixtures.deploys, RecordChartFixtures.failedDeploys]
        RecordChartCache(directory: directory).store(charts, sessionID: "channel-a")
        let reopened = RecordChartCache(directory: directory)
        XCTAssertEqual(reopened.charts(sessionID: "channel-a"), charts)
        XCTAssertNil(reopened.charts(sessionID: "channel-b"), "each channel has its own charts")
    }

    func testNewerChartsReplaceTheOldOnesAndRemoveAllClears() {
        let cache = RecordChartCache(directory: directory)
        cache.store([RecordChartFixtures.deploys], sessionID: "channel-a")
        cache.store([RecordChartFixtures.invoices], sessionID: "channel-a")
        XCTAssertEqual(RecordChartCache(directory: directory).charts(sessionID: "channel-a")?.map(\.name), ["Invoices"])
        cache.removeAll()
        XCTAssertNil(cache.charts(sessionID: "channel-a"))
        XCTAssertNil(RecordChartCache(directory: directory).charts(sessionID: "channel-a"))
    }

    func testWithoutADirectoryItStillCachesInMemory() {
        let cache = RecordChartCache(directory: nil)
        cache.store([], sessionID: "channel-a")
        XCTAssertEqual(cache.charts(sessionID: "channel-a"), [], "a channel without templates caches an empty list")
    }
}
