import AppKit
import Foundation

@MainActor
final class HomeAssistantMediaStore: ObservableObject {
    private enum Keys {
        static let baseURL = "homeAssistant.music.baseURL"
        static let enabledEntities = "homeAssistant.music.enabledEntityIds"
        static let selectedTarget = "homeAssistant.music.selectedTarget"
        static let pauseMacOnHandoff = "homeAssistant.music.pauseMacOnHandoff"
        static let radioModeOnHandoff = "homeAssistant.music.radioModeOnHandoff"
        static let recentSearches = "homeAssistant.music.recentSearches"
        static let commandMediaKeysEnabled = "homeAssistant.music.commandMediaKeysEnabled"
    }

    @Published var baseURLString: String
    @Published private(set) var hasSavedToken: Bool
    @Published private(set) var connectionStatus: HomeAssistantConnectionStatus = .disconnected
    @Published private(set) var availablePlayers: [HomeAssistantPlayerState] = []
    @Published var enabledEntityIds: [String] {
        didSet {
            defaults.set(enabledEntityIds, forKey: Keys.enabledEntities)
            if case .homeAssistant(let entityId) = selectedTarget,
               !enabledEntityIds.isEmpty,
               !enabledEntityIds.contains(entityId) {
                selectedTarget = .localMac
            }
            recomputeActivePlayer()
            updateMediaKeyInterceptor()
        }
    }
    @Published var selectedTarget: MusicPlaybackTarget {
        didSet {
            defaults.set(selectedTarget.storageValue, forKey: Keys.selectedTarget)
            recomputeActivePlayer()
            updateMediaKeyInterceptor()
            onSelectedTargetChange?(selectedTarget)
        }
    }
    @Published var pauseMacOnHandoff: Bool {
        didSet { defaults.set(pauseMacOnHandoff, forKey: Keys.pauseMacOnHandoff) }
    }
    @Published var radioModeOnHandoff: Bool {
        didSet { defaults.set(radioModeOnHandoff, forKey: Keys.radioModeOnHandoff) }
    }
    @Published var commandMediaKeysEnabled: Bool {
        didSet {
            defaults.set(commandMediaKeysEnabled, forKey: Keys.commandMediaKeysEnabled)
            updateMediaKeyInterceptor()
        }
    }
    @Published private(set) var isMediaKeyInterceptorActive = false

    @Published private(set) var activePlayer: HomeAssistantPlayerState?
    @Published private(set) var activeSnapshot: NowPlayingSnapshot?
    @Published private(set) var queueItems: [MusicAssistantQueueItem] = []
    @Published private(set) var isLoadingQueue = false
    @Published private(set) var searchResults: [MusicAssistantSearchResult] = []
    @Published private(set) var recentSearchQueries: [String] = []
    @Published private(set) var isSearching = false
    @Published private(set) var isBusy = false
    @Published private(set) var statusMessage: String?

    var onActiveSnapshotChange: ((NowPlayingSnapshot?) -> Void)?
    var onSelectedTargetChange: ((MusicPlaybackTarget) -> Void)?

    private let client: any HomeAssistantClientProtocol
    private let credentialStore: any HomeAssistantCredentialStoring
    private let defaults: UserDefaults
    private var playersById: [String: HomeAssistantPlayerState] = [:]
    private var artworkCache: [String: Data] = [:]
    private var artworkOrder: [String] = []
    private var inFlightArtworkKeys = Set<String>()
    private var streamTask: Task<Void, Never>?
    private var statusClearTask: Task<Void, Never>?
    private var isStarted = false
    private var musicAssistantConfigEntryId: String?
    private var searchGeneration: UInt64 = 0
    private let mediaKeyInterceptor = HomeAssistantMediaKeyInterceptor()

    init(
        client: any HomeAssistantClientProtocol = HomeAssistantClient(),
        credentialStore: any HomeAssistantCredentialStoring = KeychainHomeAssistantCredentialStore(),
        defaults: UserDefaults = .standard
    ) {
        self.client = client
        self.credentialStore = credentialStore
        self.defaults = defaults
        self.baseURLString = defaults.string(forKey: Keys.baseURL) ?? ""
        self.enabledEntityIds = defaults.stringArray(forKey: Keys.enabledEntities) ?? []
        self.selectedTarget = MusicPlaybackTarget(storageValue: defaults.string(forKey: Keys.selectedTarget))
        self.pauseMacOnHandoff = defaults.object(forKey: Keys.pauseMacOnHandoff) as? Bool ?? true
        self.radioModeOnHandoff = defaults.object(forKey: Keys.radioModeOnHandoff) as? Bool ?? true
        self.commandMediaKeysEnabled = defaults.object(forKey: Keys.commandMediaKeysEnabled) as? Bool ?? true
        self.recentSearchQueries = defaults.stringArray(forKey: Keys.recentSearches) ?? []
        self.hasSavedToken = (try? credentialStore.loadToken())?.isEmpty == false
    }

