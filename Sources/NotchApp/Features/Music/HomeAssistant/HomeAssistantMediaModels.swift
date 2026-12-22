import Foundation

enum MusicPlaybackTarget: Equatable, Hashable, Sendable {
    case localMac
    case homeAssistant(entityId: String)

    var storageValue: String {
        switch self {
        case .localMac:
            "local-mac"
        case .homeAssistant(let entityId):
            "ha:\(entityId)"
        }
    }

    init(storageValue: String?) {
        guard let storageValue, storageValue.hasPrefix("ha:") else {
            self = .localMac
            return
        }
        let entityId = String(storageValue.dropFirst(3))
        self = entityId.isEmpty ? .localMac : .homeAssistant(entityId: entityId)
    }

    var homeAssistantEntityId: String? {
        if case .homeAssistant(let entityId) = self {
            return entityId
        }
        return nil
    }
}

enum HomeAssistantConnectionStatus: Equatable, Sendable {
    case disconnected
    case connecting
    case connected
    case failed(String)

    var isConnected: Bool {
        if case .connected = self { return true }
        return false
    }

    var displayText: String {
        switch self {
        case .disconnected: "Отключено"
        case .connecting: "Подключение…"
        case .connected: "Подключено"
        case .failed(let reason): reason
        }
    }
}

struct HomeAssistantPlayerState: Identifiable, Equatable, Sendable {
    let entityId: String
    let friendlyName: String
    let state: String
    let mediaTitle: String?
    let mediaArtist: String?
    let mediaAlbum: String?
    let entityPicture: String?
    let mediaDuration: TimeInterval?
    let mediaPosition: TimeInterval?
    let mediaPositionUpdatedAt: Date?
    let volumeLevel: Double?
    let isVolumeMuted: Bool
    let appName: String?
    let source: String?
    let sourceList: [String]
    let supportedFeatures: Int
    let isMusicAssistantPlayer: Bool
    let activeQueueId: String?

    var id: String { entityId }

    var playbackState: NowPlayingPlaybackState {
        switch state.lowercased() {
        case "playing", "buffering":
            .playing
        case "paused":
            .paused
        default:
            .unknown
        }
    }

    var isUnavailable: Bool {
        let lower = state.lowercased()
        return lower == "unavailable" || lower == "unknown"
    }

    var stateDisplayText: String {
        switch state.lowercased() {
        case "playing": "Играет"
        case "paused": "Пауза"
        case "buffering": "Буферизация"
        case "idle": "Ожидание"
        case "standby": "Режим сна"
        case "off": "Выключено"
        case "unavailable": "Недоступно"
        default: state
        }
    }

    var supportsVolume: Bool {
        volumeLevel != nil || (supportedFeatures & 4) != 0
    }

    var supportsSeek: Bool {
        (supportedFeatures & 2) != 0 || (mediaDuration ?? 0) > 0
    }

    func resolvedPictureURL(baseURL: URL) -> URL? {
        guard let entityPicture, !entityPicture.isEmpty else { return nil }
        if entityPicture.hasPrefix("http://") || entityPicture.hasPrefix("https://") {
            return URL(string: entityPicture)
        }
        var components = URLComponents(url: baseURL, resolvingAgainstBaseURL: false)
        if let queryIndex = entityPicture.firstIndex(of: "?") {
            let pathPart = String(entityPicture[..<queryIndex])
            let queryPart = String(entityPicture[entityPicture.index(after: queryIndex)...])
            components?.path = pathPart.hasPrefix("/") ? pathPart : "/\(pathPart)"
            components?.percentEncodedQuery = queryPart
        } else {
            components?.path = entityPicture.hasPrefix("/") ? entityPicture : "/\(entityPicture)"
            components?.query = nil
        }
        return components?.url
    }

