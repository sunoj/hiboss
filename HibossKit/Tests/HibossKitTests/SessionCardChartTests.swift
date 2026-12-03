// Checks the actual pixels drawn in a compact session card and the series chosen from a composed panel.
// Uses immutable native card content and the same renderer as the iOS and macOS strip.
import SwiftUI
import XCTest
@testable import HibossKit

@MainActor
final class SessionCardChartTests: XCTestCase {
    func testCompactCardDrawsTheAuthoredChart() throws {
        func pixels(_ fraction: Double) throws -> Data {
            let other = OtherDigest(headline: nil, headlineLabel: nil, caption: "Build",
                                    chart: .progress(fraction, label: "Packages"))
            let content = SessionCardContent(id: "test", title: "Release", digest: .other(other),
                pill: SessionCardPill(text: "Running", tone: .live), state: .running)
            let face = SessionCardFace(content: content, density: .strip,
                                       palette: .standard(for: .light)) { _ in }
            let bitmap = try XCTUnwrap(ImageRenderer(content: face.frame(width: 300)).cgImage)
            return try XCTUnwrap(bitmap.dataProvider?.data) as Data
        }
        XCTAssertNotEqual(try pixels(0.25), try pixels(0.75))
    }

    func testMetricWithNegativeUnitsUsesSignedMeasurement() throws {
        let fixture = try PanelFixture(name: "temperature", data: Data(#"""
        {"spec":{"root":"sensor","elements":{"sensor":{"type":"Metric",
          "props":{"label":"Temperature","unit":"°C","value":{"$state":"/task/reading"}},"children":[]}}},
          "initialState":{"task":{"reading":-3.5}}}
        """#.utf8))
        let glance = PanelGlance(fixture: fixture, state: fixture.initialState)
        XCTAssertEqual(glance.chart, .measurement(-3.5, label: "Temperature", unit: "°C"))
        XCTAssertNil(PanelGlance(fixture: fixture, state: .null).chart)
    }

    func testTableBeforeChartKeepsBothTheTableAndTheSeries() throws {
        let fixture = try PanelFixture(name: "build", data: Data(#"""
        {"spec":{"root":"root","elements":{
          "root":{"type":"Stack","props":{},"children":["rows","trend"]},
          "rows":{"type":"Table","props":{},"children":[]},
          "trend":{"type":"LineChart","props":{"label":"Seconds","values":{"$state":"/task/values"}},"children":[]}
        }},"initialState":{"task":{"values":[1,null,3]}}}
        """#.utf8))
        let content = PanelDashboardContent(fixture: fixture, state: fixture.initialState)
        XCTAssertNotNil(content.table)
        XCTAssertEqual(content.series?.values, [1, nil, 3])
    }
}
