import Foundation
import XCTest
@testable import NotchApp

private final class InMemorySmartHomeCredentialStore: HomeAssistantCredentialStoring {
    var token: String?
    func loadToken() throws -> String? { token }
    func saveToken(_ token: String) throws { self.token = token }
    func deleteToken() throws { self.token = nil }
}

private final class FakeSmartHomeClient: HomeAssistantSmartHomeClientProtocol, @unchecked Sendable {
    struct ServiceCall: Equatable {
        let domain: String
        let service: String
        let payload: [String: String]
    }

    private let lock = NSLock()
    var statesToReturn: [HomeAssistantEntity] = []
    var areasToReturn: [HomeAssistantArea] = []
    var registryMapToReturn: [String: HomeAssistantEntityRegistryInfo] = [:]
    var fetchError: Error?
    var serviceCalls: [ServiceCall] = []
    private var streamContinuation: AsyncThrowingStream<HomeAssistantSmartHomeStreamEvent, Error>.Continuation?

    func fetchStates(baseURL: URL, token: String) async throws -> [HomeAssistantEntity] {
        if let fetchError { throw fetchError }
        return statesToReturn
    }

    func callService(
        baseURL: URL,
        token: String,
        domain: String,
        service: String,
        body: Data
    ) async throws {
        let json = (try? JSONSerialization.jsonObject(with: body) as? [String: Any]) ?? [:]
        var stringified: [String: String] = [:]
        for (k, v) in json {
            stringified[k] = "\(v)"
        }
        lock.withLock {
            serviceCalls.append(ServiceCall(domain: domain, service: service, payload: stringified))
        }
    }

    func openEventStream(
        baseURL: URL,
        token: String
    ) -> AsyncThrowingStream<HomeAssistantSmartHomeStreamEvent, Error> {
        let entities = statesToReturn
        let areas = areasToReturn
        let registryMap = registryMapToReturn
        return AsyncThrowingStream { continuation in
            self.lock.withLock {
                self.streamContinuation = continuation
            }
            continuation.yield(.connected(entities: entities, areas: areas, registryMap: registryMap))
        }
    }

    func pushEvent(_ event: HomeAssistantSmartHomeStreamEvent) {
        let cont = lock.withLock { streamContinuation }
        cont?.yield(event)
    }

    func recordedCalls() -> [ServiceCall] {
        lock.withLock { serviceCalls }
    }
}

