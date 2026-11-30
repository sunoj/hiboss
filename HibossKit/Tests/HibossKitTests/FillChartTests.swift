// Covers the cross-client aggregation contract and the cumulative display of signed reported amounts.
// An unpriced bucket contributes no amount to the priced subtotal.
import XCTest
@testable import HibossKit

final class FillChartTests: XCTestCase {
    func testSignedAmountsRemainExactUntilDisplay() throws {
        let text = """
        {"buckets":[
          {"hour":"2026-01-01T01","fills":1,"priced":1,"net_units":619},
          {"hour":"2026-01-01T02","fills":1,"priced":0,"net_units":0},
          {"hour":"2026-01-01T03","fills":1,"priced":1,"net_units":-100}
        ],"providers":[]}
        """
        let chart = try JSONDecoder().decode(FillChart.self, from: Data(text.utf8))
        XCTAssertEqual(chart.cumulative, [0.0619, 0.0619, 0.0519])
    }
}
