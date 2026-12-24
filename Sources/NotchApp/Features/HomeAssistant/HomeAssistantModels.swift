import Foundation

enum HomeAssistantDomain: String, CaseIterable, Identifiable, Sendable, Hashable {
    case light
    case humidifier
    case waterHeater = "water_heater"
    case climate
    case fan
    case tv = "media_player"
    case `switch`
    case inputBoolean = "input_boolean"
    case cover
    case lock
    case sensor
    case binarySensor = "binary_sensor"

    var id: String { rawValue }

    var title: String {
        switch self {
        case .light: "Свет"
        case .humidifier: "Увлажнитель"
        case .waterHeater: "Нагрев"
        case .climate: "Климат"
        case .fan: "Вентиляторы"
        case .tv: "ТВ и экраны"
        case .switch: "Переключатели"
        case .inputBoolean: "Триггеры"
        case .cover: "Шторы"
        case .lock: "Замки"
        case .sensor: "Сенсоры"
        case .binarySensor: "Датчики"
        }
    }

    var filterGroup: HomeAssistantDomainGroup {
        switch self {
        case .light: .lights
        case .humidifier, .waterHeater, .climate, .fan: .climate
        case .tv, .switch, .inputBoolean, .cover, .lock: .appliances
        case .sensor, .binarySensor: .sensors
        }
    }

    var isControllable: Bool {
        switch self {
        case .sensor, .binarySensor: false
        default: true
        }
    }

    var sortRank: Int {
        switch self {
        case .light: 0
        case .waterHeater: 1
        case .humidifier: 2
        case .climate: 3
        case .tv: 4
        case .cover: 5
        case .fan: 6
        case .lock: 7
        case .switch: 8
        case .inputBoolean: 9
        case .sensor: 10
        case .binarySensor: 11
        }
    }
}

enum HomeAssistantDomainGroup: String, CaseIterable, Identifiable, Sendable, Hashable {
    case lights
    case climate
    case appliances
    case sensors

    var id: String { rawValue }

    var title: String {
        switch self {
        case .lights: "Свет"
        case .climate: "Климат"
        case .appliances: "Техника"
        case .sensors: "Сенсоры"
        }
    }

    var iconName: String {
        switch self {
        case .lights: "lightbulb.fill"
        case .climate: "humidity.fill"
        case .appliances: "powerplug.fill"
        case .sensors: "thermometer.medium"
        }
    }
}

struct HomeAssistantArea: Identifiable, Equatable, Sendable, Hashable {
    let areaId: String
    let name: String

    var id: String { areaId }
}

struct HomeAssistantEntityRegistryInfo: Equatable, Sendable {
    let areaId: String?
    let deviceId: String?
    let deviceModel: String?
    let entityCategory: String?
    let isHidden: Bool
    let isDisabled: Bool

    init(
        areaId: String? = nil,
        deviceId: String? = nil,
        deviceModel: String? = nil,
        entityCategory: String? = nil,
        isHidden: Bool = false,
        isDisabled: Bool = false
    ) {
        self.areaId = areaId
        self.deviceId = deviceId
        self.deviceModel = deviceModel
        self.entityCategory = entityCategory
        self.isHidden = isHidden
        self.isDisabled = isDisabled
    }

    var isAuxiliary: Bool {
        isHidden || isDisabled || entityCategory == "config" || entityCategory == "diagnostic"
    }
}

struct HomeAssistantEntity: Identifiable, Equatable, Sendable {
    let entityId: String
    let domain: HomeAssistantDomain
    let friendlyName: String
    let state: String
    var areaId: String?
    var deviceId: String? = nil
    var isAuxiliary: Bool = false
    let deviceClass: String?
    let unitOfMeasurement: String?
    let brightness: Int?
    let supportsBrightness: Bool
    let currentPosition: Int?
    let supportsPosition: Bool
    let percentage: Int?
    let supportsPercentage: Bool
    let currentTemperature: Double?
    let targetTemperature: Double?
    let currentHumidity: Int?
    let lastUpdated: Date?

