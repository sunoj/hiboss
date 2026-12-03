// Verifies displayed checklist completion across publication, observation and frozen snapshots.
// Exercises both shipped checklist definitions and independent ranged progress.
import XCTest
@testable import HibossKit

final class PanelCompletionTests: XCTestCase {
    @MainActor
    func testChecklistProgressUsesTheCurrentRows() throws {
        let fixture = try SessionCardFixtures.catalog("todo.json")
        let store = PanelStore(fixture: fixture)
        for (statuses, expected) in [(["Done", "Pending"], 0.5), (["Done"], 1), ([], nil)] {
            let rows = statuses.map { SessionCardFixtures.item("Step", $0) }
            store.replaceTask(.object(["items": .array(rows), "fraction": .number(0.25)]))
            let content = PanelDashboardContent(fixture: fixture, state: store.state)
            XCTAssertEqual(content.progress?.fraction, expected)
            XCTAssertEqual(panelValue(at: "/task/fraction", in: store.state), expected.map(PanelValue.number) ?? .null)
        }
    }

    func testRangedProgressNormalizesAndClampsTheObservedValue() {
        func fraction(_ value: PanelValue, _ low: Double, _ high: Double) -> Double? {
            let props: [String: PanelValue] = ["value": value, "min": .number(low), "max": .number(high)]
            let element = PanelElement(type: "Progress", props: props, children: [], on: nil)
            return PanelDashboardProgress(element: element, state: .null)?.fraction
        }
        XCTAssertEqual(fraction(.number(150), 100, 200), 0.5)
        XCTAssertEqual(fraction(.number(-10), 100, 200), 0)
        XCTAssertEqual(fraction(.number(300), 100, 200), 1)
        XCTAssertNil(fraction(.null, 100, 200))
        XCTAssertNil(fraction(.number(1), 1, 1))
        XCTAssertEqual(fraction(.number(0), -.greatestFiniteMagnitude, .greatestFiniteMagnitude), 0.5)
    }

    @MainActor
    func testRetainedFractionChecklistUsesRowsWhileIndependentTransfersKeepTheirValue() throws {
        let exported = try SessionCardFixtures.catalog("todo.json")
        var spec = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(exported.spec))
            as? [String: Any])
        let task: [String: Any] = ["fraction": 0.25, "items": [["title": "Step", "status": "Done"]]]
        func store() throws -> PanelStore {
            let object: [String: Any] = ["spec": spec, "initialState": ["task": task]]
            let data = try JSONSerialization.data(withJSONObject: object)
            return try PanelStore(fixture: PanelFixture(name: "retained", data: data))
        }
        XCTAssertEqual(panelValue(at: "/task/fraction", in: try store().state), .number(1))
        var elements = try XCTUnwrap(spec["elements"] as? [String: [String: Any]])
        var props = try XCTUnwrap(elements["progress"]?["props"] as? [String: Any])
        props["label"] = "Bytes transferred"
        elements["progress"]?["props"] = props
        spec["elements"] = elements
        XCTAssertEqual(panelValue(at: "/task/fraction", in: try store().state), .number(0.25))
    }

    @MainActor
    func testCompletedMetricChecklistIsCountedAsTasks() throws {
        let fixture = try PanelFixture(name: "old-todo", data: Data(#"""
        {"spec":{"root":"root","elements":{
          "root":{"type":"Stack","props":{},"children":["count","tasks"]},
          "count":{"type":"Metric","props":{"label":"Completed","value":{"$state":"/task/progress"}},"children":[]},
          "tasks":{"type":"Table","props":{"columns":[{"id":"title"},{"id":"status"},{"id":"note"}],
            "rowsBinding":{"$state":"/task/items"}},"children":[]}
        }},"initialState":{"task":{"progress":"0/3","items":[{"title":"Finished","status":"Done"}]}}}
        """#.utf8))
        let store = PanelStore(fixture: fixture)
        XCTAssertEqual(fixture.cardShape, .checklist)
        XCTAssertEqual(panelValue(at: "/task/progress", in: store.state), .string("1/1"))
        let digest = ChecklistDigest(fixture: fixture, state: store.state)
        XCTAssertEqual(digest.done, 1)
        XCTAssertEqual(digest.total, 1)
    }
}
