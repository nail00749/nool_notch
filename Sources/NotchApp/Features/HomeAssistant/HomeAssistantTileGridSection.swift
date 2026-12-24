import SwiftUI

enum HomeAssistantPanelFilter: Hashable {
    case favorites
    case home
    case group(HomeAssistantDomainGroup)
    case area(String)

    @MainActor
    static func preferredInitialFilter(in store: HomeAssistantStore) -> HomeAssistantPanelFilter? {
        guard !store.entities.isEmpty else { return nil }
        if !store.favoriteEntities.isEmpty {
            return .favorites
        }
        if !store.primaryHomeEntities.isEmpty {
            return .home
        }
        for group in HomeAssistantDomainGroup.allCases where !store.entities(inGroup: group).isEmpty {
            return .group(group)
        }
        if let firstArea = store.areas.first {
            return .area(firstArea.areaId)
        }
        return .favorites
    }

    @MainActor
    func entities(in store: HomeAssistantStore) -> [HomeAssistantEntity] {
        switch self {
        case .favorites: store.favoriteEntities
        case .home: store.primaryHomeEntities
        case .group(let group): store.entities(inGroup: group)
        case .area(let areaId): store.entities(inArea: areaId)
        }
    }
}

struct HomeAssistantFilterStrip: View {
    @ObservedObject var store: HomeAssistantStore
    @Binding var selectedFilter: HomeAssistantPanelFilter
    var showCounts: Bool = true

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 5) {
                if !store.favoriteEntities.isEmpty || selectedFilter == .favorites {
                    chip(
                        title: "Избранное",
                        icon: "star.fill",
                        count: showCounts && !store.favoriteEntities.isEmpty ? store.favoriteEntities.count : nil,
                        isSelected: selectedFilter == .favorites
                    ) { selectedFilter = .favorites }
                }

                if !store.primaryHomeEntities.isEmpty {
                    chip(
                        title: "Главное",
                        icon: "house.fill",
                        count: showCounts ? store.primaryHomeEntities.count : nil,
                        isSelected: selectedFilter == .home
                    ) { selectedFilter = .home }
                }

                ForEach(HomeAssistantDomainGroup.allCases) { group in
                    let count = store.entities(inGroup: group).count
                    if count > 0 {
                        chip(
                            title: group.title,
                            icon: group.iconName,
                            count: showCounts ? count : nil,
                            isSelected: selectedFilter == .group(group)
                        ) { selectedFilter = .group(group) }
                    }
                }

                if !store.areas.isEmpty {
                    Rectangle()
                        .fill(NotchPalette.separator)
                        .frame(width: 1, height: 14)
                        .padding(.horizontal, 2)

                    ForEach(store.areas) { area in
                        let count = store.entities(inArea: area.areaId).count
                        if count > 0 {
                            chip(
                                title: area.name,
                                icon: "door.left.hand.closed",
                                count: showCounts ? count : nil,
                                isSelected: selectedFilter == .area(area.areaId)
                            ) { selectedFilter = .area(area.areaId) }
                        }
                    }
                }
            }
            .padding(.vertical, 1)
            .padding(.trailing, 14)
        }
        .mask {
            HStack(spacing: 0) {
                Rectangle()
                LinearGradient(colors: [.black, .clear], startPoint: .leading, endPoint: .trailing)
                    .frame(width: 18)
            }
        }
    }

    private func chip(
        title: String,
        icon: String,
        count: Int?,
        isSelected: Bool,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 4) {
                Image(systemName: icon)
                    .font(.system(size: 9.5, weight: .semibold))
                Text(title)
                    .font(.system(size: 10.5, weight: .medium))
                    .fixedSize()
                if let count {
                    Text("\(count)")
                        .font(.system(size: 9.5, weight: .semibold))
                        .foregroundStyle(isSelected ? NotchPalette.accent : NotchPalette.muted)
                        .monospacedDigit()
                }
            }
            .foregroundStyle(isSelected ? NotchPalette.text : NotchPalette.secondary)
            .padding(.horizontal, 8.5)
            .padding(.vertical, 4.5)
            .background(
                isSelected ? NotchPalette.accentSurface : NotchPalette.raised,
                in: Capsule()
            )
            .overlay {
                Capsule()
                    .strokeBorder(
                        isSelected ? NotchPalette.accentBorder : NotchPalette.border,
                        lineWidth: 0.75
                    )
            }
        }
        .buttonStyle(.plain)
    }
}

struct HomeAssistantTileGrid: View {
    @ObservedObject var store: HomeAssistantStore
    let entities: [HomeAssistantEntity]
    let compact: Bool

    private let gridColumns = [
        GridItem(.flexible(), spacing: 7),
        GridItem(.flexible(), spacing: 7)
    ]

    var body: some View {
        ScrollView {
            LazyVGrid(columns: gridColumns, spacing: 7) {
                ForEach(entities) { entity in
                    HomeAssistantEntityCard(
                        entity: entity,
                        areaName: store.areaName(for: entity),
                        isFavorite: store.isFavorite(entity.entityId),
                        isInFlight: store.inFlightEntityIds.contains(entity.entityId),
                        compact: compact,
                        onToggle: { store.toggleEntity(entity) },
                        onSetBrightness: { store.setLightBrightness(entity, percent: $0) },
                        onOpenCover: { store.openCover(entity) },
                        onStopCover: { store.stopCover(entity) },
                        onCloseCover: { store.closeCover(entity) },
                        onSetCoverPosition: { store.setCoverPosition(entity, position: $0) },
                        onSetFanPercentage: { store.setFanPercentage(entity, percentage: $0) },
                        onToggleFavorite: { store.toggleFavorite(entity.entityId) }
                    )
                }
            }
            .padding(.top, 2)
            .padding(.bottom, 10)
        }
        .scrollIndicators(.automatic)
        .mask {
            VStack(spacing: 0) {
                Rectangle()
                LinearGradient(colors: [.black, .clear], startPoint: .top, endPoint: .bottom)
                    .frame(height: 12)
            }
        }
    }
}
