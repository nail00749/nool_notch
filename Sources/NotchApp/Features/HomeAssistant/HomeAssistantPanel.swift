import SwiftUI

struct HomeAssistantPanel: View {
    @ObservedObject var store: HomeAssistantStore
    let onOpenSettings: () -> Void

    @State private var selectedFilter: HomeAssistantPanelFilter = .home
    @State private var searchQuery = ""
    @State private var isSearching = false
    @State private var didPickInitialFilter = false

    private var filteredEntities: [HomeAssistantEntity] {
        let base = selectedFilter.entities(in: store)

        let trimmed = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return base }
        return base.filter { entity in
            entity.friendlyName.localizedStandardContains(trimmed)
                || entity.entityId.localizedStandardContains(trimmed)
                || (store.areaName(for: entity)?.localizedStandardContains(trimmed) ?? false)
        }
    }

    var body: some View {
        VStack(spacing: 8) {
            if !store.isConfigured {
                unconfiguredState
            } else {
                headerControls
                if isSearching {
                    searchBar
                }
                if let statusMessage = store.statusMessage {
                    statusBanner(statusMessage)
                }
                entityGridContent
            }
        }
        .padding(.horizontal, 18)
        .padding(.top, 4)
        .padding(.bottom, 4)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .onAppear {
            store.reloadSharedCredentials()
            pickBestInitialFilterIfNeeded()
        }
        .onChange(of: store.entities.count) { _, _ in
            pickBestInitialFilterIfNeeded()
        }
    }

    private func pickBestInitialFilterIfNeeded() {
        guard !didPickInitialFilter,
              let preferred = HomeAssistantPanelFilter.preferredInitialFilter(in: store) else {
            return
        }
        didPickInitialFilter = true
        selectedFilter = preferred
    }

    private var headerControls: some View {
        HStack(spacing: 6) {
            HomeAssistantFilterStrip(store: store, selectedFilter: $selectedFilter, showCounts: true)

            HStack(spacing: 4) {
                headerIconButton(
                    symbol: "magnifyingglass",
                    isActive: isSearching,
                    help: "Поиск устройств"
                ) {
                    withAnimation(.easeOut(duration: 0.14)) {
                        isSearching.toggle()
                        if !isSearching { searchQuery = "" }
                    }
                }

                headerIconButton(
                    symbol: "arrow.clockwise",
                    isActive: false,
                    help: "Обновить состояния"
                ) {
                    Task { await store.refresh() }
                }
                .disabled(store.isBusy)

                headerIconButton(
                    symbol: "slider.horizontal.3",
                    isActive: false,
                    help: "Настройки Home Assistant"
                ) {
                    onOpenSettings()
                }
            }
        }
    }

    private func headerIconButton(
        symbol: String,
        isActive: Bool,
        help: String,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 10.5, weight: .medium))
                .foregroundStyle(isActive ? NotchPalette.accent : NotchPalette.secondary)
                .frame(width: 24, height: 24)
                .background(
                    isActive ? NotchPalette.accentSurface : NotchPalette.raised,
                    in: RoundedRectangle(cornerRadius: 7, style: .continuous)
                )
        }
        .buttonStyle(.plain)
        .help(help)
    }

    private var searchBar: some View {
        HStack(spacing: 6) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 10.5))
                .foregroundStyle(NotchPalette.muted)
            TextField("Найти свет, розетку, сенсор…", text: $searchQuery)
                .textFieldStyle(.plain)
                .font(.system(size: 11.5))
            if !searchQuery.isEmpty {
                Button { searchQuery = "" } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 11))
                        .foregroundStyle(NotchPalette.muted)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 9)
        .padding(.vertical, 5.5)
        .background(NotchPalette.raised, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .strokeBorder(NotchPalette.border, lineWidth: 0.75)
        }
    }

    private func statusBanner(_ message: String) -> some View {
        HStack(spacing: 6) {
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.system(size: 10))
                .foregroundStyle(Color.signalAmber)
            Text(message)
                .font(.system(size: 10.5))
                .foregroundStyle(NotchPalette.secondary)
                .lineLimit(2)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 9)
        .padding(.vertical, 5)
        .background(Color.signalAmber.opacity(0.12), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
    }

    @ViewBuilder
    private var entityGridContent: some View {
        if filteredEntities.isEmpty {
            VStack(spacing: 8) {
                Image(systemName: selectedFilter == .favorites ? "star" : "house")
                    .font(.system(size: 22, weight: .light))
                    .foregroundStyle(NotchPalette.secondary)
                Text(emptyStateTitle)
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(NotchPalette.text)
                Text(emptyStateSubtitle)
                    .font(.system(size: 11))
                    .foregroundStyle(NotchPalette.secondary)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: 280)
                if selectedFilter == .favorites {
                    Button("Выбрать избранные") { onOpenSettings() }
                        .buttonStyle(NotchButtonStyle())
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            HomeAssistantTileGrid(store: store, entities: filteredEntities, compact: false)
        }
    }

    private var emptyStateTitle: String {
        if !searchQuery.isEmpty { return "Ничего не найдено" }
        if selectedFilter == .favorites { return "Нет избранных устройств" }
        if store.entities.isEmpty { return store.connectionStatus.displayText }
        return "В этой категории пусто"
    }

    private var emptyStateSubtitle: String {
        if !searchQuery.isEmpty { return "Попробуйте изменить запрос или выбрать другую вкладку." }
        if selectedFilter == .favorites {
            return "Отметьте нужные плитки звёздочкой или настройте список в разделе «Умный дом»."
        }
        return "Проверьте подключение к Home Assistant или обновите список."
    }

    private var unconfiguredState: some View {
        VStack(spacing: 10) {
            Image(systemName: "house.fill")
                .font(.system(size: 26, weight: .light))
                .foregroundStyle(NotchPalette.accent)
            Text("Подключите Home Assistant")
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(NotchPalette.text)
            Text("Укажите адрес сервера и Long-Lived Access Token. Токен общий с разделом Музыки и хранится в Keychain.")
                .font(.system(size: 11))
                .foregroundStyle(NotchPalette.secondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 300)
            Button("Настроить Home Assistant") {
                onOpenSettings()
            }
            .buttonStyle(NotchButtonStyle())
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
