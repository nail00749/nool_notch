import AppKit
import Foundation

extension HomeAssistantStore {
    func toggleEntity(_ entity: HomeAssistantEntity) {
        guard entity.domain.isControllable, !entity.isUnavailable else { return }
        guard !inFlightEntityIds.contains(entity.entityId) else { return }
        switch entity.domain {
        case .light, .switch, .inputBoolean, .fan, .humidifier:
            performService(
                entityId: entity.entityId,
                domain: entity.domain.rawValue,
                service: "toggle",
                payload: ["entity_id": entity.entityId]
            )
        case .tv:
            performService(
                entityId: entity.entityId,
                domain: "media_player",
                service: "toggle",
                payload: ["entity_id": entity.entityId]
            )
        case .waterHeater:
            let service = entity.isActive ? "turn_off" : "turn_on"
            performService(
                entityId: entity.entityId,
                domain: "water_heater",
                service: service,
                payload: ["entity_id": entity.entityId]
            )
        case .climate:
            let service = entity.isActive ? "turn_off" : "turn_on"
            performService(
                entityId: entity.entityId,
                domain: "climate",
                service: service,
                payload: ["entity_id": entity.entityId]
            )
        case .lock:
            let service = entity.isActive ? "unlock" : "lock"
            performService(
                entityId: entity.entityId,
                domain: "lock",
                service: service,
                payload: ["entity_id": entity.entityId]
            )
        case .cover:
            let service = entity.isActive ? "close_cover" : "open_cover"
            performService(
                entityId: entity.entityId,
                domain: "cover",
                service: service,
                payload: ["entity_id": entity.entityId]
            )
        case .sensor, .binarySensor:
            break
        }
    }

    func setLightBrightness(_ entity: HomeAssistantEntity, percent: Int) {
        guard entity.domain == .light else { return }
        let clamped = max(0, min(100, percent))
        if clamped == 0 {
            performService(
                entityId: entity.entityId,
                domain: "light",
                service: "turn_off",
                payload: ["entity_id": entity.entityId]
            )
        } else {
            performService(
                entityId: entity.entityId,
                domain: "light",
                service: "turn_on",
                payload: [
                    "entity_id": entity.entityId,
                    "brightness_pct": clamped
                ]
            )
        }
    }

    func setCoverPosition(_ entity: HomeAssistantEntity, position: Int) {
        guard entity.domain == .cover else { return }
        let clamped = max(0, min(100, position))
        performService(
            entityId: entity.entityId,
            domain: "cover",
            service: "set_cover_position",
            payload: [
                "entity_id": entity.entityId,
                "position": clamped
            ]
        )
    }

    func openCover(_ entity: HomeAssistantEntity) {
        guard entity.domain == .cover else { return }
        performService(
            entityId: entity.entityId,
            domain: "cover",
            service: "open_cover",
            payload: ["entity_id": entity.entityId]
        )
    }

    func closeCover(_ entity: HomeAssistantEntity) {
        guard entity.domain == .cover else { return }
        performService(
            entityId: entity.entityId,
            domain: "cover",
            service: "close_cover",
            payload: ["entity_id": entity.entityId]
        )
    }

    func stopCover(_ entity: HomeAssistantEntity) {
        guard entity.domain == .cover else { return }
        performService(
            entityId: entity.entityId,
            domain: "cover",
            service: "stop_cover",
            payload: ["entity_id": entity.entityId]
        )
    }

    func setFanPercentage(_ entity: HomeAssistantEntity, percentage: Int) {
        guard entity.domain == .fan else { return }
        let clamped = max(0, min(100, percentage))
        if clamped == 0 {
            performService(
                entityId: entity.entityId,
                domain: "fan",
                service: "turn_off",
                payload: ["entity_id": entity.entityId]
            )
        } else {
            performService(
                entityId: entity.entityId,
                domain: "fan",
                service: "set_percentage",
                payload: [
                    "entity_id": entity.entityId,
                    "percentage": clamped
                ]
            )
        }
    }

    func openDashboard() {
        guard let url = HomeAssistantClient.normalizedBaseURL(from: baseURLString) else { return }
        NSWorkspace.shared.open(url)
    }
}
