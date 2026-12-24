import Foundation

@MainActor
final class HomeAssistantStore: ObservableObject {
    private enum Keys {
        static let sharedBaseURL = "homeAssistant.music.baseURL"
        static let favoriteEntityIds = "homeAssistant.smartHome.favoriteEntityIds"
        static let showAuxiliaryEntities = "homeAssistant.smartHome.showAuxiliaryEntities"
    }

    @Published var baseURLString: String
    @Published private(set) var hasSavedToken: Bool
    @Published private(set) var connectionStatus: HomeAssistantConnectionStatus = .disconnected
    @Published private(set) var entities: [HomeAssistantEntity] = []
    @Published private(set) var allEntities: [HomeAssistantEntity] = []
    @Published private(set) var areas: [HomeAssistantArea] = []
    @Published private(set) var isBusy = false
    @Published private(set) var statusMessage: String?
    @Published private(set) var lastUpdatedAt: Date?
    @Published private(set) var inFlightEntityIds: Set<String> = []

    @Published var showAuxiliaryEntities: Bool {
        didSet {
            defaults.set(showAuxiliaryEntities, forKey: Keys.showAuxiliaryEntities)
            rebuildSortedSnapshots()
        }
    }

    @Published var favoriteEntityIds: [String] {
        didSet {
            defaults.set(favoriteEntityIds, forKey: Keys.favoriteEntityIds)
            rebuildSortedSnapshots()
        }
    }

    private let client: any HomeAssistantSmartHomeClientProtocol
    private let credentialStore: any HomeAssistantCredentialStoring
    private let defaults: UserDefaults
    private var entitiesById: [String: HomeAssistantEntity] = [:]
    private var areasById: [String: HomeAssistantArea] = [:]
    private var registryMap: [String: HomeAssistantEntityRegistryInfo] = [:]
    private var inFlightCounts: [String: Int] = [:]
    private var streamTask: Task<Void, Never>?
    private var statusClearTask: Task<Void, Never>?
    private var coalesceRebuildTask: Task<Void, Never>?
    private var activeStreamFingerprint: String?
    private var isStarted = false

    init(
        client: any HomeAssistantSmartHomeClientProtocol = HomeAssistantSmartHomeClient(),
        credentialStore: any HomeAssistantCredentialStoring = KeychainHomeAssistantCredentialStore(),
        defaults: UserDefaults = .standard
    ) {
        self.client = client
        self.credentialStore = credentialStore
        self.defaults = defaults
        self.baseURLString = defaults.string(forKey: Keys.sharedBaseURL) ?? ""
        self.favoriteEntityIds = defaults.stringArray(forKey: Keys.favoriteEntityIds) ?? []
        self.showAuxiliaryEntities = defaults.bool(forKey: Keys.showAuxiliaryEntities)
        self.hasSavedToken = (try? credentialStore.loadToken())?.isEmpty == false
    }

    var isConfigured: Bool {
        HomeAssistantClient.normalizedBaseURL(from: baseURLString) != nil && hasSavedToken
    }

    var favoriteEntities: [HomeAssistantEntity] {
        favoriteEntityIds.compactMap { entitiesById[$0] }
    }

    var primaryHomeEntities: [HomeAssistantEntity] {
        entities.filter(\.isPrimaryHomeDevice)
    }

    var activeControllableCount: Int {
        entities.filter { $0.domain.isControllable && $0.isActive }.count
    }

    var activeLightsCount: Int {
        entities.filter { $0.domain == .light && $0.isActive }.count
    }

    var dockSummaryText: String {
        guard isConfigured else { return "Не подключено" }
        let favorites = favoriteEntities
        let source = favorites.isEmpty ? entities : favorites
        var parts: [String] = []
        let activeLights = source.filter { $0.domain == .light && $0.isActive }.count
        if activeLights > 0 { parts.append("Свет: \(activeLights)") }
        let activeSwitches = source.filter {
            ($0.domain == .switch || $0.domain == .inputBoolean || $0.domain == .fan) && $0.isActive
        }.count
        if activeSwitches > 0 { parts.append("Вкл: \(activeSwitches)") }
        if let tempSensor = source.first(where: {
            $0.domain == .sensor && $0.deviceClass == "temperature" && !$0.isUnavailable
        }) {
            parts.append(tempSensor.formattedState)
        }
        if parts.isEmpty {
            return favorites.isEmpty
                ? (entities.isEmpty ? connectionStatus.displayText : "Всё выключено")
                : "Избранных: \(favorites.count)"
        }
        return parts.joined(separator: " · ")
    }

