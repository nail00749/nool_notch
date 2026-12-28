import Foundation
import XCTest
@testable import NotchApp

private final class InMemoryHomeAssistantCredentialStore: HomeAssistantCredentialStoring {
    var token: String?

    func loadToken() throws -> String? { token }
    func saveToken(_ token: String) throws { self.token = token }
    func deleteToken() throws { self.token = nil }
}

private final class FakeHomeAssistantClient: HomeAssistantClientProtocol, @unchecked Sendable {
    struct ServiceCall: Equatable {
        let domain: String
        let service: String
        let body: Data
        let returnResponse: Bool
    }

    private let lock = NSLock()
    var playersToReturn: [HomeAssistantPlayerState] = []
    var validateError: Error?
    var serviceCalls: [ServiceCall] = []
    var failMusicAssistantPlay = false
    var queueResponseData: Data?
    var searchResponseData: Data?
    var artworkDataToReturn: Data?

    func validateAndFetchPlayers(baseURL: URL, token: String) async throws -> [HomeAssistantPlayerState] {
        if let validateError { throw validateError }
        return playersToReturn
    }

    func callService(
        baseURL: URL,
        token: String,
        domain: String,
        service: String,
        body: Data,
        returnResponse: Bool
    ) async throws -> Data? {
        let shouldFailMA: Bool = lock.withLock {
            serviceCalls.append(ServiceCall(domain: domain, service: service, body: body, returnResponse: returnResponse))
            return failMusicAssistantPlay
        }

        if domain == "music_assistant", service == "play_media", shouldFailMA {
            throw HomeAssistantClientError.httpError(400, "music_assistant not available")
        }
        if domain == "music_assistant", service == "get_queue" {
            return queueResponseData
        }
        if domain == "music_assistant", service == "search" {
            return searchResponseData
        }
        return nil
    }

    func fetchArtwork(url: URL, token: String, baseURL: URL) async -> Data? {
        artworkDataToReturn
    }

    func openEventStream(baseURL: URL, token: String) -> AsyncThrowingStream<HomeAssistantStreamEvent, Error> {
        let players = playersToReturn
        return AsyncThrowingStream { continuation in
            continuation.yield(.connected(initialPlayers: players, musicAssistantConfigEntryId: "ma-entry-1"))
        }
    }
}

@MainActor
private final class SpyNowPlayingProvider: NowPlayingProviding {
    var onChange: ((NowPlayingSnapshot?) -> Void)?
    var onAccessStateChange: ((Bool) -> Void)?
    var onDiagnosticsChange: ((NowPlayingDiagnostics) -> Void)?

    var togglePlayPauseCount = 0
    var nextTrackCount = 0
    var previousTrackCount = 0
    var refreshCount = 0

    func start() {}
    func stop() {}
    func refresh() { refreshCount += 1 }
    func setPollingMode(_ mode: NowPlayingPollingMode) {}
    func togglePlayPause() { togglePlayPauseCount += 1 }
    func previousTrack() { previousTrackCount += 1 }
    func nextTrack() { nextTrackCount += 1 }
    func seek(to time: TimeInterval) {}
    func openPlayer() {}
}

@MainActor
final class HomeAssistantMediaTests: XCTestCase {
    func testURLNormalizationAndWebSocketMapping() throws {
        let httpURL = try XCTUnwrap(HomeAssistantClient.normalizedBaseURL(from: "homeassistant.local:8123/"))
        XCTAssertEqual(httpURL.absoluteString, "http://homeassistant.local:8123")
        XCTAssertEqual(
            HomeAssistantClient.webSocketURL(from: httpURL)?.absoluteString,
            "ws://homeassistant.local:8123/api/websocket"
        )

        let httpsURL = try XCTUnwrap(HomeAssistantClient.normalizedBaseURL(from: "https://ha.example.com///"))
        XCTAssertEqual(httpsURL.absoluteString, "https://ha.example.com")
        XCTAssertEqual(
            HomeAssistantClient.webSocketURL(from: httpsURL)?.absoluteString,
            "wss://ha.example.com/api/websocket"
        )

        XCTAssertNil(HomeAssistantClient.normalizedBaseURL(from: "   "))
    }

