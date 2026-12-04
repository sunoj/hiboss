// Loads server-backed panels and preserves the fixture wall for explicit demo mode.
// Exports: PanelsModel, PanelTile, and PanelFreshnessPhrase.
// Dependencies: PanelsServing, injected ConnectionConfig, and panel renderer models.

import Combine
import SwiftUI

public enum PanelsLoadState: Equatable {
    case idle, loading, loaded, failed(String)
}

public enum PanelClientError: LocalizedError {
    case notConfigured

    public var errorDescription: String? {
        switch self { case .notConfigured: kitL("Connect HiBoss to load panels.") }
    }
}

@MainActor
public final class PanelsModel: ObservableObject {
    public let fixtures: PanelFixtureSet?
    public let isDemoMode: Bool
    public let webModel = PanelWebModel()
    /// Every assignment links retried attempts (PanelAttempts), so each tile knows if it was superseded.
    public internal(set) var tiles: [PanelTile] {
        get { attemptTiles }
        set { attemptTiles = PanelAttempts.stamp(newValue) }
    }
    @Published private var attemptTiles: [PanelTile] = []
    @Published public internal(set) var selectedTileID: String?
    public internal(set) var now = Date()
    @Published public internal(set) var loadState: PanelsLoadState = .idle
    @Published public internal(set) var didLoadPanels = false
    @Published public internal(set) var identityGeneration: UInt64 = 0
    private var authorizationObservation: AnyCancellable?
    var authorizationRejected = false
    let api: (any PanelsServing)?
    let configurationProvider: (@MainActor () async throws -> ConnectionConfig)?
    let messageSigner: @MainActor () -> (any BossMessageSignatureProvider)?
    var lastUpdated: [String: Date] = [:]
    @Published var isFetching = false
    var needsReconcile = false
    var reconciliationTask: Task<Void, Never>?
    var wallConnection: PanelRelayConnection?
    var wallConfig: ConnectionConfig?
    var wallHasConnected = false
    @Published var isWallConnected = false
    var lastReconciled = Date.distantPast
    var reportedPanelCoverage = false
    @Published public var section: PanelWallSection = .now
    @Published public internal(set) var preferenceError: String?
    @Published public internal(set) var pendingPreferenceIDs: Set<String> = []
    @Published public internal(set) var pendingQuestionnaires: [PendingQuestionnaire] = []
    /// A failed check is never re-shown as current: it also ends any retained refresh coverage.
    @Published public internal(set) var questionnaireError: String? {
        didSet { if questionnaireError != nil { retainedQuestionnaireCoverage = false } }
    }
    @Published public internal(set) var isLoadingQuestions = false
    @Published public internal(set) var hasCompleteQuestionnaires = false
    @Published public internal(set) var didLoadQuestionnaires = false
    @Published var retainedRefreshCoverage = false
    /// A refresh's own invalidation keeps the last complete questionnaire check on display until it
    /// lands; a wall change (a real signal that questions changed) clears it.
    @Published var retainedQuestionnaireCoverage = false
    var loadOperation = 0
    var questionnaireOperation = 0
    var questionnaireGeneration: UInt64 = 0
    var activeQuestionnaireGeneration: UInt64?
    var producerTasks: [Task<Void, Never>] = []
    var clockTask: Task<Void, Never>?
    var serverClocks: [String: (server: Date, uptime: TimeInterval, wall: Date)] = [:]
    @Published var relayStates: [String: PanelRelayState] = [:]
    var relayConnections: [String: PanelRelayConnection] = [:]
    @Published var liveSubscriptions: Set<String> = []
    var relayConfig: ConnectionConfig?

    public init(
        api: (any PanelsServing)? = nil,
        configurationProvider: (@MainActor () async throws -> ConnectionConfig)? = nil,
        messageSigner: @escaping @MainActor () -> (any BossMessageSignatureProvider)? = { nil },
        demoMode: Bool? = nil,
        autoload: Bool = true
    ) {
        self.api = api
        self.configurationProvider = configurationProvider
        self.messageSigner = messageSigner
        isDemoMode = demoMode ?? (ProcessInfo.processInfo.environment["HIBOSS_PANELS_DEMO"] == "1")
        if isDemoMode, let fixtures = try? PanelFixtures.load() {
            self.fixtures = fixtures
            tiles = fixtures.all.enumerated().map { index, fixture in
                let producer = PanelDemoProducer.catalog[index]
                return PanelTile(
                    id: fixture.name, fixture: fixture, store: PanelStore(fixture: fixture),
                    producer: producer, agentID: nil, agentName: nil, sessionLabel: nil,
                    definitionRevision: nil, order: index)
            }
            lastUpdated = Dictionary(uniqueKeysWithValues: tiles.map { ($0.id, Date()) })
            loadState = .loaded
            didLoadPanels = true
            startSimulation()
        } else {
            fixtures = nil
            startClock()
            if autoload { Task { await load() } }
        }
        authorizationObservation = AccountAuthorization.shared.observe { [weak self] error in
            self?.authorizationRejected = true
            self?.connectionDidChange()
            self?.loadState = .failed(error.localizedDescription)
        }
    }

