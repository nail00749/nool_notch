import Foundation

enum HomeAssistantClientError: Error, Equatable, LocalizedError {
    case invalidURL
    case missingToken
    case unauthorized
    case httpError(Int, String?)
    case invalidResponse
    case network(String)

    var errorDescription: String? {
        switch self {
        case .invalidURL:
            "Некорректный адрес Home Assistant (укажите http:// или https://)."
        case .missingToken:
            "Введите Long-Lived Access Token из профиля Home Assistant."
        case .unauthorized:
            "Ошибка авторизации Home Assistant — проверьте токен."
        case .httpError(let code, let detail):
            if let detail, !detail.isEmpty {
                "Home Assistant вернул HTTP \(code): \(detail)"
            } else {
                "Home Assistant вернул ошибку HTTP \(code)."
            }
        case .invalidResponse:
            "Некорректный ответ Home Assistant."
        case .network(let message):
            "Сетевая ошибка Home Assistant: \(message)"
        }
    }
}

enum HomeAssistantStreamEvent: Sendable {
    case connected(initialPlayers: [HomeAssistantPlayerState], musicAssistantConfigEntryId: String?)
    case playerUpdated(HomeAssistantPlayerState)
    case playerRemoved(entityId: String)
}

protocol HomeAssistantClientProtocol: Sendable {
    func validateAndFetchPlayers(baseURL: URL, token: String) async throws -> [HomeAssistantPlayerState]
    func callService(
        baseURL: URL,
        token: String,
        domain: String,
        service: String,
        body: Data,
        returnResponse: Bool
    ) async throws -> Data?
    func fetchArtwork(url: URL, token: String, baseURL: URL) async -> Data?
    func openEventStream(baseURL: URL, token: String) -> AsyncThrowingStream<HomeAssistantStreamEvent, Error>
}

final class HomeAssistantClient: HomeAssistantClientProtocol, @unchecked Sendable {
    private let session: URLSession
    private let webSocketSession: URLSession

    init(session: URLSession? = nil) {
        if let session {
            self.session = session
            self.webSocketSession = session
        } else {
            let config = URLSessionConfiguration.default
            config.timeoutIntervalForRequest = 15
            config.timeoutIntervalForResource = 30
            config.waitsForConnectivity = false
            self.session = URLSession(configuration: config)

            let wsConfig = URLSessionConfiguration.default
            wsConfig.timeoutIntervalForRequest = 60
            wsConfig.timeoutIntervalForResource = 0
            wsConfig.waitsForConnectivity = true
            self.webSocketSession = URLSession(configuration: wsConfig)
        }
    }

    static func normalizedBaseURL(from raw: String) -> URL? {
        var trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        if !trimmed.contains("://") {
            trimmed = "http://\(trimmed)"
        }
        while trimmed.hasSuffix("/") {
            trimmed.removeLast()
        }
        guard let url = URL(string: trimmed),
              let scheme = url.scheme?.lowercased(),
              (scheme == "http" || scheme == "https"),
              url.host != nil else {
            return nil
        }
        return url
    }

    static func webSocketURL(from baseURL: URL) -> URL? {
        guard var components = URLComponents(url: baseURL, resolvingAgainstBaseURL: false),
              let scheme = components.scheme?.lowercased() else {
            return nil
        }
        components.scheme = scheme == "https" ? "wss" : "ws"
        let basePath = components.path.hasSuffix("/")
            ? String(components.path.dropLast())
            : components.path
        components.path = "\(basePath)/api/websocket"
        components.query = nil
        components.fragment = nil
        return components.url
    }

    func validateAndFetchPlayers(baseURL: URL, token: String) async throws -> [HomeAssistantPlayerState] {
        let url = baseURL.appendingPathComponent("api/states")
        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Accept")

        let (data, response) = try await performRequest(request)
        try validateHTTPResponse(response, data: data)

        guard let rawArray = try JSONSerialization.jsonObject(with: data) as? [[String: Any]] else {
            throw HomeAssistantClientError.invalidResponse
        }

        return rawArray
            .compactMap(HomeAssistantMediaParser.parsePlayerState(from:))
            .sorted { $0.friendlyName.localizedCaseInsensitiveCompare($1.friendlyName) == .orderedAscending }
    }

    func callService(
        baseURL: URL,
        token: String,
        domain: String,
        service: String,
        body: Data,
        returnResponse: Bool
    ) async throws -> Data? {
        var components = URLComponents(
            url: baseURL.appendingPathComponent("api/services/\(domain)/\(service)"),
            resolvingAgainstBaseURL: false
        )
        if returnResponse {
            components?.queryItems = [URLQueryItem(name: "return_response", value: nil)]
        }
        guard let url = components?.url else {
            throw HomeAssistantClientError.invalidURL
        }

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = body

        let (responseData, response) = try await performRequest(request)
        try validateHTTPResponse(response, data: responseData)

        guard returnResponse, !responseData.isEmpty else { return nil }
        return responseData
    }

    func fetchArtwork(url: URL, token: String, baseURL: URL) async -> Data? {
        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        request.timeoutInterval = 10
        if isSameOrigin(url, as: baseURL) {
            request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        }
        do {
            let (data, response) = try await session.data(for: request)
            guard let http = response as? HTTPURLResponse,
                  (200...299).contains(http.statusCode),
                  !data.isEmpty,
                  data.count <= 8 * 1024 * 1024 else {
                return nil
            }
            return data
        } catch {
            return nil
        }
    }

