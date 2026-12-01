// The shared tracked-events store against a stub service: list order and role, confirming with
// `if_updated_at`, a 409 that reloads and returns the newer version, the Suggest row's greyed
// states, nothing repeats, "Not now" hiding only the hint (until a new version), viewers seeing
// no hint, writing by hand (create then activate), turning off and deleting.
// Dependencies: XCTest, HibossKit fixtures.

import XCTest
@testable import HibossKit

@MainActor
final class ChannelTemplatesStoreTests: XCTestCase {
    private var defaults: UserDefaults!

    override func setUp() {
        super.setUp()
        defaults = UserDefaults(suiteName: "ChannelTemplatesStoreTests")
        defaults.removePersistentDomain(forName: "ChannelTemplatesStoreTests")
    }

    private func store(_ stub: StubTemplates) -> ChannelTemplatesStore {
        ChannelTemplatesStore(sessionID: "sess-bot", api: stub, defaults: defaults)
    }

    func testLoadOrdersTheListAndReadsTheRole() async throws {
        let stub = try StubTemplates()
        let store = store(stub)
        XCTAssertFalse(store.isSettled)
        await store.load()
        XCTAssertTrue(store.isSettled)
        XCTAssertTrue(store.canConfirm)
        XCTAssertEqual(store.templates.map(\.status), [.active, .proposed, .disabled])
        XCTAssertEqual(store.waiting.map(\.name), ["Rollbacks"])
    }

    func testViewersSeeNoHint() async throws {
        let stub = try StubTemplates(role: false)
        let store = store(stub)
        await store.load()
        XCTAssertFalse(store.canConfirm)
        XCTAssertEqual(store.templates.count, 3)
        XCTAssertTrue(store.waiting.isEmpty)
    }

    func testConfirmEchoesUpdatedAtAndBumpsTheRevision() async throws {
        let stub = try StubTemplates()
        let store = store(stub)
        await store.load()
        let suggestion = try XCTUnwrap(store.waiting.first)
        let outcome = await store.activate(suggestion)
        guard case let .saved(saved) = outcome else { return XCTFail("\(outcome)") }
        XCTAssertEqual(saved.status, .active)
        XCTAssertEqual(stub.changes.last?.ifUpdatedAt, suggestion.updatedAt)
        XCTAssertEqual(store.revision, 1)
        XCTAssertTrue(store.waiting.isEmpty)
    }

    func testAStaleConfirmReloadsAndReturnsTheNewerVersion() async throws {
        let stub = try StubTemplates()
        let store = store(stub)
        await store.load()
        let stale = try XCTUnwrap(store.waiting.first)
        stub.bump(stale.id, name: "Rollbacks v2")
        let outcome = await store.activate(stale)
        guard case let .changed(newer) = outcome else { return XCTFail("\(outcome)") }
        XCTAssertEqual(newer?.name, "Rollbacks v2")
        XCTAssertEqual(store.template(id: stale.id)?.name, "Rollbacks v2")
        XCTAssertEqual(store.revision, 0)
    }

    func testSuggestStates() async throws {
        let stub = try StubTemplates()
        let store = store(stub)
        await store.load()
        stub.proposeError = .nothingRepeats
        let nothing = await store.propose()
        XCTAssertEqual(nothing, .nothingRepeats)
        XCTAssertEqual(store.suggest, .ready)
        stub.proposeError = .dailyLimit
        _ = await store.propose()
        XCTAssertEqual(store.suggest, .dailyLimit)
        let again = await store.propose()
        guard case .failed = again else { return XCTFail("a greyed row does not ask again") }
        let fresh = self.store(stub)
        stub.proposeError = .unavailable
        _ = await fresh.propose()
        XCTAssertEqual(fresh.suggest, .unavailable)
        stub.proposeError = nil
        let other = self.store(stub)
        let proposed = await other.propose()
        guard case let .proposed(template) = proposed else { return XCTFail("\(proposed)") }
        XCTAssertEqual(other.template(id: template.id)?.status, .proposed)
    }

    func testNotNowHidesTheHintUntilANewVersion() async throws {
        let stub = try StubTemplates()
        let store = store(stub)
        await store.load()
        let suggestion = try XCTUnwrap(store.waiting.first)
        store.dismissHint(suggestion)
        XCTAssertTrue(store.waiting.isEmpty)
        XCTAssertEqual(store.template(id: suggestion.id)?.status, .proposed, "the suggestion stays listed")
        let relaunched = self.store(stub)
        await relaunched.load()
        XCTAssertTrue(relaunched.waiting.isEmpty, "kept across launches")
        stub.bump(suggestion.id, name: "Rollbacks")
        await relaunched.load()
        XCTAssertEqual(relaunched.waiting.count, 1, "an agent's new version shows again")
    }