    init(
        entityId: String,
        domain: HomeAssistantDomain,
        friendlyName: String,
        state: String,
        areaId: String?,
        deviceId: String? = nil,
        isAuxiliary: Bool = false,
        deviceClass: String?,
        unitOfMeasurement: String?,
        brightness: Int?,
        supportsBrightness: Bool,
        currentPosition: Int?,
        supportsPosition: Bool,
        percentage: Int?,
        supportsPercentage: Bool,
        currentTemperature: Double? = nil,
        targetTemperature: Double? = nil,
        currentHumidity: Int? = nil,
        lastUpdated: Date?
    ) {
        self.entityId = entityId
        self.domain = domain
        self.friendlyName = friendlyName
        self.state = state
        self.areaId = areaId
        self.deviceId = deviceId
        self.isAuxiliary = isAuxiliary
        self.deviceClass = deviceClass
        self.unitOfMeasurement = unitOfMeasurement
        self.brightness = brightness
        self.supportsBrightness = supportsBrightness
        self.currentPosition = currentPosition
        self.supportsPosition = supportsPosition
        self.percentage = percentage
        self.supportsPercentage = supportsPercentage
        self.currentTemperature = currentTemperature
        self.targetTemperature = targetTemperature
        self.currentHumidity = currentHumidity
        self.lastUpdated = lastUpdated
    }

    var id: String { entityId }

    var isUnavailable: Bool {
        let lower = state.lowercased()
        return lower == "unavailable" || lower == "unknown"
    }

    var isServiceEntity: Bool {
        let idLower = entityId.lowercased()
        let nameLower = friendlyName.lowercased()
        return idLower.contains("adguard")
            || nameLower.contains("adguard")
            || idLower.contains("backup_")
            || nameLower.hasPrefix("backup ")
            || idLower.contains("zigbee")
    }

    var isPrimaryHomeDevice: Bool {
        guard !isUnavailable, !isAuxiliary, !isServiceEntity else { return false }
        switch domain {
        case .light, .humidifier, .waterHeater, .climate, .tv, .cover, .fan:
            return true
        case .switch, .inputBoolean:
            return areaId != nil || entityId.lowercased().hasSuffix("_power")
        case .lock:
            return areaId != nil
        case .sensor:
            let keyClasses: Set<String> = ["temperature", "humidity", "power", "battery"]
            if let dc = deviceClass, keyClasses.contains(dc) {
                return !entityId.lowercased().contains("soc_temperature")
            }
            return entityId.lowercased().contains("water_level")
        case .binarySensor:
            return areaId != nil && deviceClass != nil
        }
    }

    var isActive: Bool {
        let lower = state.lowercased()
        switch domain {
        case .light, .switch, .inputBoolean, .fan, .binarySensor, .humidifier:
            return lower == "on"
        case .waterHeater, .climate:
            return lower != "off" && !isUnavailable
        case .tv:
            return lower != "off" && lower != "standby" && !isUnavailable
        case .cover:
            return lower == "open" || lower == "opening"
        case .lock:
            return lower == "locked"
        case .sensor:
            return false
        }
    }

    var brightnessPercent: Int {
        guard let brightness else { return isActive ? 100 : 0 }
        return max(0, min(100, Int((Double(brightness) / 255.0 * 100.0).rounded())))
    }

    var formattedState: String {
        if isUnavailable { return "Недоступно" }
        switch domain {
        case .light:
            if isActive {
                return supportsBrightness && brightness != nil ? "\(brightnessPercent)%" : "Вкл."
            }
            return "Выкл."
        case .switch, .inputBoolean, .tv:
            return isActive ? "Вкл." : "Выкл."
        case .humidifier:
            let base = isActive ? "Вкл." : "Выкл."
            if let humidity = currentHumidity { return "\(base) · \(humidity)%" }
            return base
        case .waterHeater, .climate:
            let base = isActive ? "Вкл." : "Выкл."
            if let temp = currentTemperature {
                let unit = unitOfMeasurement ?? "°C"
                let formatted = temp.truncatingRemainder(dividingBy: 1) == 0
                    ? "\(Int(temp))"
                    : String(format: "%.1f", temp)
                return "\(base) · \(formatted) \(unit)"
            }
            return base
        case .lock:
            return isActive ? "Закрыт" : "Открыт"
        case .fan:
            if isActive {
                return percentage.map { "\($0)%" } ?? "Вкл."
            }
            return "Выкл."
        case .cover:
            switch state.lowercased() {
            case "open":
                if let pos = currentPosition, pos < 100 { return "Открыто \(pos)%" }
                return "Открыто"
            case "closed": return "Закрыто"
            case "opening": return "Открывается…"
            case "closing": return "Закрывается…"
            default: return state
            }
        case .binarySensor:
            return Self.localizedBinarySensorState(isOn: isActive, deviceClass: deviceClass)
        case .sensor:
            if let num = Double(state), state.contains("."), state.count > 6 {
                let rounded = String(format: "%.1f", num)
                return unitOfMeasurement.map { "\(rounded) \($0)" } ?? rounded
            }
            if let unit = unitOfMeasurement, !unit.isEmpty {
                return "\(state) \(unit)"
            }
            return state
        }
    }