    var isConfigured: Bool {
        HomeAssistantClient.normalizedBaseURL(from: baseURLString) != nil && hasSavedToken
    }

    var isUsingHomeAssistantTarget: Bool {
        selectedTarget != .localMac
    }

    var enabledPlayers: [HomeAssistantPlayerState] {
        guard !enabledEntityIds.isEmpty else { return [] }
        return enabledEntityIds.compactMap { playersById[$0] }
    }

    var activeTargetName: String {
        switch selectedTarget {
        case .localMac:
            "Mac"
        case .homeAssistant(let entityId):
            playersById[entityId]?.friendlyName ?? entityId
        }
    }

    var primaryHandoffPlayer: HomeAssistantPlayerState? {
        if let active = activePlayer { return active }
        return enabledPlayers.first ?? availablePlayers.first
    }

    func start() {
        isStarted = true
        guard isConfigured else {
            connectionStatus = .disconnected
            updateMediaKeyInterceptor()
            return
        }
        startEventStream()
        updateMediaKeyInterceptor()
    }

    func stop() {
        isStarted = false
        streamTask?.cancel()
        streamTask = nil
        statusClearTask?.cancel()
        statusClearTask = nil
        mediaKeyInterceptor.stop()
        isMediaKeyInterceptorActive = false
        if case .connecting = connectionStatus {
            connectionStatus = .disconnected
        }
    }

    func togglePlayerEnabled(_ entityId: String) {
        if let index = enabledEntityIds.firstIndex(of: entityId) {
            enabledEntityIds.remove(at: index)
        } else {
            enabledEntityIds.append(entityId)
        }
    }

    func isPlayerEnabled(_ entityId: String) -> Bool {
        enabledEntityIds.contains(entityId)
    }

    func selectTarget(_ target: MusicPlaybackTarget) {
        selectedTarget = target
        if target != .localMac {
            queueItems = []
            Task { await loadQueue() }
        }
    }

    @discardableResult
    func connect(baseURLText: String, tokenText: String) async -> Result<[HomeAssistantPlayerState], HomeAssistantClientError> {
        guard let normalizedURL = HomeAssistantClient.normalizedBaseURL(from: baseURLText) else {
            connectionStatus = .failed(HomeAssistantClientError.invalidURL.localizedDescription)
            return .failure(.invalidURL)
        }

        let trimmedToken = tokenText.trimmingCharacters(in: .whitespacesAndNewlines)
        let resolvedToken: String
        if !trimmedToken.isEmpty {
            resolvedToken = trimmedToken
        } else if let existing = try? credentialStore.loadToken(), !existing.isEmpty {
            resolvedToken = existing
        } else {
            connectionStatus = .failed(HomeAssistantClientError.missingToken.localizedDescription)
            return .failure(.missingToken)
        }

        isBusy = true
        connectionStatus = .connecting
        defer { isBusy = false }

        do {
            let players = try await client.validateAndFetchPlayers(baseURL: normalizedURL, token: resolvedToken)
            try? credentialStore.saveToken(resolvedToken)
            baseURLString = normalizedURL.absoluteString
            defaults.set(baseURLString, forKey: Keys.baseURL)
            hasSavedToken = true
            replaceAllPlayers(players)
            if enabledEntityIds.isEmpty {
                let maPlayers = players.filter(\.isMusicAssistantPlayer).map(\.entityId)
                enabledEntityIds = maPlayers.isEmpty ? Array(players.prefix(4).map(\.entityId)) : maPlayers
            }
            connectionStatus = .connected
            if isStarted {
                startEventStream()
                updateMediaKeyInterceptor()
            }
            return .success(players)
        } catch let error as HomeAssistantClientError {
            connectionStatus = .failed(error.localizedDescription)
            return .failure(error)
        } catch {
            let wrapped = HomeAssistantClientError.network(error.localizedDescription)
            connectionStatus = .failed(wrapped.localizedDescription)
            return .failure(wrapped)
        }
    }