    func testParserDecodesYandexStationAndBuildsSnapshot() throws {
        let raw: [String: Any] = [
            "entity_id": "media_player.yandex_station_living_room",
            "state": "playing",
            "attributes": [
                "friendly_name": "Яндекс Станция",
                "media_title": "Группа крови",
                "media_artist": "Кино",
                "media_album_name": "Группа крови",
                "media_duration": 284.0,
                "media_position": 42.5,
                "media_position_updated_at": "2026-12-22T09:00:00.500000+00:00",
                "volume_level": 0.45,
                "is_volume_muted": false,
                "entity_picture": "/api/media_player_proxy/media_player.yandex_station?token=abc",
                "active_queue": "media_player.yandex_station_living_room",
                "supported_features": 152511
            ]
        ]

        let player = try XCTUnwrap(HomeAssistantMediaParser.parsePlayerState(from: raw))
        XCTAssertEqual(player.friendlyName, "Яндекс Станция")
        XCTAssertTrue(player.isMusicAssistantPlayer)
        XCTAssertEqual(player.playbackState, .playing)
        XCTAssertEqual(player.volumeLevel, 0.45)

        let baseURL = try XCTUnwrap(URL(string: "http://ha.local:8123"))
        XCTAssertEqual(
            player.resolvedPictureURL(baseURL: baseURL)?.absoluteString,
            "http://ha.local:8123/api/media_player_proxy/media_player.yandex_station?token=abc"
        )

        let snapshot = try XCTUnwrap(player.toNowPlayingSnapshot(artworkData: nil))
        XCTAssertEqual(snapshot.title, "Группа крови")
        XCTAssertEqual(snapshot.artist, "Кино")
        XCTAssertEqual(snapshot.appName, "Яндекс Станция")
        XCTAssertEqual(snapshot.duration, 284.0)
        XCTAssertEqual(snapshot.elapsedTime, 42.5)
        XCTAssertEqual(snapshot.playbackState, .playing)
    }

    func testParserDecodesQueueAndSearchResponses() {
        let queuePayload: [String: Any] = [
            "service_response": [
                "media_player.station": [
                    "current_item": [
                        "queue_item_id": "q1",
                        "duration": 210,
                        "media_item": [
                            "name": "Track One",
                            "uri": "ytmusic://track/1",
                            "artists": [["name": "Artist A"]]
                        ]
                    ],
                    "items": [
                        [
                            "queue_item_id": "q1",
                            "duration": 210,
                            "media_item": [
                                "name": "Track One",
                                "uri": "ytmusic://track/1",
                                "artists": [["name": "Artist A"]]
                            ]
                        ],
                        [
                            "queue_item_id": "q2",
                            "duration": 185,
                            "media_item": [
                                "name": "Track Two",
                                "uri": "yandex://track/2",
                                "artists": [["name": "Artist B"]]
                            ]
                        ]
                    ]
                ]
            ]
        ]

        let queue = HomeAssistantMediaParser.parseQueueItems(from: queuePayload, entityId: "media_player.station")
        XCTAssertEqual(queue.count, 2)
        XCTAssertTrue(queue[0].isCurrent)
        XCTAssertFalse(queue[1].isCurrent)
        XCTAssertEqual(queue[1].artist, "Artist B")
        XCTAssertEqual(queue[1].formattedDuration, "3:05")

        let searchPayload: [String: Any] = [
            "service_response": [
                "tracks": [
                    [
                        "name": "Starlight",
                        "uri": "ytmusic://track/99",
                        "artists": [["name": "Muse"]],
                        "album": ["name": "Black Holes"]
                    ]
                ]
            ]
        ]

        let search = HomeAssistantMediaParser.parseSearchResults(from: searchPayload)
        XCTAssertEqual(search.count, 1)
        XCTAssertEqual(search[0].name, "Starlight")
        XCTAssertEqual(search[0].artist, "Muse")
        XCTAssertEqual(search[0].album, "Black Holes")
        XCTAssertEqual(search[0].mediaType, "track")
        XCTAssertEqual(search[0].providerDisplayName, "YT Music")
        XCTAssertTrue(MusicAssistantSearchFilter.track.matches(search[0]))
        XCTAssertFalse(MusicAssistantSearchFilter.album.matches(search[0]))
    }