    func toNowPlayingSnapshot(
        artworkData: Data?,
        fallbackDate: Date = Date()
    ) -> NowPlayingSnapshot? {
        let trimmedTitle = mediaTitle?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let trimmedArtist = mediaArtist?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let hasActiveMedia = !trimmedTitle.isEmpty || playbackState == .playing || playbackState == .paused
        guard hasActiveMedia else { return nil }

        let resolvedTitle = trimmedTitle.isEmpty ? friendlyName : trimmedTitle
        let resolvedArtist = trimmedArtist.isEmpty ? (appName ?? stateDisplayText) : trimmedArtist
        let duration = max(mediaDuration ?? 0, 0)
        let elapsed = max(mediaPosition ?? 0, 0)
        let updatedAt = mediaPositionUpdatedAt ?? fallbackDate
        let rate: Double = playbackState.isPlaying ? 1.0 : 0.0

        return NowPlayingSnapshot(
            id: "ha|\(entityId)|\(resolvedTitle)|\(resolvedArtist)",
            title: resolvedTitle,
            artist: resolvedArtist,
            album: mediaAlbum,
            appName: friendlyName,
            applicationBundleIdentifier: nil,
            artworkData: artworkData,
            duration: duration,
            elapsedTime: elapsed,
            playbackRate: rate,
            playbackState: playbackState,
            updatedAt: updatedAt
        )
    }
}

struct MusicAssistantQueueItem: Identifiable, Equatable, Sendable {
    let queueItemId: String
    let title: String
    let artist: String
    let duration: TimeInterval?
    let imageURL: String?
    let uri: String?
    let isCurrent: Bool

    var id: String { queueItemId }

    var formattedDuration: String? {
        guard let duration, duration.isFinite, duration > 0 else { return nil }
        let total = Int(duration.rounded(.down))
        return "\(total / 60):\(String(format: "%02d", total % 60))"
    }
}

struct MusicAssistantSearchResult: Identifiable, Equatable, Sendable {
    let uri: String
    let name: String
    let artist: String
    let album: String?
    let mediaType: String
    let imageURL: String?
    let provider: String?

    var id: String { "\(mediaType)|\(uri)|\(name)|\(artist)" }

    var mediaTypeDisplayName: String {
        switch mediaType.lowercased() {
        case "track": "Трек"
        case "album": "Альбом"
        case "artist": "Исполнитель"
        case "playlist": "Плейлист"
        default: mediaType
        }
    }

    var providerDisplayName: String? {
        let source = (provider ?? uri).lowercased()
        if source.contains("yandex") { return "Яндекс" }
        if source.contains("ytmusic") || source.contains("youtube") { return "YT Music" }
        if source.contains("spotify") { return "Spotify" }
        if source.contains("apple") { return "Apple" }
        if source.contains("filesystem") || source.contains("local") { return "Локально" }
        return nil
    }

    var resolvedImageURL: URL? {
        guard let imageURL, !imageURL.isEmpty else { return nil }
        return URL(string: imageURL)
    }
}

enum MusicAssistantSearchFilter: String, CaseIterable, Identifiable, Sendable {
    case all = "Всё"
    case track = "Треки"
    case artist = "Артисты"
    case album = "Альбомы"
    case playlist = "Плейлисты"

    var id: String { rawValue }

    var mediaTypesPayload: [String] {
        switch self {
        case .all: ["track", "artist", "album", "playlist"]
        case .track: ["track"]
        case .artist: ["artist"]
        case .album: ["album"]
        case .playlist: ["playlist"]
        }
    }

    func matches(_ item: MusicAssistantSearchResult) -> Bool {
        self == .all || item.mediaType.lowercased() == rawMediaType
    }

    private var rawMediaType: String {
        switch self {
        case .all: ""
        case .track: "track"
        case .artist: "artist"
        case .album: "album"
        case .playlist: "playlist"
        }
    }
}