    var symbolName: String {
        switch domain {
        case .light:
            return isActive ? "lightbulb.fill" : "lightbulb"
        case .humidifier:
            return "humidity.fill"
        case .waterHeater:
            return entityId.lowercased().contains("chainik") || friendlyName.localizedCaseInsensitiveContains("чайник")
                ? "cup.and.saucer.fill"
                : "flame.fill"
        case .climate:
            return "thermometer.medium"
        case .tv:
            return "tv.fill"
        case .lock:
            return isActive ? "lock.fill" : "lock.open.fill"
        case .switch:
            let lower = friendlyName.lowercased()
            if lower.contains("дверь") || lower.contains("door") {
                return isActive ? "door.left.hand.open" : "door.left.hand.closed"
            }
            if lower.contains("посудомойк") {
                return "dishwasher.fill"
            }
            if deviceClass == "outlet" {
                return isActive ? "poweroutlet.type.f.fill" : "poweroutlet.type.f"
            }
            return isActive ? "power.circle.fill" : "power.circle"
        case .inputBoolean:
            return isActive ? "checkmark.circle.fill" : "circle"
        case .cover:
            switch deviceClass {
            case "garage": return isActive ? "door.garage.open" : "door.garage.closed"
            case "curtain": return isActive ? "curtains.open" : "curtains.closed"
            case "window": return isActive ? "window.casement" : "window.casement.closed"
            default: return isActive ? "blinds.vertical.open" : "blinds.vertical.closed"
            }
        case .fan:
            return isActive ? "fan.fill" : "fan"
        case .sensor:
            if entityId.lowercased().contains("water_level") { return "drop.fill" }
            switch deviceClass {
            case "temperature": return "thermometer.medium"
            case "humidity": return "humidity.fill"
            case "power": return "bolt.fill"
            case "energy": return "bolt.circle"
            case "battery": return "battery.75percent"
            case "illuminance": return "sun.max.fill"
            case "pressure", "atmospheric_pressure": return "gauge.medium"
            case "carbon_dioxide", "pm25", "pm10", "aqi": return "aqi.medium"
            default: return "sensor"
            }
        case .binarySensor:
            switch deviceClass {
            case "door": return isActive ? "door.left.hand.open" : "door.left.hand.closed"
            case "window": return isActive ? "window.casement" : "window.casement.closed"
            case "motion", "occupancy", "presence": return isActive ? "figure.walk.motion" : "figure.stand"
            case "moisture": return isActive ? "drop.fill" : "drop"
            case "smoke", "gas", "co": return isActive ? "flame.fill" : "shield.checkered"
            case "lock": return isActive ? "lock.open.fill" : "lock.fill"
            case "plug", "power": return isActive ? "bolt.fill" : "bolt.slash"
            default: return isActive ? "circle.inset.filled" : "circle"
            }
        }
    }

    private static func localizedBinarySensorState(isOn: Bool, deviceClass: String?) -> String {
        switch deviceClass {
        case "door", "window", "opening", "garage_door": return isOn ? "Открыто" : "Закрыто"
        case "motion", "occupancy", "presence": return isOn ? "Обнаружено" : "Нет"
        case "moisture": return isOn ? "Протечка!" : "Сухо"
        case "smoke", "gas", "co": return isOn ? "Тревога!" : "Норма"
        case "lock": return isOn ? "Открыт" : "Закрыт"
        case "connectivity": return isOn ? "Подключено" : "Нет связи"
        default: return isOn ? "Активен" : "Норма"
        }
    }
}

enum HomeAssistantEntityParser {
    private static func parseISODate(_ raw: String) -> Date? {
        if let date = try? Date.ISO8601FormatStyle(includingFractionalSeconds: true).parse(raw) {
            return date
        }
        return try? Date.ISO8601FormatStyle(includingFractionalSeconds: false).parse(raw)
    }