    func areaName(for entity: HomeAssistantEntity) -> String? {
        entity.areaId.flatMap { areasById[$0]?.name }
    }

    func entities(inArea areaId: String) -> [HomeAssistantEntity] {
        entities.filter { $0.areaId == areaId }
    }

    func entities(inGroup group: HomeAssistantDomainGroup) -> [HomeAssistantEntity] {
        entities.filter { $0.domain.filterGroup == group }
    }

    func isFavorite(_ entityId: String) -> Bool {
        favoriteEntityIds.contains(entityId)
    }

    func toggleFavorite(_ entityId: String) {
        if let index = favoriteEntityIds.firstIndex(of: entityId) {
            favoriteEntityIds.remove(at: index)
        } else {
            favoriteEntityIds.append(entityId)
        }
    }

    func moveFavorite(_ entityId: String, by offset: Int) {
        guard let index = favoriteEntityIds.firstIndex(of: entityId) else { return }
        let destination = max(0, min(favoriteEntityIds.count - 1, index + offset))
        guard destination != index else { return }
        let item = favoriteEntityIds.remove(at: index)
        favoriteEntityIds.insert(item, at: destination)
    }

    func start() {
        isStarted = true
        reloadSharedCredentials()
    }

    func stop() {
        isStarted = false
        streamTask?.cancel()
        streamTask = nil
        activeStreamFingerprint = nil
        statusClearTask?.cancel()
        statusClearTask = nil
        coalesceRebuildTask?.cancel()
        coalesceRebuildTask = nil
        if case .connecting = connectionStatus {
            connectionStatus = .disconnected
        }
    }

    func reloadSharedCredentials() {
        let savedURL = defaults.string(forKey: Keys.sharedBaseURL) ?? ""
        if savedURL != baseURLString {
            baseURLString = savedURL
        }
        let savedToken = try? credentialStore.loadToken()
        let tokenPresent = savedToken?.isEmpty == false
        if tokenPresent != hasSavedToken {
            hasSavedToken = tokenPresent
        }

        guard isStarted else { return }
        guard let credentials = resolveCredentials() else {
            streamTask?.cancel()
            streamTask = nil
            activeStreamFingerprint = nil
            connectionStatus = .disconnected
            return
        }
        let fingerprint = "\(credentials.url.absoluteString)|\(credentials.token.count)"
        if streamTask == nil || activeStreamFingerprint != fingerprint {
            startEventStream(credentials: credentials, fingerprint: fingerprint)
        }
    }

    @discardableResult
    func connect(rawURL: String, token: String?) async -> Result<Int, Error> {
        guard let normalizedURL = HomeAssistantClient.normalizedBaseURL(from: rawURL) else {
            connectionStatus = .failed(HomeAssistantClientError.invalidURL.localizedDescription)
            return .failure(HomeAssistantClientError.invalidURL)
        }

        let trimmedToken = token?.trimmingCharacters(in: .whitespacesAndNewlines)
        let resolvedToken: String
        if let trimmedToken, !trimmedToken.isEmpty {
            resolvedToken = trimmedToken
        } else if let existing = try? credentialStore.loadToken(), !existing.isEmpty {
            resolvedToken = existing
        } else {
            connectionStatus = .failed(HomeAssistantClientError.missingToken.localizedDescription)
            return .failure(HomeAssistantClientError.missingToken)
        }

        isBusy = true
        connectionStatus = .connecting
        defer { isBusy = false }

        do {
            let fetched = try await client.fetchStates(baseURL: normalizedURL, token: resolvedToken)
            try credentialStore.saveToken(resolvedToken)
            baseURLString = normalizedURL.absoluteString
            defaults.set(baseURLString, forKey: Keys.sharedBaseURL)
            hasSavedToken = true
            replaceAllEntities(fetched, preserveAreaMap: true)
            connectionStatus = .connected
            lastUpdatedAt = .now
            if isStarted {
                let fingerprint = "\(normalizedURL.absoluteString)|\(resolvedToken.count)"
                startEventStream(credentials: (normalizedURL, resolvedToken), fingerprint: fingerprint)
            }
            return .success(fetched.count)
        } catch {
            connectionStatus = .failed(error.localizedDescription)
            return .failure(error)
        }
    }