final class HomeAssistantSmartHomeTests: XCTestCase {
    func testParserParsesSupportedDomainsAndAttributes() {
        let lightRaw: [String: Any] = [
            "entity_id": "light.living_room",
            "state": "on",
            "attributes": [
                "friendly_name": "Люстра",
                "brightness": 128,
                "supported_color_modes": ["brightness"]
            ]
        ]
        let light = HomeAssistantEntityParser.parseEntity(from: lightRaw, areaId: "living")
        XCTAssertEqual(light?.domain, .light)
        XCTAssertEqual(light?.friendlyName, "Люстра")
        XCTAssertEqual(light?.isActive, true)
        XCTAssertEqual(light?.supportsBrightness, true)
        XCTAssertEqual(light?.brightnessPercent, 50)
        XCTAssertEqual(light?.formattedState, "50%")
        XCTAssertEqual(light?.areaId, "living")

        let coverRaw: [String: Any] = [
            "entity_id": "cover.bedroom_curtain",
            "state": "open",
            "attributes": [
                "friendly_name": "Шторы",
                "device_class": "curtain",
                "current_position": 75
            ]
        ]
        let cover = HomeAssistantEntityParser.parseEntity(from: coverRaw)
        XCTAssertEqual(cover?.domain, .cover)
        XCTAssertEqual(cover?.supportsPosition, true)
        XCTAssertEqual(cover?.formattedState, "Открыто 75%")

        let sensorRaw: [String: Any] = [
            "entity_id": "sensor.room_temp",
            "state": "23.4",
            "attributes": [
                "friendly_name": "Температура",
                "device_class": "temperature",
                "unit_of_measurement": "°C"
            ]
        ]
        let sensor = HomeAssistantEntityParser.parseEntity(from: sensorRaw)
        XCTAssertEqual(sensor?.domain, .sensor)
        XCTAssertEqual(sensor?.formattedState, "23.4 °C")
        XCTAssertEqual(sensor?.symbolName, "thermometer.medium")

        let unsupportedRaw: [String: Any] = [
            "entity_id": "media_player.yandex",
            "state": "playing",
            "attributes": ["friendly_name": "Станция", "device_class": "speaker"]
        ]
        XCTAssertNil(HomeAssistantEntityParser.parseEntity(from: unsupportedRaw))

        let tvRaw: [String: Any] = [
            "entity_id": "media_player.odyssey",
            "state": "on",
            "attributes": [
                "friendly_name": "49&quot; Odyssey OLED G9 (LS49CG954SIXCI)",
                "device_class": "tv"
            ]
        ]
        let tv = HomeAssistantEntityParser.parseEntity(from: tvRaw, areaId: "living")
        XCTAssertEqual(tv?.domain, .tv)
        XCTAssertEqual(tv?.friendlyName, "49\" Odyssey OLED G9")
        XCTAssertEqual(tv?.isActive, true)

        let kettleRaw: [String: Any] = [
            "entity_id": "water_heater.kukhnia_chainik",
            "state": "off",
            "attributes": [
                "friendly_name": "Чайник",
                "current_temperature": 27,
                "temperature_unit": "°C"
            ]
        ]
        let kettle = HomeAssistantEntityParser.parseEntity(from: kettleRaw, areaId: "kitchen")
        XCTAssertEqual(kettle?.domain, .waterHeater)
        XCTAssertEqual(kettle?.formattedState, "Выкл. · 27 °C")
        XCTAssertEqual(kettle?.isPrimaryHomeDevice, true)

        let humidifierRaw: [String: Any] = [
            "entity_id": "humidifier.zhimi",
            "state": "on",
            "attributes": [
                "friendly_name": "Увлажнитель  humidifier",
                "current_humidity": 67
            ]
        ]
        let humidifier = HomeAssistantEntityParser.parseEntity(from: humidifierRaw, areaId: "living")
        XCTAssertEqual(humidifier?.domain, .humidifier)
        XCTAssertEqual(humidifier?.friendlyName, "Увлажнитель")
        XCTAssertEqual(humidifier?.formattedState, "Вкл. · 67%")
        XCTAssertEqual(humidifier?.isPrimaryHomeDevice, true)

        let yandexLightRaw: [String: Any] = [
            "entity_id": "light.yndx_00532_1",
            "state": "off",
            "attributes": ["friendly_name": "YNDX-00532 Свет кухня"]
        ]
        let yandexLight = HomeAssistantEntityParser.parseEntity(
            from: yandexLightRaw,
            areaId: "kitchen",
            deviceModel: "YNDX-00532"
        )
        XCTAssertEqual(yandexLight?.friendlyName, "Свет кухня")
    }

    func testBuildEntityAreaMapResolvesDirectAndDeviceAreas() {
        let entityRegistry: [[String: Any]] = [
            ["entity_id": "light.direct", "area_id": "kitchen"],
            ["entity_id": "switch.via_device", "device_id": "dev-1"],
            ["entity_id": "sensor.no_area", "device_id": "dev-2", "entity_category": "diagnostic"],
            ["entity_id": "light.hidden_led", "area_id": "kitchen", "hidden_by": "user"]
        ]
        let deviceRegistry: [[String: Any]] = [
            ["id": "dev-1", "area_id": "bedroom"],
            ["id": "dev-2"]
        ]

        let infoMap = HomeAssistantEntityParser.buildEntityRegistryMap(
            entityRegistry: entityRegistry,
            deviceRegistry: deviceRegistry
        )
        XCTAssertEqual(infoMap["light.direct"]?.areaId, "kitchen")
        XCTAssertEqual(infoMap["light.direct"]?.isAuxiliary, false)
        XCTAssertEqual(infoMap["switch.via_device"]?.areaId, "bedroom")
        XCTAssertNil(infoMap["sensor.no_area"]?.areaId)
        XCTAssertEqual(infoMap["sensor.no_area"]?.isAuxiliary, true)
        XCTAssertEqual(infoMap["light.hidden_led"]?.isAuxiliary, true)
    }

