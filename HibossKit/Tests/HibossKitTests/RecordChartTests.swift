// Record chart numbers: amounts formatted from a template's unit and decimals ("$" a prefix, any
// other unit a suffix after a thin space), the running total in display units, and count wording.
// Dependencies: XCTest, HibossKit and RecordChartFixtures.
import XCTest
@testable import HibossKit

final class RecordChartTests: XCTestCase {
    private let english = Locale(identifier: "en_US")

    func testValuesUseTheTemplatesUnitAndDecimals() {
        XCTAssertEqual(RecordFormat.value(units: 130_500, unit: "$", decimals: 2, locale: english), "$1,305.00")
        XCTAssertEqual(RecordFormat.value(units: -150, unit: "$", decimals: 2, locale: english), "-$1.50")
        XCTAssertEqual(RecordFormat.value(units: 3_206, unit: "s", decimals: 0, locale: english), "3,206\u{2009}s")
        XCTAssertEqual(RecordFormat.value(units: 12_345, unit: "ms", decimals: 1, locale: english), "1,234.5\u{2009}ms")
        XCTAssertEqual(RecordFormat.value(units: 7, unit: "", decimals: 0, locale: english), "7")
        XCTAssertEqual(RecordFormat.value(units: 4_900, unit: "€", decimals: 2, locale: english), "€49.00",
                       "$ € £ ¥ are prefixes (tracked-events design, unit rule)")
        XCTAssertEqual(RecordFormat.value(units: 4_900, unit: "kr", decimals: 2, locale: english), "49.00\u{2009}kr")
    }

    func testCountsUseTheTemplateNameWhenItReadsAsAPlural() {
        XCTAssertEqual(RecordFormat.count(74, "Deploys", locale: english), "74 deploys")
        XCTAssertEqual(RecordFormat.count(1, "Failed deploys", locale: english), "1 failed deploy")
        XCTAssertEqual(RecordFormat.count(3, "Billing", locale: english), kitL("\(3) events"))
        XCTAssertEqual(RecordFormat.times(3, "Invoices"), "3 × Invoices")
    }

    func testRunningTotalIsInDisplayUnits() {
        let chart = RecordChart(templateID: "t", name: "Invoices", unit: "$", decimals: 2, hasValue: true, buckets: [
            .init(hour: "2026-01-01T01", events: 1, valued: 1, valueUnits: 4_900),
            .init(hour: "2026-01-01T02", events: 1, valued: 0, valueUnits: 0),
            .init(hour: "2026-01-01T03", events: 1, valued: 1, valueUnits: -900),
        ])
        XCTAssertEqual(chart.cumulative, [49, 49, 40])
        XCTAssertEqual(chart.events, 3)
        XCTAssertEqual(chart.valued, 2)
        XCTAssertEqual(RecordChartFixtures.deploys.template.seriesNames, ["api", "web", "worker"])
    }
}