    static func parseEntity(
        from raw: [String: Any],
        areaId: String? = nil,
        deviceId: String? = nil,
        deviceModel: String? = nil,
        isAuxiliary: Bool = false
    ) -> HomeAssistantEntity? {
        guard let entityId = raw["entity_id"] as? String,
              let dotIndex = entityId.firstIndex(of: "."),
              let domain = HomeAssistantDomain(rawValue: String(entityId[..<dotIndex])),
              let state = raw["state"] as? String else {
            return nil
        }

        let attributes = raw["attributes"] as? [String: Any] ?? [:]
        let deviceClass = attributes["device_class"] as? String

        // Only treat TV/monitor media_players as smart-home devices; speakers stay in Music.
        if domain == .tv, deviceClass != "tv" {
            return nil
        }

        let fallbackName = String(entityId[entityId.index(after: dotIndex)...])
            .replacingOccurrences(of: "_", with: " ")
        let rawFriendlyName = (attributes["friendly_name"] as? String)?
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let baseName = (rawFriendlyName?.isEmpty == false) ? rawFriendlyName! : fallbackName
        let resolvedName = cleanDisplayName(baseName, deviceModel: deviceModel, domain: domain)

        let unit = (attributes["unit_of_measurement"] as? String)
            ?? (attributes["temperature_unit"] as? String)

        let brightness = intValue(attributes["brightness"])
        let supportedColorModes = attributes["supported_color_modes"] as? [String] ?? []
        let supportedFeatures = intValue(attributes["supported_features"]) ?? 0
        let supportsBrightness: Bool = {
            guard domain == .light else { return false }
            if brightness != nil { return true }
            let dimmableModes: Set<String> = ["brightness", "color_temp", "hs", "rgb", "rgbw", "rgbww", "xy", "white"]
            if !supportedColorModes.isEmpty {
                return supportedColorModes.contains { dimmableModes.contains($0) }
            }
            return (supportedFeatures & 1) != 0
        }()

        let currentPosition = intValue(attributes["current_position"])
        let supportsPosition: Bool = {
            guard domain == .cover else { return false }
            return currentPosition != nil || (supportedFeatures & 4) != 0
        }()

        let percentage = intValue(attributes["percentage"])
        let supportsPercentage: Bool = {
            guard domain == .fan else { return false }
            return percentage != nil || (supportedFeatures & 1) != 0
        }()

        let currentTemp = doubleValue(attributes["current_temperature"])
        let targetTemp = doubleValue(attributes["temperature"])
        let currentHumidity = intValue(attributes["current_humidity"])
        let lastUpdated: Date? = (raw["last_updated"] as? String).flatMap(parseISODate)
        let heuristicAux = isHeuristicAuxiliary(entityId: entityId, rawName: baseName)

        return HomeAssistantEntity(
            entityId: entityId,
            domain: domain,
            friendlyName: resolvedName,
            state: state,
            areaId: areaId,
            deviceId: deviceId,
            isAuxiliary: isAuxiliary || heuristicAux,
            deviceClass: deviceClass,
            unitOfMeasurement: unit,
            brightness: brightness,
            supportsBrightness: supportsBrightness,
            currentPosition: currentPosition,
            supportsPosition: supportsPosition,
            percentage: percentage,
            supportsPercentage: supportsPercentage,
            currentTemperature: currentTemp,
            targetTemperature: targetTemp,
            currentHumidity: currentHumidity,
            lastUpdated: lastUpdated
        )
    }

    static func cleanDisplayName(
        _ raw: String,
        deviceModel: String?,
        domain: HomeAssistantDomain
    ) -> String {
        var name = raw
            .replacingOccurrences(of: "&quot;", with: "\"")
            .replacingOccurrences(of: "&amp;", with: "&")
            .replacingOccurrences(of: "&#39;", with: "'")
            .replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)

        if let model = deviceModel?.trimmingCharacters(in: .whitespacesAndNewlines),
           !model.isEmpty,
           name.lowercased().hasPrefix(model.lowercased() + " ") {
            let stripped = String(name.dropFirst(model.count)).trimmingCharacters(in: .whitespacesAndNewlines)
            if !stripped.isEmpty {
                name = stripped
            }
        }