    func testPlayQueryDirectlyResolvesExactURIViaSearch() async throws {
        let suiteName = "ha-smart-play-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let client = FakeHomeAssistantClient()
        let station = HomeAssistantPlayerState(
            entityId: "media_player.yandex_station",
            friendlyName: "Яндекс Станция",
            state: "paused",
            mediaTitle: nil,
            mediaArtist: nil,
            mediaAlbum: nil,
            entityPicture: nil,
            mediaDuration: nil,
            mediaPosition: nil,
            mediaPositionUpdatedAt: nil,
            volumeLevel: 0.4,
            isVolumeMuted: false,
            appName: "Music Assistant",
            source: nil,
            sourceList: [],
            supportedFeatures: 4,
            isMusicAssistantPlayer: true,
            activeQueueId: "q1"
        )
        client.playersToReturn = [station]
        client.searchResponseData = try JSONSerialization.data(withJSONObject: [
            "service_response": [
                "tracks": [
                    [
                        "name": "Дежавю",
                        "uri": "yandex_music--abc://track/777",
                        "artists": [["name": "kizaru"]]
                    ]
                ]
            ]
        ])

        let credentials = InMemoryHomeAssistantCredentialStore()
        let store = HomeAssistantMediaStore(client: client, credentialStore: credentials, defaults: defaults)
        _ = await store.connect(baseURLText: "http://ha.local:8123", tokenText: "tok")

        await store.playQueryDirectly("kizaru дежавю")

        let playCall = try XCTUnwrap(client.serviceCalls.first(where: { $0.domain == "music_assistant" && $0.service == "play_media" }))
        let bodyDict = try XCTUnwrap(JSONSerialization.jsonObject(with: playCall.body) as? [String: Any])
        XCTAssertEqual(bodyDict["media_id"] as? String, "yandex_music--abc://track/777")
        XCTAssertEqual(store.recentSearchQueries.first, "kizaru дежавю")
    }

    func testMediaKeyParserHandlesPlainPlayNextPrevAndIgnoresModifiedKeys() {
        let playDown = (16 << 16) | (0x0A << 8)
        let playUp = (16 << 16) | (0x0B << 8)
        let playRepeat = (16 << 16) | (0x0A << 8) | 0x1
        let nextDown = (17 << 16) | (0x0A << 8)
        let prevDown = (18 << 16) | (0x0A << 8)
        let volumeUpDown = (0 << 16) | (0x0A << 8)

        // Plain Play triggers playPause and consumes keyUp / repeat
        XCTAssertEqual(
            HomeAssistantMediaKeyParser.decide(subtype: 8, data1: playDown, flags: []),
            .trigger(.playPause)
        )
        XCTAssertEqual(
            HomeAssistantMediaKeyParser.decide(subtype: 8, data1: playUp, flags: []),
            .consume
        )
        XCTAssertEqual(
            HomeAssistantMediaKeyParser.decide(subtype: 8, data1: playRepeat, flags: []),
            .consume
        )

        // Plain Next / Previous (even with secondary Fn flag on MacBook)
        XCTAssertEqual(
            HomeAssistantMediaKeyParser.decide(subtype: 8, data1: nextDown, flags: .maskSecondaryFn),
            .trigger(.nextTrack)
        )
        XCTAssertEqual(
            HomeAssistantMediaKeyParser.decide(subtype: 8, data1: prevDown, flags: []),
            .trigger(.previousTrack)
        )

        // Volume keys stay untouched
        XCTAssertEqual(
            HomeAssistantMediaKeyParser.decide(subtype: 8, data1: volumeUpDown, flags: []),
            .passThrough
        )

        // Modified Play (Cmd/Option) passes through
        XCTAssertEqual(
            HomeAssistantMediaKeyParser.decide(subtype: 8, data1: playDown, flags: .maskCommand),
            .passThrough
        )
        XCTAssertEqual(
            HomeAssistantMediaKeyParser.decide(subtype: 8, data1: playDown, flags: .maskAlternate),
            .passThrough
        )
    }