    func disconnect() {
        streamTask?.cancel()
        streamTask = nil
        try? credentialStore.deleteToken()
        hasSavedToken = false
        baseURLString = ""
        defaults.removeObject(forKey: Keys.baseURL)
        enabledEntityIds = []
        selectedTarget = .localMac
        playersById = [:]
        availablePlayers = []
        queueItems = []
        searchResults = []
        artworkCache = [:]
        artworkOrder = []
        musicAssistantConfigEntryId = nil
        connectionStatus = .disconnected
        mediaKeyInterceptor.stop()
        isMediaKeyInterceptorActive = false
        recomputeActivePlayer()
    }

    func refreshPlayers() async {
        guard let (baseURL, token) = resolvedCredentials() else { return }
        do {
            let players = try await client.validateAndFetchPlayers(baseURL: baseURL, token: token)
            replaceAllPlayers(players)
            if !connectionStatus.isConnected {
                connectionStatus = .connected
            }
        } catch let error as HomeAssistantClientError {
            setTemporaryStatus(error.localizedDescription)
        } catch {
            setTemporaryStatus("Не удалось обновить плееры Home Assistant.")
        }
    }

    func togglePlayPause(on explicitEntityId: String? = nil) {
        guard let entityId = explicitEntityId ?? selectedTarget.homeAssistantEntityId else { return }
        let isPlaying = playersById[entityId]?.playbackState.isPlaying == true
        let service = isPlaying ? "media_pause" : "media_play"
        Task {
            await invokeMediaService(service, entityId: entityId)
            try? await Task.sleep(for: .milliseconds(600))
            await refreshPlayers()
        }
    }

    func nextTrack(on explicitEntityId: String? = nil) {
        guard let entityId = explicitEntityId ?? selectedTarget.homeAssistantEntityId else { return }
        Task {
            await invokeMediaService("media_next_track", entityId: entityId)
            try? await Task.sleep(for: .milliseconds(600))
            await refreshPlayers()
        }
    }

    func previousTrack(on explicitEntityId: String? = nil) {
        guard let entityId = explicitEntityId ?? selectedTarget.homeAssistantEntityId else { return }
        Task {
            await invokeMediaService("media_previous_track", entityId: entityId)
            try? await Task.sleep(for: .milliseconds(600))
            await refreshPlayers()
        }
    }

    func seek(to seconds: TimeInterval) {
        guard let entityId = selectedTarget.homeAssistantEntityId else { return }
        Task {
            await invokeMediaService(
                "media_seek",
                entityId: entityId,
                extra: ["seek_position": max(0, seconds)]
            )
        }
    }

    func setVolume(_ level: Double) {
        guard let entityId = selectedTarget.homeAssistantEntityId else { return }
        let clamped = min(max(level, 0), 1)
        if let current = playersById[entityId] {
            let updated = HomeAssistantPlayerState(
                entityId: current.entityId,
                friendlyName: current.friendlyName,
                state: current.state,
                mediaTitle: current.mediaTitle,
                mediaArtist: current.mediaArtist,
                mediaAlbum: current.mediaAlbum,
                entityPicture: current.entityPicture,
                mediaDuration: current.mediaDuration,
                mediaPosition: current.mediaPosition,
                mediaPositionUpdatedAt: current.mediaPositionUpdatedAt,
                volumeLevel: clamped,
                isVolumeMuted: false,
                appName: current.appName,
                source: current.source,
                sourceList: current.sourceList,
                supportedFeatures: current.supportedFeatures,
                isMusicAssistantPlayer: current.isMusicAssistantPlayer,
                activeQueueId: current.activeQueueId
            )
            playersById[entityId] = updated
            if activePlayer?.entityId == entityId {
                activePlayer = updated
            }
        }
        Task {
            await invokeMediaService(
                "volume_set",
                entityId: entityId,
                extra: ["volume_level": clamped]
            )
        }
    }

    func toggleMute() {
        guard let entityId = selectedTarget.homeAssistantEntityId,
              let player = playersById[entityId] else { return }
        Task {
            await invokeMediaService(
                "volume_mute",
                entityId: entityId,
                extra: ["is_volume_muted": !player.isVolumeMuted]
            )
        }
    }