enum HomeAssistantMediaParser {
    static func parsePlayerState(from raw: [String: Any]) -> HomeAssistantPlayerState? {
        guard let entityId = raw["entity_id"] as? String,
              entityId.hasPrefix("media_player.") else {
            return nil
        }

        let state = (raw["state"] as? String) ?? "unknown"
        let attributes = (raw["attributes"] as? [String: Any]) ?? [:]
        let friendlyName = nonEmptyString(attributes["friendly_name"]) ?? entityId
        let mediaTitle = nonEmptyString(attributes["media_title"])
        let mediaArtist = nonEmptyString(attributes["media_artist"])
            ?? nonEmptyString(attributes["media_channel"])
        let mediaAlbum = nonEmptyString(attributes["media_album_name"])
        let entityPicture = nonEmptyString(attributes["entity_picture_local"])
            ?? nonEmptyString(attributes["entity_picture"])
        let mediaDuration = doubleValue(attributes["media_duration"])
        let mediaPosition = doubleValue(attributes["media_position"])
        let mediaPositionUpdatedAt = parseISODate(attributes["media_position_updated_at"] as? String)
        let volumeLevel = doubleValue(attributes["volume_level"]).map { min(max($0, 0), 1) }
        let isVolumeMuted = (attributes["is_volume_muted"] as? Bool) ?? false
        let appName = nonEmptyString(attributes["app_name"])
        let source = nonEmptyString(attributes["source"])
        let sourceList = (attributes["source_list"] as? [String]) ?? []
        let supportedFeatures = (attributes["supported_features"] as? Int) ?? 0
        let activeQueueId = nonEmptyString(attributes["active_queue"])
        let isMA = activeQueueId != nil
            || attributes["mass_player_type"] != nil
            || nonEmptyString(attributes["app_id"])?.lowercased().contains("music_assistant") == true

        return HomeAssistantPlayerState(
            entityId: entityId,
            friendlyName: friendlyName,
            state: state,
            mediaTitle: mediaTitle,
            mediaArtist: mediaArtist,
            mediaAlbum: mediaAlbum,
            entityPicture: entityPicture,
            mediaDuration: mediaDuration,
            mediaPosition: mediaPosition,
            mediaPositionUpdatedAt: mediaPositionUpdatedAt,
            volumeLevel: volumeLevel,
            isVolumeMuted: isVolumeMuted,
            appName: appName,
            source: source,
            sourceList: sourceList,
            supportedFeatures: supportedFeatures,
            isMusicAssistantPlayer: isMA,
            activeQueueId: activeQueueId
        )
    }

    static func parseQueueItems(
        from response: [String: Any],
        entityId: String
    ) -> [MusicAssistantQueueItem] {
        let root: [String: Any]
        if let serviceResponse = response["service_response"] as? [String: Any] {
            root = serviceResponse
        } else {
            root = response
        }

        let queueDict: [String: Any]
        if let byEntity = root[entityId] as? [String: Any] {
            queueDict = byEntity
        } else if let firstValue = root.values.first as? [String: Any],
                  firstValue["current_item"] != nil || firstValue["items"] != nil {
            queueDict = firstValue
        } else {
            queueDict = root
        }

        let currentId = (queueDict["current_item"] as? [String: Any])?["queue_item_id"] as? String
        var results: [MusicAssistantQueueItem] = []
        var seenIds = Set<String>()

        if let rawItems = queueDict["items"] as? [[String: Any]] {
            for rawItem in rawItems {
                if let parsed = parseSingleQueueItem(rawItem, currentId: currentId) {
                    if seenIds.insert(parsed.queueItemId).inserted {
                        results.append(parsed)
                    }
                }
            }
        } else {
            if let currentRaw = queueDict["current_item"] as? [String: Any],
               let item = parseSingleQueueItem(currentRaw, currentId: currentId, forceCurrent: true) {
                seenIds.insert(item.queueItemId)
                results.append(item)
            }
            if let nextRaw = queueDict["next_item"] as? [String: Any],
               let item = parseSingleQueueItem(nextRaw, currentId: currentId) {
                if seenIds.insert(item.queueItemId).inserted {
                    results.append(item)
                }
            }
        }

        return results
    }

