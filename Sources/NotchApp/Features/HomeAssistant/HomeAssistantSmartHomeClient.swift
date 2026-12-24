import Foundation

enum HomeAssistantSmartHomeStreamEvent: Sendable {
    case connected(
        entities: [HomeAssistantEntity],
        areas: [HomeAssistantArea],
        registryMap: [String: HomeAssistantEntityRegistryInfo]
    )
    case entityUpdated(HomeAssistantEntity)
    case entityRemoved(entityId: String)
}

protocol HomeAssistantSmartHomeClientProtocol: Sendable {
    func fetchStates(baseURL: URL, token: String) async throws -> [HomeAssistantEntity]
    func callService(
        baseURL: URL,
        token: String,
        domain: String,
        service: String,
        body: Data
    ) async throws
    func openEventStream(
        baseURL: URL,
        token: String
    ) -> AsyncThrowingStream<HomeAssistantSmartHomeStreamEvent, Error>
}

final class HomeAssistantSmartHomeClient: HomeAssistantSmartHomeClientProtocol, @unchecked Sendable {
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

    func fetchStates(baseURL: URL, token: String) async throws -> [HomeAssistantEntity] {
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
            .compactMap { HomeAssistantEntityParser.parseEntity(from: $0) }
            .sorted { $0.friendlyName.localizedCaseInsensitiveCompare($1.friendlyName) == .orderedAscending }
    }

    func callService(
        baseURL: URL,
        token: String,
        domain: String,
        service: String,
        body: Data
    ) async throws {
        let url = baseURL.appendingPathComponent("api/services/\(domain)/\(service)")
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = body

        let (data, response) = try await performRequest(request)
        try validateHTTPResponse(response, data: data)
    }

    func openEventStream(
        baseURL: URL,
        token: String
    ) -> AsyncThrowingStream<HomeAssistantSmartHomeStreamEvent, Error> {
        AsyncThrowingStream { continuation in
            let task = Task { [webSocketSession] in
                guard let wsURL = HomeAssistantClient.webSocketURL(from: baseURL) else {
                    continuation.finish(throwing: HomeAssistantClientError.invalidURL)
                    return
                }
                let wsTask = webSocketSession.webSocketTask(with: wsURL)
                wsTask.maximumMessageSize = 16 * 1024 * 1024
                wsTask.resume()

                let pingTask = Task {
                    while !Task.isCancelled {
                        try? await Task.sleep(for: .seconds(25))
                        guard !Task.isCancelled else { break }
                        do {
                            try await Self.sendJSON(
                                ["id": Int.random(in: 10_000...999_999), "type": "ping"],
                                on: wsTask
                            )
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
                    var rawStates: [[String: Any]]?
                    var rawAreas: [[String: Any]] = []
                    var rawEntities: [[String: Any]] = []
                    var rawDevices: [[String: Any]] = []
                    var receivedAreas = false
                    var receivedEntities = false
                    var receivedDevices = false
                    var emittedConnected = false
                    var registryMap: [String: HomeAssistantEntityRegistryInfo] = [:]

                    func emitConnectedIfReady(force: Bool = false) {
                        guard !emittedConnected, let states = rawStates else { return }
                        guard force || (receivedAreas && receivedEntities && receivedDevices) else { return }
                        emittedConnected = true
                        let areas = HomeAssistantEntityParser.parseAreas(from: rawAreas)
                        registryMap = HomeAssistantEntityParser.buildEntityRegistryMap(
                            entityRegistry: rawEntities,
                            deviceRegistry: rawDevices
                        )
                        let entities = states
                            .compactMap { item -> HomeAssistantEntity? in
                                let id = item["entity_id"] as? String
                                let info = id.flatMap { registryMap[$0] }
                                return HomeAssistantEntityParser.parseEntity(
                                    from: item,
                                    areaId: info?.areaId,
                                    deviceId: info?.deviceId,
                                    deviceModel: info?.deviceModel,
                                    isAuxiliary: info?.isAuxiliary ?? false
                                )
                            }
                            .sorted {
                                $0.friendlyName.localizedCaseInsensitiveCompare($1.friendlyName) == .orderedAscending
                            }
                        continuation.yield(.connected(
                            entities: entities,
                            areas: areas,
                            registryMap: registryMap
                        ))
                    }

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
                            try await Self.sendJSON(["id": 3, "type": "config/area_registry/list"], on: wsTask)
                            try await Self.sendJSON(["id": 4, "type": "config/entity_registry/list"], on: wsTask)
                            try await Self.sendJSON(["id": 5, "type": "config/device_registry/list"], on: wsTask)

                        case "result":
                            let id = json["id"] as? Int
                            switch id {
                            case 1:
                                rawStates = json["result"] as? [[String: Any]] ?? []
                            case 3:
                                receivedAreas = true
                                rawAreas = json["result"] as? [[String: Any]] ?? []
                            case 4:
                                receivedEntities = true
                                rawEntities = json["result"] as? [[String: Any]] ?? []
                            case 5:
                                receivedDevices = true
                                rawDevices = json["result"] as? [[String: Any]] ?? []
                            default:
                                break
                            }
                            emitConnectedIfReady()

                        case "event":
                            emitConnectedIfReady(force: true)
                            guard let event = json["event"] as? [String: Any],
                                  let data = event["data"] as? [String: Any],
                                  let entityId = data["entity_id"] as? String,
                                  let dotIndex = entityId.firstIndex(of: "."),
                                  HomeAssistantDomain(rawValue: String(entityId[..<dotIndex])) != nil else {
                                continue
                            }
                            if let newState = data["new_state"] as? [String: Any],
                               let entity = HomeAssistantEntityParser.parseEntity(
                                   from: newState,
                                   areaId: registryMap[entityId]?.areaId,
                                   deviceId: registryMap[entityId]?.deviceId,
                                   deviceModel: registryMap[entityId]?.deviceModel,
                                   isAuxiliary: registryMap[entityId]?.isAuxiliary ?? false
                               ) {
                                continuation.yield(.entityUpdated(entity))
                            } else {
                                continuation.yield(.entityRemoved(entityId: entityId))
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
