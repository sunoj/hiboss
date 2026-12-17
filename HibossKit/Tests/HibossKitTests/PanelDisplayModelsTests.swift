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
        XCTAssertEqual(table.texts, [["a", 812.5.formatted()], ["b", "—"], ["c", "—"]])
        XCTAssertEqual(table.columns.map(\.isNumeric), [false, true])
    }

    func testMixedTextAndNumbersIsNotANumericColumn() {
        let table = PanelTableModel(props: [
            "columns": .array([.object(["id": .string("load"), "label": .string("Load")])]),
            "rows": .array([.object(["load": .number(1)]), .object(["load": .string("high")])]),
        ])
        XCTAssertEqual(table.label, "Table")
        XCTAssertEqual(table.columns.map(\.kind), [.key])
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
        XCTAssertEqual(bars.axis.domain.lowerBound, 0)
        let line = PanelChartModel(kind: .line, props: ["values": .array([.number(9), .number(10)])])
        XCTAssertGreaterThanOrEqual(line.axis.domain.lowerBound, 0)
        XCTAssertLessThan(line.axis.domain.lowerBound, 9)
        XCTAssertGreaterThan(line.axis.domain.upperBound, 10)
        let negative = PanelChartModel(kind: .line, props: ["values": .array([.number(-4), .number(2)])])
        XCTAssertLessThan(negative.axis.domain.lowerBound, -4)
    }

    func testAxisLabelsLandOnRoundValues() {
        XCTAssertEqual(PanelAxis(data: [9, 10]).ticks, [9, 10])
        XCTAssertEqual(PanelAxis(data: [11, 9], min: 0).ticks, [0, 6, 12])
        XCTAssertEqual(PanelAxis(data: [1.1, 1.2]).ticks, [1.1, 1.2].map { ($0 * 10).rounded() / 10 })
    }

    func testWindowedChartKeepsTheLatestSamplesAndSaysHowManyOfTheWindow() {
        let chart = PanelChartModel(kind: .line, props: [
            "values": .array([.number(1), .number(2), .null, .number(4)]), "window": .number(3),
        ])
        XCTAssertEqual(chart.values, [2, nil, 4])
        XCTAssertEqual(chart.gaps, [1...1])
        XCTAssertEqual(chart.countText, "2 of 3 samples · gaps: 1")
        let empty = PanelChartModel(kind: .line, props: ["values": .array([]), "window": .number(60)])
        XCTAssertEqual(empty.emptyText, "Collecting · 0 of 60 samples")
    }

    func testTypedColumnsGivePillsDetailsAndMutedRows() throws {
        let fixture = try PanelFixture(name: "v3", data: Data(contentsOf: PanelNativeDisplayRenderTests.v3Example))
        let element = try XCTUnwrap(fixture.spec.elements["boxes"])
        let table = PanelTableModel(props: resolvedElementProps(element.props, state: fixture.initialState))
        XCTAssertEqual(table.columns.map(\.kind), [.key, .status, .number, .number])
        let kestrel = table.rows[2]
        XCTAssertEqual(kestrel.cells[1].tone, .warning)
        XCTAssertEqual(kestrel.cells[1].detail, "tailnet policy does not permit SSH as builder")
        XCTAssertTrue(kestrel.cells[2].isMissing)
        XCTAssertFalse(table.rows[0].isMuted)
        XCTAssertTrue(table.rows[3].isMuted)
        XCTAssertNil(table.rows[0].cells[1].detail, "an empty detail field adds no second line")
    }

    func testDistributionHeadlineCountsItsSegmentsOfTheWhole() throws {
        let fixture = try PanelFixture(name: "v3", data: Data(contentsOf: PanelNativeDisplayRenderTests.v3Example))
        let element = try XCTUnwrap(fixture.spec.elements["states"])
        let model = PanelDistributionModel(props: resolvedElementProps(element.props, state: fixture.initialState))
        XCTAssertEqual(model.heroText, "9")
        XCTAssertEqual(model.heroCaption, "of 19 boxes")
        XCTAssertEqual(model.segments.map(\.tone), [.positive, .active, .warning, .muted])
        let partial = PanelDistributionModel(props: [
            "segments": .array([.object(["id": .string("a"), "tone": .string("bogus")])]),
            "values": .object(["a": .number(-2), "z": .number(5)]),
        ])
        XCTAssertEqual(partial.total, 0, "a negative count and an unknown id add nothing")
        XCTAssertEqual(partial.segments.first?.tone, .muted)
    }

    func testNamedBarsUseTheLogScaleAndPaintBarsPastTheThreshold() throws {
        let fixture = try PanelFixture(name: "v3", data: Data(contentsOf: PanelNativeDisplayRenderTests.v3Example))
        let element = try XCTUnwrap(fixture.spec.elements["disk"])
        let bars = PanelBarsModel(props: resolvedElementProps(element.props, state: fixture.initialState))
        XCTAssertTrue(bars.horizontal)
        XCTAssertEqual(bars.rows.map(\.tone), [.active, .active, .active, .warning])
        XCTAssertEqual(bars.rows.map(\.fraction), bars.rows.map(\.fraction).sorted(by: >))
        XCTAssertEqual(bars.footnote, "GiB · log scale · highlighted below 64")
        let mismatch = PanelBarsModel(props: [
            "categories": .array([.string("a")]), "values": .array([.number(0), .number(3)]), "scale": .string("log"),
        ])
        XCTAssertEqual(mismatch.rows.count, 1)
        XCTAssertNil(mismatch.rows[0].value, "a non-positive value on a log scale is a gap")
        XCTAssertEqual(mismatch.footnote, "log scale · 1 of 2 bars labelled")
    }
}

