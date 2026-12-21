import Foundation

enum YouTubeMusicLikeStatus: String, Codable, Equatable, Sendable {
    case liked
    case disliked
    case neutral
}

struct YouTubeMusicQueueItem: Identifiable, Equatable, Sendable {
    let index: Int
    let title: String
    let artist: String
    let duration: String?
    let isSelected: Bool

    var id: String { "\(index)|\(title)|\(artist)" }
}

struct YouTubeMusicTabSnapshot: Equatable, Sendable {
    let title: String?
    let artist: String?
    let isPlaying: Bool
    let likeStatus: YouTubeMusicLikeStatus
    let queue: [YouTubeMusicQueueItem]
    let queueTruncated: Bool
}

enum YouTubeMusicSafariState: Equatable, Sendable {
    case idle
    case loading
    case safariNotRunning
    case tabNotOpen
    case automationPermissionRequired
    case javaScriptFromAppleEventsDisabled
    case loaded(YouTubeMusicTabSnapshot)
    case failed(String)
}

enum YouTubeMusicSafariAction: Equatable, Sendable {
    case togglePlayPause
    case ensurePlaying
    case nextTrack
    case previousTrack
    case toggleLike
    case playQueueItem(index: Int)
}

enum YouTubeMusicSafariActionResult: Equatable, Sendable {
    case performed
    case tabNotOpen
    case automationPermissionRequired
    case javaScriptFromAppleEventsDisabled
    case failed(String)
}

enum YouTubeMusicURLBuilder {
    static let homeURL = URL(string: "https://music.youtube.com")!

    static func url(forSearchQuery rawQuery: String?) -> URL {
        guard let trimmed = rawQuery?.trimmingCharacters(in: .whitespacesAndNewlines),
              !trimmed.isEmpty else {
            return homeURL
        }
        var components = URLComponents(url: homeURL, resolvingAgainstBaseURL: false)
        components?.path = "/search"
        components?.queryItems = [URLQueryItem(name: "q", value: trimmed)]
        return components?.url ?? homeURL
    }
}

enum YouTubeMusicPayloadParser {
    private struct RawPayload: Decodable {
        let title: String?
        let artist: String?
        let isPlaying: Bool?
        let likeStatus: String?
        let queue: [RawQueueItem]?
        let truncated: Bool?
    }

    private struct RawQueueItem: Decodable {
        let index: Int
        let title: String
        let artist: String?
        let duration: String?
        let selected: Bool?
    }

    static func parse(_ jsonString: String, maxQueueItems: Int = 40) -> YouTubeMusicTabSnapshot? {
        guard let data = jsonString.trimmingCharacters(in: .whitespacesAndNewlines).data(using: .utf8),
              let raw = try? JSONDecoder().decode(RawPayload.self, from: data) else {
            return nil
        }

        let cleanTitle = normalized(raw.title)
        let cleanArtist = normalized(raw.artist)
        let likeStatus: YouTubeMusicLikeStatus
        switch raw.likeStatus?.uppercased() {
        case "LIKE", "LIKED":
            likeStatus = .liked
        case "DISLIKE", "DISLIKED":
            likeStatus = .disliked
        default:
            likeStatus = .neutral
        }

        let rawQueue = raw.queue ?? []
        let limitedQueue = rawQueue.prefix(maxQueueItems).compactMap { item -> YouTubeMusicQueueItem? in
            guard item.index >= 0, let title = normalized(item.title) else { return nil }
            return YouTubeMusicQueueItem(
                index: item.index,
                title: title,
                artist: normalized(item.artist) ?? "",
                duration: normalized(item.duration),
                isSelected: item.selected ?? false
            )
        }

        let truncated = (raw.truncated ?? false) || rawQueue.count > maxQueueItems
        return YouTubeMusicTabSnapshot(
            title: cleanTitle,
            artist: cleanArtist,
            isPlaying: raw.isPlaying ?? false,
            likeStatus: likeStatus,
            queue: limitedQueue,
            queueTruncated: truncated
        )
    }

    private static func normalized(_ value: String?) -> String? {
        guard let trimmed = value?.trimmingCharacters(in: .whitespacesAndNewlines),
              !trimmed.isEmpty else {
            return nil
        }
        return trimmed
    }
}

enum YouTubeMusicSafariErrorClassifier {
    static func classify(status: Int32, stdout: String, stderr: String) -> YouTubeMusicSafariState {
        let combined = "\(stdout)\n\(stderr)"
        let lower = combined.lowercased()

        if stdout.trimmingCharacters(in: .whitespacesAndNewlines) == "NO_TAB" {
            return .tabNotOpen
        }
        if lower.contains("-1743")
            || lower.contains("not authorized to send apple events")
            || lower.contains("не разрешено отправлять события apple") {
            return .automationPermissionRequired
        }
        if lower.contains("allow javascript from apple events")
            || lower.contains("разрешить javascript из событий apple")
            || lower.contains("you must enable the 'allow javascript from apple events'")
            || lower.contains("javascript from apple events") {
            return .javaScriptFromAppleEventsDisabled
        }
        if lower.contains("application isn’t running")
            || lower.contains("application isn't running")
            || lower.contains("-600") {
            return .safariNotRunning
        }
        let message = stderr.trimmingCharacters(in: .whitespacesAndNewlines)
        if !message.isEmpty {
            return .failed(message)
        }
        return .failed("Safari вернул ошибку (\(status)).")
    }
}