    func testStoreConnectSelectHandoffAndFallback() async throws {
        let suiteName = "ha-media-tests-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let client = FakeHomeAssistantClient()
        let station = HomeAssistantPlayerState(
            entityId: "media_player.yandex_station",
            friendlyName: "Яндекс Станция",
            state: "playing",
            mediaTitle: "Спокойная ночь",
            mediaArtist: "Кино",
            mediaAlbum: nil,
            entityPicture: nil,
            mediaDuration: 360,
            mediaPosition: 10,
            mediaPositionUpdatedAt: Date(),
            volumeLevel: 0.5,
            isVolumeMuted: false,
            appName: "Music Assistant",
            source: nil,
            sourceList: [],
            supportedFeatures: 4,
            isMusicAssistantPlayer: true,
            activeQueueId: "media_player.yandex_station"
        )
        client.playersToReturn = [station]

        let credentials = InMemoryHomeAssistantCredentialStore()
        let store = HomeAssistantMediaStore(client: client, credentialStore: credentials, defaults: defaults)

        let result = await store.connect(baseURLText: "http://ha.local:8123", tokenText: "secret-token")
        guard case .success(let players) = result else {
            return XCTFail("Expected successful connect")
        }
        XCTAssertEqual(players.count, 1)
        XCTAssertEqual(credentials.token, "secret-token")
        XCTAssertEqual(store.enabledEntityIds, ["media_player.yandex_station"])

        store.selectTarget(.homeAssistant(entityId: "media_player.yandex_station"))
        XCTAssertEqual(store.activeSnapshot?.title, "Спокойная ночь")
        XCTAssertEqual(store.activeTargetName, "Яндекс Станция")

        // Handoff uses music_assistant.play_media first
        let ok = await store.handoffTrack(title: "Кукушка", artist: "Кино", to: "media_player.yandex_station")
        XCTAssertTrue(ok)
        XCTAssertTrue(
            client.serviceCalls.contains(where: { $0.domain == "music_assistant" && $0.service == "play_media" })
        )

        // Fallback to media_player.play_media when music_assistant fails on non-MA player
        let plainSpeaker = HomeAssistantPlayerState(
            entityId: "media_player.plain_speaker",
            friendlyName: "Plain Speaker",
            state: "idle",
            mediaTitle: nil,
            mediaArtist: nil,
            mediaAlbum: nil,
            entityPicture: nil,
            mediaDuration: nil,
            mediaPosition: nil,
            mediaPositionUpdatedAt: nil,
            volumeLevel: 0.5,
            isVolumeMuted: false,
            appName: nil,
            source: nil,
            sourceList: [],
            supportedFeatures: 4,
            isMusicAssistantPlayer: false,
            activeQueueId: nil
        )
        client.playersToReturn = [station, plainSpeaker]
        await store.refreshPlayers()
        client.failMusicAssistantPlay = true
        let fallbackOK = await store.handoffTrack(title: "Перемен", artist: "Кино", to: "media_player.plain_speaker")
        XCTAssertTrue(fallbackOK)
        XCTAssertTrue(
            client.serviceCalls.contains(where: { $0.domain == "media_player" && $0.service == "play_media" })
        )

        store.disconnect()
        XCTAssertNil(credentials.token)
        XCTAssertEqual(store.selectedTarget, .localMac)
        XCTAssertTrue(store.availablePlayers.isEmpty)
    }