    func disconnect() {
        streamTask?.cancel()
        streamTask = nil
        activeStreamFingerprint = nil
        coalesceRebuildTask?.cancel()
        coalesceRebuildTask = nil
        try? credentialStore.deleteToken()
        baseURLString = ""
        defaults.removeObject(forKey: Keys.sharedBaseURL)
        hasSavedToken = false
        entitiesById = [:]
        areasById = [:]
        registryMap = [:]
        entities = []
        allEntities = []
        areas = []
        connectionStatus = .disconnected
    }

    func refresh() async {
        reloadSharedCredentials()
        guard let credentials = resolveCredentials() else { return }
        isBusy = true
        defer { isBusy = false }
        do {
            let fetched = try await client.fetchStates(baseURL: credentials.url, token: credentials.token)
            replaceAllEntities(fetched, preserveAreaMap: true)
            connectionStatus = .connected
            lastUpdatedAt = .now
        } catch {
            connectionStatus = .failed(error.localizedDescription)
            showTemporaryStatus(error.localizedDescription)
        }
    }

    func performService(
        entityId: String,
        domain: String,
        service: String,
        payload: [String: Any]
    ) {
        guard let credentials = resolveCredentials(),
              let body = try? JSONSerialization.data(withJSONObject: payload) else {
            return
        }
        inFlightCounts[entityId, default: 0] += 1
        inFlightEntityIds.insert(entityId)
        Task { [weak self] in
            guard let self else { return }
            defer {
                let next = max(0, (self.inFlightCounts[entityId] ?? 1) - 1)
                if next == 0 {
                    self.inFlightCounts.removeValue(forKey: entityId)
                    self.inFlightEntityIds.remove(entityId)
                } else {
                    self.inFlightCounts[entityId] = next
                }
            }
            do {
                try await self.client.callService(
                    baseURL: credentials.url,
                    token: credentials.token,
                    domain: domain,
                    service: service,
                    body: body
                )
            } catch {
                self.showTemporaryStatus(error.localizedDescription)
            }
        }
    }

    private func startEventStream(credentials: (url: URL, token: String), fingerprint: String) {
        streamTask?.cancel()
        activeStreamFingerprint = fingerprint

        streamTask = Task { [weak self] in
            var backoffSeconds: Double = 2
            while !Task.isCancelled {
                guard let self else { return }
                self.connectionStatus = .connecting
                do {
                    let stream = self.client.openEventStream(
                        baseURL: credentials.url,
                        token: credentials.token
                    )
                    for try await event in stream {
                        guard !Task.isCancelled else { return }
                        backoffSeconds = 2
                        self.handleStreamEvent(event)
                    }
                    guard !Task.isCancelled else { return }
                    self.connectionStatus = .failed("Соединение закрыто, переподключение…")
                } catch is CancellationError {
                    return
                } catch {
                    if case HomeAssistantClientError.unauthorized = error {
                        self.connectionStatus = .failed(error.localizedDescription)
                        return
                    }
                    self.connectionStatus = .failed(error.localizedDescription)
                }

                try? await Task.sleep(for: .seconds(backoffSeconds))
                backoffSeconds = min(backoffSeconds * 2, 30)
            }
        }
    }

    private func handleStreamEvent(_ event: HomeAssistantSmartHomeStreamEvent) {
        switch event {
        case .connected(let initialEntities, let loadedAreas, let loadedRegistryMap):
            coalesceRebuildTask?.cancel()
            registryMap = loadedRegistryMap
            areasById = Dictionary(uniqueKeysWithValues: loadedAreas.map { ($0.areaId, $0) })
            replaceAllEntities(initialEntities, preserveAreaMap: false)
            connectionStatus = .connected
            lastUpdatedAt = .now

        case .entityUpdated(var updated):
            if let info = registryMap[updated.entityId] {
                if updated.areaId == nil { updated.areaId = info.areaId }
                if updated.deviceId == nil { updated.deviceId = info.deviceId }
                updated.isAuxiliary = updated.isAuxiliary || info.isAuxiliary
            }
            let previous = entitiesById[updated.entityId]
            entitiesById[updated.entityId] = updated
            lastUpdatedAt = .now
            let structuralChange = previous == nil
                || previous?.isActive != updated.isActive
                || previous?.isUnavailable != updated.isUnavailable
            if structuralChange {
                coalesceRebuildTask?.cancel()
                rebuildSortedSnapshots()
            } else {
                scheduleCoalescedRebuild()
            }

        case .entityRemoved(let entityId):
            entitiesById.removeValue(forKey: entityId)
            rebuildSortedSnapshots()
            lastUpdatedAt = .now
        }
    }