    public var isRefreshing: Bool { isFetching && didLoadPanels }

    public var selectedTile: PanelTile? { tiles.first { $0.id == selectedTileID } }
    public var isLoading: Bool { if case .loading = loadState { true } else { false } }
    public var failureMessage: String? {
        if case let .failed(message) = loadState { message } else { questionnaireError }
    }

    public func loadIfNeeded() async {
        guard !isDemoMode, loadState == .idle else { return }
        await load()
    }

    public func positions(for width: CGFloat) -> [PanelTilePosition] {
        PanelWallLayout.arrange(
            visibleTiles.enumerated().map { index, tile in
                PanelLayoutPanel(
                    id: tile.id, size: tile.fixture.spec.tileSize, order: index, isPinned: false)
            }, width: width)
    }

    public nonisolated func wallHeight(of positions: [PanelTilePosition]) -> CGFloat {
        (positions.map { $0.frame.maxY }.max() ?? 0) + 8
    }

    public func open(_ tileID: String) {
        selectedTileID = tileID
        guard let tile = selectedTile else { return }
        Task { await markSeen(tile) }
    }
    public func closeDetail() { selectedTileID = nil }

    public func animationDelay(for tile: PanelTile) -> Double { Double(tile.order) * 0.045 }

    func panelService() async throws -> any PanelsServing {
        guard !authorizationRejected else { throw CancellationError() }
        if let api { return api }
        guard let configurationProvider else { throw PanelClientError.notConfigured }
        let identity = identityGeneration
        let config = try await configurationProvider()
        guard identity == identityGeneration else { throw CancellationError() }
        relayConfig = config
        return HibossAPI(config: config)
    }

    func questionnaireService() async throws -> any QuestionnaireServing {
        guard !authorizationRejected else { throw CancellationError() }
        if let service = api as? any QuestionnaireServing { return service }
        guard let configurationProvider else { throw PanelClientError.notConfigured }
        let config = try await configurationProvider()
        return HibossAPI(config: config, messageSigner: messageSigner())
    }

    func startSimulation() {
        startClock()
        producerTasks = tiles.indices.map { index in
            Task { [weak self] in await self?.runProducer(at: index) }
        }
    }

    private struct WallSignature: Equatable {
        let visibleIDs: [String]
        let otherWatchingIDs: [String]
        let pendingCounts: [String: Int]
    }

    private var wallSignature: WallSignature {
        WallSignature(visibleIDs: visibleTiles.map(\.id),
            otherWatchingIDs: section == .now ? [] : nowTiles.map(\.id),
            pendingCounts: Dictionary(uniqueKeysWithValues: tiles.map { ($0.id, pendingCount(for: $0)) }))
    }

    func startClock() {
        clockTask = Task { [weak self] in
            var signature = self?.wallSignature
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: PanelDemoProducer.clockIntervalNanoseconds)
                guard !Task.isCancelled else { return }
                self?.now = Date()
                let current = self?.wallSignature
                if current != signature {
                    self?.objectWillChange.send()
                    signature = current
                }
                guard let self, self.needsFallbackReconcile(at: Date()) else { continue }
                await self.load()
            }
        }
    }

    /// Reconciliation that recovers a lost wall signal. A connected wall signals every change,
    /// so its fallback runs rarely; a disconnected wall polls at the discovery rate.
    static let disconnectedReconcileInterval: TimeInterval = 10
    static let connectedReconcileInterval: TimeInterval = 60

    func needsFallbackReconcile(at now: Date) -> Bool {
        guard !isDemoMode, !isFetching else { return false }
        let interval = isWallConnected ? Self.connectedReconcileInterval : Self.disconnectedReconcileInterval
        return now.timeIntervalSince(lastReconciled) > interval
    }

    func runProducer(at index: Int) async {
        guard let producer = tiles[index].producer else { return }
        if producer.startDelayNanoseconds > 0 {
            try? await Task.sleep(nanoseconds: producer.startDelayNanoseconds)
        }
        var pushes = 0
        while !Task.isCancelled, producer.pushLimit.map({ pushes < $0 }) ?? true {
            try? await Task.sleep(nanoseconds: producer.intervalNanoseconds)
            guard !Task.isCancelled else { return }
            tiles[index].store.advanceDemoData(seed: pushes)
            lastUpdated[tiles[index].id] = Date()
            pushes += 1
        }
    }

    deinit {
        clockTask?.cancel()
        producerTasks.forEach { $0.cancel() }
        reconciliationTask?.cancel()
        let connections = Array(relayConnections.values) + [wallConnection].compactMap { $0 }
        Task { @MainActor in connections.forEach { $0.stop() } }
    }
}