        if domain == .humidifier, name.lowercased().hasSuffix(" humidifier") {
            let stripped = String(name.dropLast(" humidifier".count)).trimmingCharacters(in: .whitespacesAndNewlines)
            if !stripped.isEmpty {
                name = stripped
            }
        }

        if domain == .tv, let openParen = name.lastIndex(of: "("), name.hasSuffix(")") {
            let inner = name[name.index(after: openParen)..<name.index(before: name.endIndex)]
            if inner.count >= 6, inner.allSatisfy({ $0.isUppercase || $0.isNumber || $0 == "-" }) {
                let stripped = String(name[..<openParen]).trimmingCharacters(in: .whitespacesAndNewlines)
                if !stripped.isEmpty {
                    name = stripped
                }
            }
        }

        return name
    }

    static func isHeuristicAuxiliary(entityId: String, rawName: String) -> Bool {
        let lowerId = entityId.lowercased()
        let lowerName = rawName.lowercased()
        if lowerName.contains("* other") { return true }
        if lowerId.contains("alarm_p_") || lowerName.contains("alarm alarm") { return true }
        if lowerId.contains("physical_controls_locked") || lowerId.contains("_child_lock") { return true }
        if lowerId.contains("fault_p_") || lowerName.contains("device fault") { return true }
        if lowerId.contains("automatic_air_drying") { return true }
        if lowerId.hasSuffix("_led_ring") || lowerId.hasSuffix("_microphone_mute") { return true }
        if lowerId.hasSuffix("_storage") || lowerId.contains("door_auto_open") { return true }
        if lowerId.hasPrefix("sensor.backup_") || lowerId == "switch.poisk_ustroistv_zigbee" { return true }
        if lowerId.contains("soc_temperature") || lowerId.contains("ambient_light") { return true }
        return false
    }

    static func parseAreas(from rawList: [[String: Any]]) -> [HomeAssistantArea] {
        rawList.compactMap { item in
            guard let areaId = item["area_id"] as? String,
                  let name = item["name"] as? String,
                  !areaId.isEmpty, !name.isEmpty else {
                return nil
            }
            return HomeAssistantArea(areaId: areaId, name: name)
        }
        .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    static func buildEntityRegistryMap(
        entityRegistry: [[String: Any]],
        deviceRegistry: [[String: Any]]
    ) -> [String: HomeAssistantEntityRegistryInfo] {
        var deviceAreaMap: [String: String] = [:]
        var deviceModelMap: [String: String] = [:]
        for device in deviceRegistry {
            guard let deviceId = device["id"] as? String else { continue }
            if let areaId = device["area_id"] as? String, !areaId.isEmpty {
                deviceAreaMap[deviceId] = areaId
            }
            if let model = device["model"] as? String, !model.isEmpty {
                deviceModelMap[deviceId] = model
            }
        }

        var result: [String: HomeAssistantEntityRegistryInfo] = [:]
        for entry in entityRegistry {
            guard let entityId = entry["entity_id"] as? String else { continue }
            let deviceId = entry["device_id"] as? String
            let directArea = (entry["area_id"] as? String).flatMap { $0.isEmpty ? nil : $0 }
            let deviceArea = deviceId.flatMap { deviceAreaMap[$0] }
            let category = entry["entity_category"] as? String
            let hiddenBy = entry["hidden_by"]
            let disabledBy = entry["disabled_by"]
            let isHidden = hiddenBy != nil && !(hiddenBy is NSNull)
            let isDisabled = disabledBy != nil && !(disabledBy is NSNull)

            result[entityId] = HomeAssistantEntityRegistryInfo(
                areaId: directArea ?? deviceArea,
                deviceId: deviceId,
                deviceModel: deviceId.flatMap { deviceModelMap[$0] },
                entityCategory: category,
                isHidden: isHidden,
                isDisabled: isDisabled
            )
        }
        return result
    }

    private static func intValue(_ value: Any?) -> Int? {
        if let intVal = value as? Int { return intVal }
        if let doubleVal = value as? Double { return Int(doubleVal.rounded()) }
        if let number = value as? NSNumber { return number.intValue }
        return nil
    }

    private static func doubleValue(_ value: Any?) -> Double? {
        if let doubleVal = value as? Double { return doubleVal }
        if let intVal = value as? Int { return Double(intVal) }
        if let number = value as? NSNumber { return number.doubleValue }
        return nil
    }
}