    private func scheduleCoalescedRebuild() {
        guard coalesceRebuildTask == nil else { return }
        coalesceRebuildTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(250))
            guard !Task.isCancelled, let self else { return }
            self.coalesceRebuildTask = nil
            self.rebuildSortedSnapshots()
        }
    }

    private func replaceAllEntities(_ incoming: [HomeAssistantEntity], preserveAreaMap: Bool) {
        var next: [String: HomeAssistantEntity] = [:]
        for var entity in incoming {
            if preserveAreaMap, let info = registryMap[entity.entityId] {
                if entity.areaId == nil { entity.areaId = info.areaId }
                if entity.deviceId == nil { entity.deviceId = info.deviceId }
                entity.isAuxiliary = entity.isAuxiliary || info.isAuxiliary
            }
            next[entity.entityId] = entity
        }
        entitiesById = next
        rebuildSortedSnapshots()
    }

    private func rebuildSortedSnapshots() {
        let favSet = Set(favoriteEntityIds)

        // Deduplicate switch entities that mirror a light on the same physical device or name+area.
        let lightKeys: Set<String> = Set(
            entitiesById.values
                .filter { $0.domain == .light && !$0.isUnavailable }
                .map { Self.dedupKey(for: $0) }
        )

        let allSorted = entitiesById.values.sorted { lhs, rhs in
            Self.entitySortOrder(lhs, rhs, favorites: favSet)
        }
        allEntities = allSorted

        let visible: [HomeAssistantEntity]
        if showAuxiliaryEntities {
            visible = allSorted
        } else {
            visible = allSorted.filter { entity in
                if favSet.contains(entity.entityId) { return true }
                if entity.isAuxiliary || entity.isUnavailable { return false }
                if entity.domain == .switch && lightKeys.contains(Self.dedupKey(for: entity)) {
                    return false
                }
                return true
            }
        }
        entities = visible
        let usedAreaIds = Set(visible.compactMap(\.areaId))
        areas = areasById.values
            .filter { usedAreaIds.contains($0.areaId) }
            .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    private static func dedupKey(for entity: HomeAssistantEntity) -> String {
        let nameKey = entity.friendlyName.lowercased()
        let areaKey = entity.areaId ?? ""
        return "\(areaKey)|\(nameKey)"
    }

    private static func entitySortOrder(
        _ lhs: HomeAssistantEntity,
        _ rhs: HomeAssistantEntity,
        favorites: Set<String>
    ) -> Bool {
        if lhs.isUnavailable != rhs.isUnavailable { return !lhs.isUnavailable }
        let lhsFav = favorites.contains(lhs.entityId)
        let rhsFav = favorites.contains(rhs.entityId)
        if lhsFav != rhsFav { return lhsFav }
        if lhs.isPrimaryHomeDevice != rhs.isPrimaryHomeDevice { return lhs.isPrimaryHomeDevice }
        if lhs.isServiceEntity != rhs.isServiceEntity { return !lhs.isServiceEntity }
        if lhs.domain.sortRank != rhs.domain.sortRank { return lhs.domain.sortRank < rhs.domain.sortRank }
        return lhs.friendlyName.localizedCaseInsensitiveCompare(rhs.friendlyName) == .orderedAscending
    }

    private func resolveCredentials() -> (url: URL, token: String)? {
        guard let url = HomeAssistantClient.normalizedBaseURL(from: baseURLString),
              let token = try? credentialStore.loadToken(),
              !token.isEmpty else {
            return nil
        }
        return (url, token)
    }

    private func showTemporaryStatus(_ message: String) {
        statusMessage = message
        statusClearTask?.cancel()
        statusClearTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(4))
            guard !Task.isCancelled else { return }
            self?.statusMessage = nil
        }
    }
}