    func testWriteByHandCreatesThenActivates() async throws {
        let stub = try StubTemplates()
        let store = store(stub)
        await store.load()
        var draft = TemplateDraft(shape: ChannelTemplateFixtures.invoiceShape)
        draft.name = "Invoices"
        let outcome = await store.create(draft.spec)
        guard case let .saved(saved) = outcome else { return XCTFail("\(outcome)") }
        XCTAssertEqual(saved.status, .active)
        XCTAssertEqual(stub.created.map(\.name), ["Invoices"])
        XCTAssertEqual(stub.changes.last?.status, .active)
    }

    func testTurnOffThenDelete() async throws {
        let stub = try StubTemplates()
        let store = store(stub)
        await store.load()
        let active = try XCTUnwrap(store.templates.first)
        let off = await store.turnOff(active)
        guard case let .saved(saved) = off else { return XCTFail("\(off)") }
        XCTAssertEqual(saved.status, .disabled)
        XCTAssertNil(stub.changes.last?.ifUpdatedAt)
        let failure = await store.delete(saved)
        XCTAssertNil(failure)
        XCTAssertNil(store.template(id: saved.id))
        XCTAssertEqual(store.revision, 2)
    }
}

private final class StubTemplates: ChannelTemplateServing, @unchecked Sendable {
    var templates: [ChannelTemplate]
    var proposeError: ChannelTemplateError?
    var changes: [ChannelTemplateChange] = []
    var created: [TemplateSpec] = []
    let role: Bool
    private var stamp = 0

    init(role: Bool = true) throws {
        self.role = role
        templates = try [ChannelTemplateFixtures.template("off", "Health checks", status: .disabled),
                         ChannelTemplateFixtures.template("sug", "Rollbacks", status: .proposed),
                         ChannelTemplateFixtures.template("on", "Deploys", status: .active)]
    }

    func bump(_ id: String, name: String) {
        guard let index = templates.firstIndex(where: { $0.id == id }) else { return }
        templates[index] = with(templates[index], name: name, status: templates[index].status)
    }

    private func with(_ template: ChannelTemplate, name: String? = nil, status: ChannelTemplate.Status,
                      spec: TemplateSpec? = nil) -> ChannelTemplate {
        stamp += 1
        return ChannelTemplate(id: template.id, name: name ?? spec?.name ?? template.name, status: status,
                               source: template.source, spec: spec ?? template.spec, createdAt: template.createdAt,
                               updatedAt: "2026-12-01T10:00:0\(stamp)Z", seen: template.seen)
    }

    func channelTemplates(sessionID: String) async throws -> [ChannelTemplate] { templates }

    func createChannelTemplate(_ spec: TemplateSpec, sessionID: String) async throws -> ChannelTemplate {
        created.append(spec)
        let template = ChannelTemplate(id: "new-\(created.count)", name: spec.name, status: .proposed, source: .boss,
                                       spec: spec, createdAt: "2026-12-01T10:00:00Z", updatedAt: "2026-12-01T10:00:00Z")
        templates.append(template)
        return template
    }

    func updateChannelTemplate(_ templateID: String, change: ChannelTemplateChange,
                               sessionID: String) async throws -> ChannelTemplate {
        changes.append(change)
        guard let index = templates.firstIndex(where: { $0.id == templateID }) else { throw ChannelTemplateError.notFound }
        if change.status == .active, change.ifUpdatedAt != templates[index].updatedAt { throw ChannelTemplateError.changed }
        templates[index] = with(templates[index], status: change.status ?? templates[index].status, spec: change.spec)
        return templates[index]
    }

    func deleteChannelTemplate(_ templateID: String, sessionID: String) async throws {
        templates.removeAll { $0.id == templateID }
    }

    func proposeChannelTemplate(sessionID: String) async throws -> ChannelTemplate {
        if let proposeError { throw proposeError }
        return try await createChannelTemplate(TemplateSpec(name: "Deploy starts", match: .init(
            titlePrefix: "Deploy started", fields: ["service"]), columns: ["service"]), sessionID: sessionID)
    }

    func channelTemplateShapes(sessionID: String) async throws -> [TemplateShape] { [ChannelTemplateFixtures.invoiceShape] }

    func canConfirmChannelTemplates() async throws -> Bool { role }
}