    func openHomeAssistantDashboard() {
        guard let url = HomeAssistantClient.normalizedBaseURL(from: baseURLString) else { return }
        NSWorkspace.shared.open(url)
    }

    func loadQueue() async {
        guard let entityId = selectedTarget.homeAssistantEntityId,
              let (baseURL, token) = resolvedCredentials() else {
            queueItems = []
            return
        }
        isLoadingQueue = true
        defer { isLoadingQueue = false }
        do {
            let body = try JSONSerialization.data(withJSONObject: ["entity_id": entityId])
            let responseData = try await client.callService(
                baseURL: baseURL,
                token: token,
                domain: "music_assistant",
                service: "get_queue",
                body: body,
                returnResponse: true
            )
            if let responseData,
               let response = (try? JSONSerialization.jsonObject(with: responseData)) as? [String: Any] {
                queueItems = HomeAssistantMediaParser.parseQueueItems(from: response, entityId: entityId)
            } else {
                queueItems = []
            }
        } catch {
            queueItems = []
        }
    }

    func playQueueItem(_ item: MusicAssistantQueueItem) async {
        guard let entityId = selectedTarget.homeAssistantEntityId else { return }
        let mediaId = item.uri ?? item.title
        let fallbackQuery = [item.artist, item.title].filter { !$0.isEmpty }.joined(separator: " ")
        _ = await playOnEntity(
            entityId: entityId,
            mediaId: mediaId,
            artist: item.uri == nil ? item.artist : nil,
            mediaType: item.uri == nil ? "track" : nil,
            enqueue: "play",
            radioMode: false,
            fallbackQuery: fallbackQuery
        )
    }

    func clearSearchResults() {
        searchGeneration &+= 1
        searchResults = []
        isSearching = false
    }

    func search(
        query: String,
        filter: MusicAssistantSearchFilter = .all,
        recordHistory: Bool = false
    ) async {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            clearSearchResults()
            return
        }
        guard let (baseURL, token) = resolvedCredentials() else {
            setTemporaryStatus("Сначала подключите Home Assistant в настройках.")
            return
        }

        searchGeneration &+= 1
        let generation = searchGeneration
        isSearching = true
        defer {
            if searchGeneration == generation {
                isSearching = false
            }
        }

        if recordHistory {
            recordSearchQuery(trimmed)
        }

        var payload: [String: Any] = [
            "name": trimmed,
            "media_type": filter.mediaTypesPayload
        ]
        if let entryId = musicAssistantConfigEntryId {
            payload["config_entry_id"] = entryId
        }