    func openEventStream(baseURL: URL, token: String) -> AsyncThrowingStream<HomeAssistantStreamEvent, Error> {
        AsyncThrowingStream { continuation in
            let task = Task { [webSocketSession] in
                guard let wsURL = Self.webSocketURL(from: baseURL) else {
                    continuation.finish(throwing: HomeAssistantClientError.invalidURL)
                    return
                }
                let wsTask = webSocketSession.webSocketTask(with: wsURL)
                wsTask.maximumMessageSize = 8 * 1024 * 1024
                wsTask.resume()

                let pingTask = Task {
                    while !Task.isCancelled {
                        try? await Task.sleep(for: .seconds(25))
                        guard !Task.isCancelled else { break }
                        do {
                            try await Self.sendJSON(["id": Int.random(in: 10_000...999_999), "type": "ping"], on: wsTask)
                        } catch {
                            wsTask.cancel(with: .goingAway, reason: nil)
                            break
                        }
                    }
                }

                defer {
                    pingTask.cancel()
                    wsTask.cancel(with: .normalClosure, reason: nil)
                }

                do {
                    var initialPlayers: [HomeAssistantPlayerState]?
                    var maEntryId: String?
                    var receivedConfigEntries = false
                    var emittedConnected = false

                    while !Task.isCancelled {
                        let rawMessage = try await wsTask.receive()
                        guard let json = Self.decodeWebSocketJSON(rawMessage),
                              let type = json["type"] as? String else {
                            continue
                        }

                        switch type {
                        case "auth_required":
                            try await Self.sendJSON(["type": "auth", "access_token": token], on: wsTask)

                        case "auth_invalid":
                            throw HomeAssistantClientError.unauthorized

                        case "auth_ok":
                            try await Self.sendJSON(["id": 1, "type": "get_states"], on: wsTask)
                            try await Self.sendJSON([
                                "id": 2,
                                "type": "subscribe_events",
                                "event_type": "state_changed"
                            ], on: wsTask)
                            try await Self.sendJSON([
                                "id": 3,
                                "type": "config_entries/get",
                                "domain": "music_assistant"
                            ], on: wsTask)

                        case "result":
                            let id = json["id"] as? Int
                            if id == 1, let states = json["result"] as? [[String: Any]] {
                                initialPlayers = states
                                    .compactMap(HomeAssistantMediaParser.parsePlayerState(from:))
                                    .sorted {
                                        $0.friendlyName.localizedCaseInsensitiveCompare($1.friendlyName) == .orderedAscending
                                    }
                            } else if id == 3 {
                                receivedConfigEntries = true
                                if let entries = json["result"] as? [[String: Any]],
                                   let first = entries.first,
                                   let entryId = first["entry_id"] as? String {
                                    maEntryId = entryId
                                }
                            }
                            if !emittedConnected, let players = initialPlayers, receivedConfigEntries {
                                emittedConnected = true
                                continuation.yield(.connected(
                                    initialPlayers: players,
                                    musicAssistantConfigEntryId: maEntryId
                                ))
                            }

                        case "event":
                            if !emittedConnected, let players = initialPlayers {
                                emittedConnected = true
                                continuation.yield(.connected(
                                    initialPlayers: players,
                                    musicAssistantConfigEntryId: maEntryId
                                ))
                            }
                            guard let event = json["event"] as? [String: Any],
                                  let data = event["data"] as? [String: Any],
                                  let entityId = data["entity_id"] as? String,
                                  entityId.hasPrefix("media_player.") else {
                                continue
                            }
                            if let newState = data["new_state"] as? [String: Any],
                               let player = HomeAssistantMediaParser.parsePlayerState(from: newState) {
                                continuation.yield(.playerUpdated(player))
                            } else {
                                continuation.yield(.playerRemoved(entityId: entityId))
                            }

                        default:
                            break
                        }
                    }
                    continuation.finish()
                } catch is CancellationError {
                    continuation.finish()
                } catch {
                    continuation.finish(throwing: error)
                }
            }

            continuation.onTermination = { _ in
                task.cancel()
            }
        }
    }

    private func performRequest(_ request: URLRequest) async throws -> (Data, URLResponse) {
        do {
            return try await session.data(for: request)
        } catch {
            throw HomeAssistantClientError.network(error.localizedDescription)
        }
    }

    private func validateHTTPResponse(_ response: URLResponse, data: Data) throws {
        guard let http = response as? HTTPURLResponse else {
            throw HomeAssistantClientError.invalidResponse
        }
        if http.statusCode == 401 || http.statusCode == 403 {
            throw HomeAssistantClientError.unauthorized
        }
        guard (200...299).contains(http.statusCode) else {
            let detail = String(data: data, encoding: .utf8)?
                .trimmingCharacters(in: .whitespacesAndNewlines)
            throw HomeAssistantClientError.httpError(http.statusCode, detail)
        }
    }

    private func isSameOrigin(_ url: URL, as baseURL: URL) -> Bool {
        url.scheme?.lowercased() == baseURL.scheme?.lowercased()
            && url.host?.lowercased() == baseURL.host?.lowercased()
            && url.port == baseURL.port
    }

    private static func sendJSON(_ object: [String: Any], on wsTask: URLSessionWebSocketTask) async throws {
        let data = try JSONSerialization.data(withJSONObject: object)
        guard let text = String(data: data, encoding: .utf8) else { return }
        try await wsTask.send(.string(text))
    }

    private static func decodeWebSocketJSON(_ message: URLSessionWebSocketTask.Message) -> [String: Any]? {
        let data: Data
        switch message {
        case .string(let text):
            data = Data(text.utf8)
        case .data(let raw):
            data = raw
        @unknown default:
            return nil
        }
        return (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
    }
}