    func testNotchViewModelRoutesTargetAndHandoffPausesLocalMac() async throws {
        let suiteName = "ha-vm-tests-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let client = FakeHomeAssistantClient()
        let station = HomeAssistantPlayerState(
            entityId: "media_player.yandex_station",
            friendlyName: "Яндекс Станция",
            state: "playing",
            mediaTitle: "Station Track",
            mediaArtist: "Station Artist",
            mediaAlbum: nil,
            entityPicture: nil,
            mediaDuration: 200,
            mediaPosition: 20,
            mediaPositionUpdatedAt: Date(),
            volumeLevel: 0.6,
            isVolumeMuted: false,
            appName: "Music Assistant",
            source: nil,
            sourceList: [],
            supportedFeatures: 4,
            isMusicAssistantPlayer: true,
            activeQueueId: "media_player.yandex_station"
        )
        client.playersToReturn = [station]

        let credentials = InMemoryHomeAssistantCredentialStore()
        let haStore = HomeAssistantMediaStore(client: client, credentialStore: credentials, defaults: defaults)
        _ = await haStore.connect(baseURLText: "http://ha.local:8123", tokenText: "tok")

        let spyLocal = SpyNowPlayingProvider()
        let modules = AppModuleStore(defaults: nil)
        for module in AppModuleID.allCases {
            modules.setEnabled(module, enabled: module == .music)
        }
        let viewModel = NotchViewModel(
            providers: [],
            nowPlayingProvider: spyLocal,
            modules: modules,
            homeAssistantMusic: haStore,
            displays: makeTestDisplayFeatureModel()
        )
        defer { viewModel.stop() }

        let macSnapshot = NowPlayingSnapshot(
            id: "mac-1",
            title: "Mac Browser Track",
            artist: "Mac Artist",
            album: nil,
            appName: "Safari",
            artworkData: nil,
            duration: 180,
            elapsedTime: 12,
            playbackRate: 1,
            playbackState: .playing,
            updatedAt: Date()
        )
        spyLocal.onChange?(macSnapshot)

        XCTAssertEqual(viewModel.nowPlayingSnapshot?.title, "Mac Browser Track")

        // Switch to Yandex Station without losing Mac snapshot
        viewModel.selectMusicTarget(.homeAssistant(entityId: "media_player.yandex_station"))
        XCTAssertEqual(viewModel.nowPlayingSnapshot?.title, "Station Track")
        XCTAssertEqual(viewModel.localNowPlayingSnapshot?.title, "Mac Browser Track")

        // Next track goes to HA, NOT Mac
        viewModel.nowPlayingNextTrack()
        try await Task.sleep(for: .milliseconds(30))
        XCTAssertEqual(spyLocal.nextTrackCount, 0)
        XCTAssertTrue(client.serviceCalls.contains(where: { $0.domain == "media_player" && $0.service == "media_next_track" }))

        // Switch back to Mac and handoff -> should pause Mac
        viewModel.selectMusicTarget(.localMac)
        XCTAssertEqual(viewModel.nowPlayingSnapshot?.title, "Mac Browser Track")
        viewModel.handoffCurrentTrackToHomeAssistant(entityId: "media_player.yandex_station")
        try await Task.sleep(for: .milliseconds(50))
        XCTAssertEqual(spyLocal.togglePlayPauseCount, 1)
        XCTAssertEqual(haStore.selectedTarget, .homeAssistant(entityId: "media_player.yandex_station"))
    }