    static func parseSearchResults(from response: [String: Any]) -> [MusicAssistantSearchResult] {
        let root = (response["service_response"] as? [String: Any]) ?? response
        var results: [MusicAssistantSearchResult] = []
        let bucketMap: [(key: String, mediaType: String)] = [
            ("tracks", "track"),
            ("artists", "artist"),
            ("albums", "album"),
            ("playlists", "playlist")
        ]

        for (key, mediaType) in bucketMap {
            guard let items = root[key] as? [[String: Any]] else { continue }
            for raw in items {
                guard let name = nonEmptyString(raw["name"]),
                      let uri = nonEmptyString(raw["uri"]) else {
                    continue
                }
                let artist = extractArtists(from: raw)
                let album = (raw["album"] as? [String: Any]).flatMap { nonEmptyString($0["name"]) }
                let imageURL = nonEmptyString(raw["image"])
                    ?? (raw["album"] as? [String: Any]).flatMap { nonEmptyString($0["image"]) }
                    ?? (raw["metadata"] as? [String: Any]).flatMap { nonEmptyString($0["image"]) }
                let provider = nonEmptyString(raw["provider"])
                results.append(
                    MusicAssistantSearchResult(
                        uri: uri,
                        name: name,
                        artist: artist,
                        album: album,
                        mediaType: mediaType,
                        imageURL: imageURL,
                        provider: provider
                    )
                )
            }
        }

        return results
    }

    private static func parseSingleQueueItem(
        _ raw: [String: Any],
        currentId: String?,
        forceCurrent: Bool = false
    ) -> MusicAssistantQueueItem? {
        let mediaItem = (raw["media_item"] as? [String: Any]) ?? raw
        let title = nonEmptyString(mediaItem["name"]) ?? nonEmptyString(raw["name"])
        guard let title else { return nil }
        let itemId = nonEmptyString(raw["queue_item_id"])
            ?? nonEmptyString(mediaItem["uri"])
            ?? "\(title)|\(extractArtists(from: mediaItem))"
        let artist = extractArtists(from: mediaItem)
        let duration = doubleValue(raw["duration"]) ?? doubleValue(mediaItem["duration"])
        let imageURL = nonEmptyString(raw["image"]) ?? nonEmptyString(mediaItem["image"])
        let uri = nonEmptyString(mediaItem["uri"]) ?? nonEmptyString(raw["uri"])
        let isCurrent = forceCurrent || (currentId != nil && currentId == itemId)

        return MusicAssistantQueueItem(
            queueItemId: itemId,
            title: title,
            artist: artist,
            duration: duration,
            imageURL: imageURL,
            uri: uri,
            isCurrent: isCurrent
        )
    }

    private static func extractArtists(from dict: [String: Any]) -> String {
        if let artists = dict["artists"] as? [[String: Any]] {
            let names = artists.compactMap { nonEmptyString($0["name"]) }
            if !names.isEmpty { return names.joined(separator: ", ") }
        }
        if let artist = nonEmptyString(dict["artist"]) {
            return artist
        }
        return ""
    }

    static func parseISODate(_ value: String?) -> Date? {
        guard let value, !value.isEmpty else { return nil }
        if let date = try? Date.ISO8601FormatStyle(includingFractionalSeconds: true).parse(value) {
            return date
        }
        return try? Date.ISO8601FormatStyle(includingFractionalSeconds: false).parse(value)
    }

    private static func nonEmptyString(_ value: Any?) -> String? {
        guard let string = value as? String else { return nil }
        let trimmed = string.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }

    private static func doubleValue(_ value: Any?) -> Double? {
        if let number = value as? Double { return number }
        if let number = value as? Int { return Double(number) }
        if let string = value as? String { return Double(string) }
        return nil
    }
}
