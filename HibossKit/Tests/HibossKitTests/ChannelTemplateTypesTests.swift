// Tracked-event wire types: a spec and a template decode from the server's JSON and encode back to
// the same JSON object; `updated_at` stays the server's string; optional parts stay absent; shapes
// decode; list order is active, suggested, off. Dependencies: XCTest, HibossKit fixtures.

import XCTest
@testable import HibossKit

final class ChannelTemplateTypesTests: XCTestCase {
    private func object(_ data: Data) throws -> NSDictionary {
        try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? NSDictionary)
    }

    func testSpecRoundTripsTheServerJSONExactly() throws {
        let source = Data(ChannelTemplateFixtures.deploysSpecJSON.utf8)
        let spec = try JSONDecoder().decode(TemplateSpec.self, from: source)
        XCTAssertEqual(spec.match.titlePrefix, "Deploy finished")
        XCTAssertEqual(spec.title?.names, ["_", "service", "duration"])
        XCTAssertEqual(spec.value, .init(field: "duration", unit: "s", decimals: 0))
        XCTAssertEqual(try object(JSONEncoder().encode(spec)), try object(source))
    }

    func testCountOnlySpecKeepsOptionalPartsAbsent() throws {
        let text = #"{"version":1,"name":"Failed deploys","match":{"titlePrefix":"Deploy failed","fields":["service","build"]},"identity":[],"columns":["service"]}"#
        let spec = try JSONDecoder().decode(TemplateSpec.self, from: Data(text.utf8))
        XCTAssertNil(spec.value)
        XCTAssertNil(spec.series)
        XCTAssertNil(spec.title)
        XCTAssertEqual(try object(JSONEncoder().encode(spec)), try object(Data(text.utf8)))
    }

    func testTemplateKeepsUpdatedAtVerbatimAndRoundTrips() throws {
        let source = Data(ChannelTemplateFixtures.deploysTemplateJSON.utf8)
        let template = try JSONDecoder().decode(ChannelTemplate.self, from: source)
        XCTAssertEqual(template.updatedAt, "2026-12-01 10:02:07")
        XCTAssertEqual(template.status, .proposed)
        XCTAssertEqual(template.source, .ai)
        XCTAssertEqual(template.seen, 14)
        XCTAssertNotNil(template.updated)
        XCTAssertEqual(template.versionKey, "tpl-deploys@2026-12-01 10:02:07")
        XCTAssertEqual(try object(JSONEncoder().encode(template)), try object(source))
    }

    func testShapesDecode() throws {
        let text = ##"{"titlePrefix":"Deploy rolled back","labels":["from","service","to"],"count":2,"example":{"title":"Deploy rolled back | api","fields":[{"name":"service","value":"api"},{"name":"from","value":"#1287"},{"name":"to","value":"#1286"}]}}"##
        let shape = try JSONDecoder().decode(TemplateShape.self, from: Data(text.utf8))
        XCTAssertEqual(shape.count, 2)
        XCTAssertEqual(shape.example.field("SERVICE "), "api")
        XCTAssertEqual(shape.example.labels, ["service", "from", "to"])
    }

    func testListOrderIsActiveSuggestedOff() throws {
        let list = try [ChannelTemplateFixtures.template("a", "Health checks", status: .disabled),
                        ChannelTemplateFixtures.template("b", "Rollbacks", status: .proposed),
                        ChannelTemplateFixtures.template("c", "Deploys", status: .active),
                        ChannelTemplateFixtures.template("d", "Failed deploys", status: .active)]
        XCTAssertEqual(ChannelTemplate.listOrder(list).map(\.name),
                       ["Deploys", "Failed deploys", "Rollbacks", "Health checks"])
    }

    func testSummaryLines() throws {
        let deploys = try ChannelTemplateFixtures.template("c", "Deploys", status: .active)
        XCTAssertEqual(deploys.shapeLine, "Deploy finished · service, build, duration, region")
        XCTAssertEqual(deploys.summary(events: 73), "Totals duration (s) by service · 73 in 24 h")
        var spec = try ChannelTemplateFixtures.deploysSpec
        spec.value = nil
        let counts = ChannelTemplate(id: "f", name: "Failed deploys", status: .active, source: .boss, spec: spec,
                                     createdAt: "", updatedAt: "2026-11-27T10:00:00Z")
        XCTAssertEqual(counts.summary(events: 3), "Counts only, by service · 3 in 24 h")
        let off = ChannelTemplate(id: "h", name: "Health checks", status: .disabled, source: .boss, spec: spec,
                                  createdAt: "", updatedAt: "2026-11-27T10:00:00Z")
        let now = try XCTUnwrap(ISODate.parse("2026-12-01T12:00:00Z"))
        XCTAssertTrue(off.summary(events: nil, now: now).hasPrefix("Off since "))
        let suggested = try ChannelTemplateFixtures.template("b", "Rollbacks", status: .proposed)
        XCTAssertTrue(suggested.summary(events: nil).hasSuffix("· not yet confirmed"))
    }
}