    func testPlaySearchResultSkipsSilentMACallForNonMAPlayerAndReportsAlternative() async throws {
        let suiteName = "ha-non-ma-uri-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let client = FakeHomeAssistantClient()
        let openStation = HomeAssistantPlayerState(
            entityId: "media_player.openstation_max",
            friendlyName: "Станция Макс (OpenStation)",
            state: "paused",
            mediaTitle: "Старый трек",
            mediaArtist: nil,
            mediaAlbum: nil,
            entityPicture: nil,
            mediaDuration: nil,
            mediaPosition: nil,
            mediaPositionUpdatedAt: nil,
            volumeLevel: 0.4,
            isVolumeMuted: false,
            appName: nil,
            source: nil,
            sourceList: [],
            supportedFeatures: 4,
            isMusicAssistantPlayer: false,
            activeQueueId: nil
        )
        let maStation = HomeAssistantPlayerState(
            entityId: "media_player.iandeks_stantsiia_maks",
            friendlyName: "Яндекс Станция Макс (AirPlay)",
            state: "idle",
            mediaTitle: nil,
            mediaArtist: nil,
            mediaAlbum: nil,
            entityPicture: nil,
            mediaDuration: nil,
            mediaPosition: nil,
            mediaPositionUpdatedAt: nil,
            volumeLevel: 0.4,
            isVolumeMuted: false,
            appName: "Music Assistant",
            source: nil,
            sourceList: [],
            supportedFeatures: 4,
            isMusicAssistantPlayer: true,
            activeQueueId: "q-ma"
        )
        client.playersToReturn = [openStation, maStation]

        let credentials = InMemoryHomeAssistantCredentialStore()
        let store = HomeAssistantMediaStore(client: client, credentialStore: credentials, defaults: defaults)
        _ = await store.connect(baseURLText: "http://ha.local:8123", tokenText: "tok")
        store.enabledEntityIds = ["media_player.openstation_max"]
        store.selectTarget(.homeAssistant(entityId: "media_player.openstation_max"))

        let item = MusicAssistantSearchResult(
            uri: "yandex_music--abc://track/777",
            name: "Новый трек",
            artist: "Артист",
            album: nil,
            mediaType: "track",
            imageURL: nil,
            provider: "yandex_music"
        )

        let ok = await store.playSearchResult(item, enqueue: "play", radioModeOverride: false)
        XCTAssertFalse(ok)
        XCTAssertFalse(client.serviceCalls.contains(where: { $0.domain == "music_assistant" && $0.service == "play_media" }))
        XCTAssertFalse(client.serviceCalls.contains(where: { $0.domain == "media_player" && $0.service == "play_media" }))
        XCTAssertTrue(store.statusMessage?.contains("Яндекс Станция Макс (AirPlay)") == true)
    }

    func testPlaySearchResultOnNonMAYandexStationUsesReadableTitleNotURI() async throws {
        let suiteName = "ha-non-ma-yandex-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let client = FakeHomeAssistantClient()
        let yandex = HomeAssistantPlayerState(
            entityId: "media_player.yandex_station_mini",
            friendlyName: "Станция Мини",
            state: "idle",
            mediaTitle: nil,
            mediaArtist: nil,
            mediaAlbum: nil,
            entityPicture: nil,
            mediaDuration: nil,
            mediaPosition: nil,
            mediaPositionUpdatedAt: nil,
            volumeLevel: 0.4,
            isVolumeMuted: false,
            appName: nil,
            source: nil,
            sourceList: [],
            supportedFeatures: 4,
            isMusicAssistantPlayer: false,
            activeQueueId: nil
        )
        client.playersToReturn = [yandex]

        let credentials = InMemoryHomeAssistantCredentialStore()
        let store = HomeAssistantMediaStore(client: client, credentialStore: credentials, defaults: defaults)
        _ = await store.connect(baseURLText: "http://ha.local:8123", tokenText: "tok")

        let item = MusicAssistantSearchResult(
            uri: "yandex_music--abc://track/777",
            name: "Группа крови",
            artist: "Кино",
            album: nil,
            mediaType: "track",
            imageURL: nil,
            provider: "yandex_music"
        )

        let ok = await store.playSearchResult(item, enqueue: "play", radioModeOverride: false, on: yandex.entityId)
        XCTAssertTrue(ok)
        XCTAssertFalse(client.serviceCalls.contains(where: { $0.domain == "music_assistant" && $0.service == "play_media" }))
        let call = try XCTUnwrap(client.serviceCalls.first(where: { $0.domain == "media_player" && $0.service == "play_media" }))
        let body = try XCTUnwrap(JSONSerialization.jsonObject(with: call.body) as? [String: Any])
        XCTAssertEqual(body["media_content_id"] as? String, "включи Кино Группа крови")
        XCTAssertEqual(body["media_content_type"] as? String, "command")
    }
}