        do {
            let body = try JSONSerialization.data(withJSONObject: payload)
            let responseData = try await client.callService(
                baseURL: baseURL,
                token: token,
                domain: "music_assistant",
                service: "search",
                body: body,
                returnResponse: true
            )
            guard searchGeneration == generation else { return }
            if let responseData,
               let response = (try? JSONSerialization.jsonObject(with: responseData)) as? [String: Any] {
                searchResults = HomeAssistantMediaParser.parseSearchResults(from: response)
                if searchResults.isEmpty && recordHistory {
                    setTemporaryStatus("Ничего не найдено в Music Assistant.")
                }
            } else {
                searchResults = []
            }
        } catch {
            guard searchGeneration == generation else { return }
            searchResults = []
            if recordHistory {
                setTemporaryStatus("Поиск Music Assistant недоступен — попробуйте прямой запуск.")
            }
        }
    }

    @discardableResult
    func playSearchResult(
        _ item: MusicAssistantSearchResult,
        enqueue: String = "play",
        radioModeOverride: Bool? = nil,
        on targetEntityId: String? = nil
    ) async -> Bool {
        guard let entityId = targetEntityId
            ?? selectedTarget.homeAssistantEntityId
            ?? primaryHandoffPlayer?.entityId else {
            setTemporaryStatus("Выберите плеер Home Assistant.", isError: true)
            return false
        }
        let useRadio = radioModeOverride ?? (enqueue == "play" && radioModeOnHandoff && item.mediaType == "track")
        let fallbackQuery = [item.artist, item.name].filter { !$0.isEmpty }.joined(separator: " ")
        let ok = await playOnEntity(
            entityId: entityId,
            mediaId: item.uri,
            artist: nil,
            mediaType: item.mediaType,
            enqueue: enqueue,
            radioMode: useRadio,
            fallbackQuery: fallbackQuery
        )
        if ok {
            if enqueue == "play" {
                selectedTarget = .homeAssistant(entityId: entityId)
                let label = useRadio ? "Волна запущена" : "Запущено"
                setTemporaryStatus("\(label) на \(playersById[entityId]?.friendlyName ?? entityId)")
            } else {
                setTemporaryStatus("Добавлено в очередь \(playersById[entityId]?.friendlyName ?? entityId)")
            }
            schedulePostPlayRefresh()
        }
        return ok
    }

    @discardableResult
    func playQueryDirectly(_ query: String, on targetEntityId: String? = nil) async -> Bool {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty,
              let entityId = targetEntityId
                ?? selectedTarget.homeAssistantEntityId
                ?? primaryHandoffPlayer?.entityId else {
            return false
        }
        recordSearchQuery(trimmed)

        if let match = await resolveBestMatch(name: trimmed, artist: nil, mediaTypes: ["track", "album", "playlist", "artist"]) {
            return await playSearchResult(match, enqueue: "play", on: entityId)
        }

        let ok = await playOnEntity(
            entityId: entityId,
            mediaId: trimmed,
            artist: nil,
            mediaType: "track",
            enqueue: "play",
            radioMode: radioModeOnHandoff,
            fallbackQuery: trimmed
        )
        if ok {
            selectedTarget = .homeAssistant(entityId: entityId)
            setTemporaryStatus("Отправлено на \(playersById[entityId]?.friendlyName ?? entityId)")
            schedulePostPlayRefresh()
        }
        return ok
    }

    func handoffTrack(
        title: String,
        artist: String,
        mediaURL: String? = nil,
        to entityId: String
    ) async -> Bool {
        let trimmedTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedArtist = artist.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedTitle.isEmpty || mediaURL != nil else { return false }
        let fallbackQuery = [trimmedArtist, trimmedTitle].filter { !$0.isEmpty }.joined(separator: " ")

        if mediaURL == nil,
           let match = await resolveBestMatch(
               name: trimmedTitle,
               artist: trimmedArtist.isEmpty ? nil : trimmedArtist,
               mediaTypes: ["track"]
           ) {
            let ok = await playOnEntity(
                entityId: entityId,
                mediaId: match.uri,
                artist: nil,
                mediaType: match.mediaType,
                enqueue: "play",
                radioMode: radioModeOnHandoff,
                fallbackQuery: fallbackQuery
            )
            if ok {
                selectedTarget = .homeAssistant(entityId: entityId)
                setTemporaryStatus("Отправлено на \(playersById[entityId]?.friendlyName ?? entityId)")
                schedulePostPlayRefresh()
                return true
            }
        }

        let primaryMediaId = mediaURL ?? trimmedTitle
        let resolvedArtist: String? = (mediaURL == nil && !trimmedArtist.isEmpty) ? trimmedArtist : nil
        let mediaType: String? = mediaURL == nil ? "track" : nil

        let ok = await playOnEntity(
            entityId: entityId,
            mediaId: primaryMediaId,
            artist: resolvedArtist,
            mediaType: mediaType,
            enqueue: "play",
            radioMode: radioModeOnHandoff,
            fallbackQuery: fallbackQuery.isEmpty ? nil : fallbackQuery
        )
        if ok {
            selectedTarget = .homeAssistant(entityId: entityId)
            setTemporaryStatus("Отправлено на \(playersById[entityId]?.friendlyName ?? entityId)")
            schedulePostPlayRefresh()
        }
        return ok
    }

    // MARK: - Private

    private func resolveBestMatch(
        name: String,
        artist: String?,
        mediaTypes: [String]
    ) async -> MusicAssistantSearchResult? {
        guard let (baseURL, token) = resolvedCredentials() else { return nil }
        var payload: [String: Any] = [
            "name": name,
            "media_type": mediaTypes
        ]
        if let artist, !artist.isEmpty {
            payload["artist"] = artist
        }
        if let entryId = musicAssistantConfigEntryId {
            payload["config_entry_id"] = entryId
        }
        guard let body = try? JSONSerialization.data(withJSONObject: payload),
              let responseData = try? await client.callService(
                  baseURL: baseURL,
                  token: token,
                  domain: "music_assistant",
                  service: "search",
                  body: body,
                  returnResponse: true
              ),
              let response = (try? JSONSerialization.jsonObject(with: responseData)) as? [String: Any] else {
            return nil
        }
        let results = HomeAssistantMediaParser.parseSearchResults(from: response)
        let normalizedName = name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let tracks = results.filter { $0.mediaType == "track" }
        return tracks.first(where: { $0.name.lowercased() == normalizedName })
            ?? tracks.first(where: { $0.name.lowercased().contains(normalizedName) || normalizedName.contains($0.name.lowercased()) })
            ?? tracks.first
            ?? results.first
    }

    private func recordSearchQuery(_ query: String) {
        recentSearchQueries.removeAll { $0.caseInsensitiveCompare(query) == .orderedSame }
        recentSearchQueries.insert(query, at: 0)
        if recentSearchQueries.count > 6 {
            recentSearchQueries = Array(recentSearchQueries.prefix(6))
        }
        defaults.set(recentSearchQueries, forKey: Keys.recentSearches)
    }

    private func schedulePostPlayRefresh() {
        Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(600))
            guard let self else { return }
            await self.refreshPlayers()
            await self.loadQueue()
            try? await Task.sleep(for: .milliseconds(1200))
            await self.refreshPlayers()
        }
    }

    private func playOnEntity(
        entityId: String,
        mediaId: String,
        artist: String?,
        mediaType: String?,
        enqueue: String,
        radioMode: Bool,
        fallbackQuery: String? = nil
    ) async -> Bool {
        guard let (baseURL, token) = resolvedCredentials() else {
            setTemporaryStatus("Home Assistant не настроен.", isError: true)
            return false
        }
        isBusy = true
        defer { isBusy = false }

        let knownPlayer = playersById[entityId]
        let isProviderURI = mediaId.contains("://")
            && !mediaId.lowercased().hasPrefix("http://")
            && !mediaId.lowercased().hasPrefix("https://")

        // Home Assistant returns HTTP 200 [] when music_assistant.play_media targets a non-MA entity,
        // so skip the MA call for known non-MA players instead of failing silently.
        if let knownPlayer, !knownPlayer.isMusicAssistantPlayer {
            return await playOnNonMusicAssistantEntity(
                knownPlayer,
                baseURL: baseURL,
                token: token,
                mediaId: mediaId,
                artist: artist,
                isProviderURI: isProviderURI,
                fallbackQuery: fallbackQuery
            )
        }

        var payload: [String: Any] = [
            "entity_id": entityId,
            "media_id": mediaId,
            "enqueue": enqueue
        ]
        if let mediaType {
            payload["media_type"] = mediaType
        }
        if let artist, !artist.isEmpty {
            payload["artist"] = artist
        }
        if radioMode {
            payload["radio_mode"] = true
        }

        do {
            let body = try JSONSerialization.data(withJSONObject: payload)
            _ = try await client.callService(
                baseURL: baseURL,
                token: token,
                domain: "music_assistant",
                service: "play_media",
                body: body,
                returnResponse: false
            )
            return true
        } catch let firstError {
            // Retry without radio_mode if it was enabled (some MA providers reject radio_mode)
            if radioMode {
                var retryPayload = payload
                retryPayload.removeValue(forKey: "radio_mode")
                if let retryBody = try? JSONSerialization.data(withJSONObject: retryPayload),
                   (try? await client.callService(
                       baseURL: baseURL,
                       token: token,
                       domain: "music_assistant",
                       service: "play_media",
                       body: retryBody,
                       returnResponse: false
                   )) != nil {
                    return true
                }
            }

            if knownPlayer?.isMusicAssistantPlayer == true {
                if let haError = firstError as? HomeAssistantClientError {
                    setTemporaryStatus(haError.localizedDescription, isError: true)
                } else {
                    setTemporaryStatus("Music Assistant не смог запустить трек.", isError: true)
                }
                return false
            }

            return await playOnNonMusicAssistantEntity(
                knownPlayer,
                entityIdFallback: entityId,
                baseURL: baseURL,
                token: token,
                mediaId: mediaId,
                artist: artist,
                isProviderURI: isProviderURI,
                fallbackQuery: fallbackQuery
            )
        }
    }

    private func playOnNonMusicAssistantEntity(
        _ player: HomeAssistantPlayerState?,
        entityIdFallback: String? = nil,
        baseURL: URL,
        token: String,
        mediaId: String,
        artist: String?,
        isProviderURI: Bool,
        fallbackQuery: String?
    ) async -> Bool {
        let entityId = player?.entityId ?? entityIdFallback ?? ""
        let lowerId = entityId.lowercased()
        let isYandexStation = lowerId.contains("yandex") || lowerId.contains("iandeks") || lowerId.contains("stantsi")
        let trimmedFallback = fallbackQuery?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let fullQuery: String
        if !trimmedFallback.isEmpty {
            fullQuery = trimmedFallback
        } else if !isProviderURI {
            fullQuery = [artist, mediaId].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " ")
        } else {
            fullQuery = ""
        }

        if isProviderURI && !isYandexStation {
            let playerName = player?.friendlyName ?? entityId
            if let maPlayer = enabledPlayers.first(where: \.isMusicAssistantPlayer)
                ?? availablePlayers.first(where: \.isMusicAssistantPlayer) {
                setTemporaryStatus(
                    "«\(playerName)» не подключена к Music Assistant. Выберите плеер с меткой MA (например, «\(maPlayer.friendlyName)»).",
                    isError: true
                )
            } else {
                setTemporaryStatus(
                    "«\(playerName)» не поддерживает URI Music Assistant — выберите плеер с меткой MA.",
                    isError: true
                )
            }
            return false
        }

        guard !fullQuery.isEmpty else {
            setTemporaryStatus("Не удалось определить название трека для запуска на \(player?.friendlyName ?? entityId).", isError: true)
            return false
        }

        let fallbackPayload: [String: Any] = isYandexStation
            ? [
                "entity_id": entityId,
                "media_content_id": "включи \(fullQuery)",
                "media_content_type": "command"
            ]
            : [
                "entity_id": entityId,
                "media_content_id": fullQuery,
                "media_content_type": "music"
            ]

        do {
            let fallbackBody = try JSONSerialization.data(withJSONObject: fallbackPayload)
            _ = try await client.callService(
                baseURL: baseURL,
                token: token,
                domain: "media_player",
                service: "play_media",
                body: fallbackBody,
                returnResponse: false
            )
            return true
        } catch let fallbackError as HomeAssistantClientError {
            setTemporaryStatus(fallbackError.localizedDescription, isError: true)
            return false
        } catch {
            setTemporaryStatus("Не удалось запустить трек на колонке.", isError: true)
            return false
        }
    }

    private func invokeMediaService(
        _ service: String,
        entityId: String,
        extra: [String: Any] = [:]
    ) async {
        guard let (baseURL, token) = resolvedCredentials() else { return }
        var payload: [String: Any] = ["entity_id": entityId]
        for (key, value) in extra {
            payload[key] = value
        }
        do {
            let body = try JSONSerialization.data(withJSONObject: payload)
            _ = try await client.callService(
                baseURL: baseURL,
                token: token,
                domain: "media_player",
                service: service,
                body: body,
                returnResponse: false
            )
        } catch let error as HomeAssistantClientError {
            setTemporaryStatus(error.localizedDescription)
        } catch {
            setTemporaryStatus("Ошибка отправки команды в Home Assistant.")
        }
    }

    private func startEventStream() {
        streamTask?.cancel()
        guard let (baseURL, token) = resolvedCredentials() else { return }

        streamTask = Task { [weak self] in
            var backoffSeconds: UInt64 = 2
            while !Task.isCancelled {
                guard let self else { return }
                self.connectionStatus = .connecting
                do {
                    let stream = self.client.openEventStream(baseURL: baseURL, token: token)
                    for try await event in stream {
                        guard !Task.isCancelled else { return }
                        backoffSeconds = 2
                        switch event {
                        case .connected(let players, let entryId):
                            if let entryId {
                                self.musicAssistantConfigEntryId = entryId
                            }
                            self.replaceAllPlayers(players)
                            self.connectionStatus = .connected
                        case .playerUpdated(let player):
                            self.upsertPlayer(player)
                        case .playerRemoved(let entityId):
                            self.removePlayer(entityId: entityId)
                        }
                    }
                    if Task.isCancelled { return }
                    self.connectionStatus = .disconnected
                } catch HomeAssistantClientError.unauthorized {
                    self.connectionStatus = .failed(HomeAssistantClientError.unauthorized.localizedDescription)
                    return
                } catch is CancellationError {
                    return
                } catch {
                    self.connectionStatus = .failed("Переподключение…")
                }

                try? await Task.sleep(for: .seconds(backoffSeconds))
                backoffSeconds = min(backoffSeconds * 2, 30)
            }
        }
    }

    private func replaceAllPlayers(_ players: [HomeAssistantPlayerState]) {
        playersById = Dictionary(uniqueKeysWithValues: players.map { ($0.entityId, $0) })
        availablePlayers = players
        recomputeActivePlayer()
    }

    private func upsertPlayer(_ player: HomeAssistantPlayerState) {
        playersById[player.entityId] = player
        availablePlayers = playersById.values.sorted {
            $0.friendlyName.localizedCaseInsensitiveCompare($1.friendlyName) == .orderedAscending
        }
        if selectedTarget.homeAssistantEntityId == player.entityId {
            recomputeActivePlayer()
            updateMediaKeyInterceptor()
        }
    }

    private func removePlayer(entityId: String) {
        playersById.removeValue(forKey: entityId)
        availablePlayers = playersById.values.sorted {
            $0.friendlyName.localizedCaseInsensitiveCompare($1.friendlyName) == .orderedAscending
        }
        if selectedTarget.homeAssistantEntityId == entityId {
            recomputeActivePlayer()
            updateMediaKeyInterceptor()
        }
    }

    private func recomputeActivePlayer() {
        guard case .homeAssistant(let entityId) = selectedTarget,
              let player = playersById[entityId] else {
            activePlayer = nil
            publishActiveSnapshot(nil)
            return
        }
        activePlayer = player
        let artworkData = player.entityPicture.flatMap { artworkCache[$0] }
        let snapshot = player.toNowPlayingSnapshot(artworkData: artworkData)
        publishActiveSnapshot(snapshot)

        if let picture = player.entityPicture,
           artworkData == nil,
           !inFlightArtworkKeys.contains(picture),
           let (baseURL, token) = resolvedCredentials(),
           let pictureURL = player.resolvedPictureURL(baseURL: baseURL) {
            inFlightArtworkKeys.insert(picture)
            Task { [weak self] in
                guard let self else { return }
                let data = await self.client.fetchArtwork(url: pictureURL, token: token, baseURL: baseURL)
                self.inFlightArtworkKeys.remove(picture)
                guard let data else { return }
                self.cacheArtwork(data, forKey: picture)
                if self.activePlayer?.entityPicture == picture {
                    self.recomputeActivePlayer()
                }
            }
        }
    }

    private func publishActiveSnapshot(_ next: NowPlayingSnapshot?) {
        if NowPlayingPublicationPolicy.shouldPublish(previous: activeSnapshot, next: next) {
            activeSnapshot = next
            onActiveSnapshotChange?(next)
        }
    }

    private func cacheArtwork(_ data: Data, forKey key: String) {
        artworkCache[key] = data
        artworkOrder.removeAll { $0 == key }
        artworkOrder.append(key)
        if artworkOrder.count > 30, let evicted = artworkOrder.first {
            artworkOrder.removeFirst()
            artworkCache.removeValue(forKey: evicted)
        }
    }

    private func updateMediaKeyInterceptor() {
        let shouldRun = isStarted && commandMediaKeysEnabled && isConfigured && isUsingHomeAssistantTarget
        guard shouldRun else {
            mediaKeyInterceptor.stop()
            isMediaKeyInterceptorActive = false
            return
        }
        if mediaKeyInterceptor.isActive {
            isMediaKeyInterceptorActive = true
            return
        }
        isMediaKeyInterceptorActive = mediaKeyInterceptor.start { [weak self] action in
            self?.handleCommandMediaKey(action)
        }
    }

    private func handleCommandMediaKey(_ action: HomeAssistantMediaKeyAction) {
        guard let entityId = activePlayer?.entityId ?? primaryHandoffPlayer?.entityId else { return }
        switch action {
        case .playPause:
            togglePlayPause(on: entityId)
        case .nextTrack:
            nextTrack(on: entityId)
        case .previousTrack:
            previousTrack(on: entityId)
        }
    }

    private func resolvedCredentials() -> (URL, String)? {
        guard let url = HomeAssistantClient.normalizedBaseURL(from: baseURLString),
              let token = try? credentialStore.loadToken(),
              !token.isEmpty else {
            return nil
        }
        return (url, token)
    }

    private func setTemporaryStatus(_ message: String, isError: Bool = false) {
        statusMessage = message
        statusClearTask?.cancel()
        statusClearTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(isError ? 10 : 4))
            guard !Task.isCancelled else { return }
            self?.statusMessage = nil
        }
    }
}