    @MainActor
    func testStoreConnectFavoritesOrderingAndServiceCalls() async {
        let suiteName = "HomeAssistantSmartHomeTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let client = FakeSmartHomeClient()
        let credStore = InMemorySmartHomeCredentialStore()

        let light = HomeAssistantEntity(
            entityId: "light.desk",
            domain: .light,
            friendlyName: "Лампа",
            state: "on",
            areaId: "office",
            deviceClass: nil,
            unitOfMeasurement: nil,
            brightness: 255,
            supportsBrightness: true,
            currentPosition: nil,
            supportsPosition: false,
            percentage: nil,
            supportsPercentage: false,
            lastUpdated: nil
        )
        let fan = HomeAssistantEntity(
            entityId: "fan.office",
            domain: .fan,
            friendlyName: "Вентилятор",
            state: "off",
            areaId: "office",
            deviceClass: nil,
            unitOfMeasurement: nil,
            brightness: nil,
            supportsBrightness: false,
            currentPosition: nil,
            supportsPosition: false,
            percentage: 0,
            supportsPercentage: true,
            lastUpdated: nil
        )
        client.statesToReturn = [light, fan]
        client.areasToReturn = [HomeAssistantArea(areaId: "office", name: "Кабинет")]
        client.registryMapToReturn = [
            "light.desk": HomeAssistantEntityRegistryInfo(areaId: "office", entityCategory: nil, isHidden: false, isDisabled: false),
            "fan.office": HomeAssistantEntityRegistryInfo(areaId: "office", entityCategory: nil, isHidden: false, isDisabled: false)
        ]

        let store = HomeAssistantStore(client: client, credentialStore: credStore, defaults: defaults)
        let result = await store.connect(rawURL: "http://ha.local:8123/", token: "secret-token")

        if case .failure(let error) = result {
            XCTFail("Expected connect success, got \(error)")
        }
        XCTAssertTrue(store.isConfigured)
        XCTAssertEqual(store.baseURLString, "http://ha.local:8123")
        XCTAssertEqual(credStore.token, "secret-token")
        XCTAssertEqual(store.entities.count, 2)

        store.toggleFavorite("light.desk")
        store.toggleFavorite("fan.office")
        XCTAssertEqual(store.favoriteEntities.map(\.entityId), ["light.desk", "fan.office"])

        store.moveFavorite("fan.office", by: -1)
        XCTAssertEqual(store.favoriteEntities.map(\.entityId), ["fan.office", "light.desk"])

        store.toggleEntity(light)
        store.setLightBrightness(light, percent: 60)
        store.setFanPercentage(fan, percentage: 75)

        try? await Task.sleep(for: .milliseconds(50))

        let calls = client.recordedCalls()
        XCTAssertEqual(calls.count, 3)
        XCTAssertTrue(calls.contains(FakeSmartHomeClient.ServiceCall(
            domain: "light",
            service: "toggle",
            payload: ["entity_id": "light.desk"]
        )))
        XCTAssertTrue(calls.contains(FakeSmartHomeClient.ServiceCall(
            domain: "light",
            service: "turn_on",
            payload: ["entity_id": "light.desk", "brightness_pct": "60"]
        )))
        XCTAssertTrue(calls.contains(FakeSmartHomeClient.ServiceCall(
            domain: "fan",
            service: "set_percentage",
            payload: ["entity_id": "fan.office", "percentage": "75"]
        )))
    }
}
