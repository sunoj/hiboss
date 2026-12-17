// Verifies binding resolution and the native Table and chart models against the old web leaf.
// Exports: PanelDisplayModelsTests.
// Dependencies: XCTest, PanelValue, PanelExampleFixtures and PanelDisplayModels.

import XCTest
@testable import HibossKit

final class PanelDisplayModelsTests: XCTestCase {
    func testBoundChartResolvesItsSeriesFromStateBeforeRendering() {
        let definition: [String: PanelValue] = [
            "type": .string("LineChart"),
            "values": .object(["$state": .string("/task/series")]),
        ]
        let state: PanelValue = .object([
            "task": .object(["series": .array([.number(12), .null, .number(18)])]),
        ])

        let rendered = resolvedElementProps(definition, state: state)

        XCTAssertEqual(rendered["values"], .array([.number(12), .null, .number(18)]))
    }

    func testLiteralChartValuesAndNullGapsRemainUnchanged() {
        let definition: [String: PanelValue] = [
            "type": .string("LineChart"),
            "values": .array([.number(4), .null, .number(9)]),
        ]

        let rendered = resolvedElementProps(definition, state: .object([:]))

        XCTAssertEqual(rendered, definition)
    }

    func testBoundTableRowsResolveIntoRowsBeforeRendering() {
        let definition: [String: PanelValue] = [
            "type": .string("Table"),
            "columns": .array([.object(["id": .string("box"), "label": .string("Box")])]),
            "rowsBinding": .object(["$state": .string("/task/rows")]),
        ]
        let rows: PanelValue = .array([.object(["box": .string("box-a")]), .object(["box": .string("box-b")])])
        let state: PanelValue = .object(["task": .object(["rows": rows])])

        let rendered = resolvedElementProps(definition, state: state)

        XCTAssertEqual(rendered["rows"], rows)
        XCTAssertNil(rendered["rowsBinding"])
    }

    func testLiteralTableRowsKeepPrecedenceOverBoundRows() {
        let literal: PanelValue = .array([.object(["box": .string("literal")])])
        let definition: [String: PanelValue] = [
            "type": .string("Table"),
            "columns": .array([.object(["id": .string("box"), "label": .string("Box")])]),
            "rows": literal,
            "rowsBinding": .object(["$state": .string("/task/rows")]),
        ]
        let state: PanelValue = .object(["task": .object(["rows": .array([.object(["box": .string("bound")])])])])

        let rendered = resolvedElementProps(definition, state: state)

        XCTAssertEqual(rendered["rows"], literal)
        XCTAssertNil(rendered["rowsBinding"])
    }

    func testWallDisplayDefinitionFindsChartWithoutSummaryMetadata() throws {
        let fixture = try XCTUnwrap(
            PanelExampleFixtures.load().first { $0.name == "download-progress.json" }
        )

        XCTAssertNil(fixture.summary)
        XCTAssertEqual(fixture.wallDisplayDefinition?["type"], .string("LineChart"))
        XCTAssertEqual(
            fixture.wallDisplayDefinition?["values"],
            .array([.number(142), .number(156), .number(171), .null, .number(184),
                    .number(179), .number(191), .number(188), .number(196), .number(202)])
        )
    }

    func testTableShowsMissingAndNullCellsAsDashAndSkipsRowsThatAreNotObjects() {
        let table = PanelTableModel(props: [
            "label": .string("Boxes"),
            "columns": .array([.object(["id": .string("box"), "label": .string("Box")]),
                               .object(["id": .string("free"), "label": .string("Free")])]),
            "rows": .array([.object(["box": .string("a"), "free": .number(812.5)]),
                            .string("not a row"), .object(["box": .string("b"), "free": .null]),
                            .object(["box": .string("c")])]),
        ])
        XCTAssertEqual(table.rows, [["a", 812.5.formatted()], ["b", "—"], ["c", "—"]])
        XCTAssertEqual(table.columns.map(\.isNumeric), [false, true])
    }

    func testMixedTextAndNumbersIsNotANumericColumn() {
        let table = PanelTableModel(props: [
            "columns": .array([.object(["id": .string("load"), "label": .string("Load")])]),
            "rows": .array([.object(["load": .number(1)]), .object(["load": .string("—")])]),
        ])
        XCTAssertEqual(table.label, "Table")
        XCTAssertEqual(table.columns.map(\.isNumeric), [false])
    }

    func testEveryExampleTableKeepsAllColumnsAndRows() throws {
        var checked = 0
        for fixture in try PanelExampleFixtures.load() {
            for element in fixture.spec.elements.values where element.type == "Table" {
                let props = resolvedElementProps(element.props, state: fixture.initialState)
                let table = PanelTableModel(props: props)
                XCTAssertEqual(table.columns.count, props["columns"]?.array?.count, fixture.name)
                XCTAssertEqual(table.rows.count, props["rows"]?.array?.count, fixture.name)
                XCTAssertFalse(table.rows.isEmpty, fixture.name)
                checked += 1
            }
        }
        XCTAssertGreaterThan(checked, 0, "no example table was checked")
    }

    func testChartKeepsNullsAsGapsAndSplitsLinesAtThem() {
        let chart = PanelChartModel(kind: .line, props: [
            "values": .array([.number(9), .null, .string("x"), .number(10), .number(11)]),
        ])
        XCTAssertEqual(chart.values, [9, nil, nil, 10, 11])
        XCTAssertEqual(chart.samples.map(\.segment), [0, 2, 2])
        XCTAssertEqual(chart.samples.map(\.id), [0, 3, 4])
        XCTAssertEqual(chart.sampleCount, 3)
        XCTAssertEqual(chart.gapCount, 2)
        XCTAssertEqual(chart.last, 11)
    }

    func testAllGapSeriesHasNoSamplesInsteadOfZeros() {
        let chart = PanelChartModel(kind: .line, props: ["values": .array([.null, .null, .null])])
        XCTAssertEqual(chart.sampleCount, 0)
        XCTAssertEqual(chart.gapCount, 3)
        XCTAssertTrue(chart.samples.isEmpty)
        XCTAssertNil(chart.last)
    }

    func testBarsStartAtZeroAndANonNegativeLineNeverDipsBelowIt() {
        let bars = PanelChartModel(kind: .bar, props: ["values": .array([.number(1320), .number(1710)])])
        XCTAssertEqual(bars.domain.lowerBound, 0)
        let line = PanelChartModel(kind: .line, props: ["values": .array([.number(9), .number(10)])])
        XCTAssertGreaterThanOrEqual(line.domain.lowerBound, 0)
        XCTAssertLessThan(line.domain.lowerBound, 9)
        XCTAssertGreaterThan(line.domain.upperBound, 10)
        let negative = PanelChartModel(kind: .line, props: ["values": .array([.number(-4), .number(2)])])
        XCTAssertLessThan(negative.domain.lowerBound, -4)
    }
}
