import SwiftUI

struct HomeAssistantSettingsView: View {
    @ObservedObject var store: HomeAssistantStore
    @State private var urlInput = ""
    @State private var tokenInput = ""
    @State private var didInitialize = false
    @State private var feedbackMessage: String?
    @State private var feedbackIsError = false
    @State private var searchQuery = ""
    @State private var selectedGroup: HomeAssistantDomainGroup?

    private var filteredCatalog: [HomeAssistantEntity] {
        var list = store.showAuxiliaryEntities ? store.allEntities : store.entities
        if let selectedGroup {
            list = list.filter { $0.domain.filterGroup == selectedGroup }
        }
        let trimmed = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return list }
        return list.filter { entity in
            entity.friendlyName.localizedStandardContains(trimmed)
                || entity.entityId.localizedStandardContains(trimmed)
                || (store.areaName(for: entity)?.localizedStandardContains(trimmed) ?? false)
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            connectionCard
            if store.isConfigured {
                favoritesOrderCard
                catalogCard
            }
        }
        .onAppear {
            store.reloadSharedCredentials()
            if !didInitialize {
                urlInput = store.baseURLString
                didInitialize = true
            }
        }
    }

    private var connectionCard: some View {
        SettingsCard(title: "Подключение Home Assistant", icon: "house.fill") {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 6) {
                    Circle()
                        .fill(statusColor)
                        .frame(width: 7, height: 7)
                    Text(store.connectionStatus.displayText)
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(statusColor)
                    Spacer()
                    if store.hasSavedToken {
                        Text("Токен в Keychain (общий с Музыкой)")
                            .font(.system(size: 10, weight: .medium))
                            .foregroundStyle(.secondary)
                    }
                }

                VStack(alignment: .leading, spacing: 6) {
                    Text("Адрес Home Assistant")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(.secondary)
                    TextField("http://homeassistant.local:8123", text: $urlInput)
                        .textFieldStyle(.roundedBorder)
                        .font(.system(size: 12))

                    Text("Long-Lived Access Token")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(.secondary)
                    SecureField(
                        store.hasSavedToken
                            ? "Сохранён в Keychain (оставьте пустым, чтобы не менять)"
                            : "Вставьте токен из профиля Home Assistant",
                        text: $tokenInput
                    )
                    .textFieldStyle(.roundedBorder)
                    .font(.system(size: 12))
                }

                HStack(spacing: 8) {
                    SettingsActionButton(
                        title: store.isBusy
                            ? "Подключение…"
                            : (store.isConfigured ? "Сохранить и обновить" : "Подключить"),
                        icon: "bolt.horizontal.fill",
                        isAccent: true
                    ) {
                        Task { await connect() }
                    }
                    .disabled(store.isBusy)

                    if store.isConfigured {
                        SettingsActionButton(title: "Обновить", icon: "arrow.clockwise") {
                            Task { await store.refresh() }
                        }
                        .disabled(store.isBusy)

                        SettingsActionButton(title: "Открыть в браузере", icon: "safari") {
                            store.openDashboard()
                        }

                        SettingsActionButton(title: "Отключить", icon: "xmark") {
                            store.disconnect()
                            urlInput = ""
                            tokenInput = ""
                            feedbackMessage = nil
                        }
                    }
                }

                if let feedbackMessage {
                    Text(feedbackMessage)
                        .font(.system(size: 11))
                        .foregroundStyle(feedbackIsError ? Color.orange : Color.green)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }

    private var favoritesOrderCard: some View {
        SettingsCard(title: "Избранные устройства (Чёлка и Dock)", icon: "star.fill") {
            VStack(alignment: .leading, spacing: 8) {
                Text("Эти устройства отображаются на вкладке «Избранное» в чёлке и в быстром поповере виджета Dock. Первые 4 элемента формируют превью в доке.")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)

                if store.favoriteEntities.isEmpty {
                    Text("Избранных устройств пока нет — отметьте нужные ниже.")
                        .font(.system(size: 11.5))
                        .foregroundStyle(.secondary)
                        .padding(.vertical, 6)
                } else {
                    VStack(spacing: 4) {
                        ForEach(Array(store.favoriteEntities.enumerated()), id: \.element.id) { index, entity in
                            favoriteOrderRow(entity: entity, index: index, total: store.favoriteEntities.count)
                        }
                    }
                }
            }
        }
    }

    private func favoriteOrderRow(entity: HomeAssistantEntity, index: Int, total: Int) -> some View {
        HStack(spacing: 8) {
            Image(systemName: entity.symbolName)
                .font(.system(size: 12))
                .foregroundStyle(NotchPalette.accent)
                .frame(width: 18)

            VStack(alignment: .leading, spacing: 1) {
                Text(entity.friendlyName)
                    .font(.system(size: 11.5, weight: .medium))
                    .lineLimit(1)
                Text(entitySubtitle(entity))
                    .font(.system(size: 9.5, design: .monospaced))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }

            Spacer()

            HStack(spacing: 4) {
                Button {
                    store.moveFavorite(entity.entityId, by: -1)
                } label: {
                    Image(systemName: "chevron.up")
                        .font(.system(size: 10, weight: .semibold))
                        .frame(width: 22, height: 22)
                }
                .buttonStyle(.plain)
                .disabled(index == 0)

                Button {
                    store.moveFavorite(entity.entityId, by: 1)
                } label: {
                    Image(systemName: "chevron.down")
                        .font(.system(size: 10, weight: .semibold))
                        .frame(width: 22, height: 22)
                }
                .buttonStyle(.plain)
                .disabled(index == total - 1)

                Button {
                    store.toggleFavorite(entity.entityId)
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                        .frame(width: 22, height: 22)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 5)
        .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 7, style: .continuous))
    }

    private var catalogCard: some View {
        let count = store.showAuxiliaryEntities ? store.allEntities.count : store.entities.count
        return SettingsCard(title: "Все устройства (\(count))", icon: "square.grid.2x2") {
            VStack(alignment: .leading, spacing: 8) {
                Toggle("Показывать служебные и недоступные сущности (config / diagnostic)", isOn: $store.showAuxiliaryEntities)
                    .font(.system(size: 11.5))

                HStack(spacing: 8) {
                    TextField("Поиск по имени, entity_id или комнате…", text: $searchQuery)
                        .textFieldStyle(.roundedBorder)
                        .font(.system(size: 11.5))

                    Picker("Тип", selection: $selectedGroup) {
                        Text("Все типы").tag(HomeAssistantDomainGroup?.none)
                        ForEach(HomeAssistantDomainGroup.allCases) { group in
                            Text(group.title).tag(HomeAssistantDomainGroup?.some(group))
                        }
                    }
                    .labelsHidden()
                    .frame(width: 140)
                }

                if filteredCatalog.isEmpty {
                    Text("Устройства не найдены.")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                        .padding(.vertical, 8)
                } else {
                    LazyVStack(spacing: 4) {
                        ForEach(filteredCatalog.prefix(120)) { entity in
                            catalogRow(entity)
                        }
                    }
                    if filteredCatalog.count > 120 {
                        Text("Показано 120 из \(filteredCatalog.count) — уточните поиск или выберите тип устройств.")
                            .font(.system(size: 10.5))
                            .foregroundStyle(.secondary)
                            .padding(.top, 4)
                    }
                }
            }
        }
    }

    private func catalogRow(_ entity: HomeAssistantEntity) -> some View {
        let isFav = store.isFavorite(entity.entityId)
        return Button {
            store.toggleFavorite(entity.entityId)
        } label: {
            HStack(spacing: 8) {
                Image(systemName: isFav ? "star.fill" : "star")
                    .font(.system(size: 12))
                    .foregroundStyle(isFav ? Color.signalAmber : Color.secondary)
                Image(systemName: entity.symbolName)
                    .font(.system(size: 11.5))
                    .foregroundStyle(NotchPalette.secondary)
                    .frame(width: 16)
                VStack(alignment: .leading, spacing: 1) {
                    Text(entity.friendlyName)
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                    Text(entitySubtitle(entity))
                        .font(.system(size: 9.5, design: .monospaced))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                Spacer()
                Text(entity.formattedState)
                    .font(.system(size: 10.5, weight: .medium))
                    .foregroundStyle(.secondary)
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 5)
            .background(
                isFav ? NotchPalette.accent.opacity(0.10) : Color.primary.opacity(0.04),
                in: RoundedRectangle(cornerRadius: 7, style: .continuous)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func entitySubtitle(_ entity: HomeAssistantEntity) -> String {
        if let area = store.areaName(for: entity) {
            return "\(area) · \(entity.entityId)"
        }
        return entity.entityId
    }

    private var statusColor: Color {
        switch store.connectionStatus {
        case .connected: .green
        case .connecting: .orange
        case .disconnected: .secondary
        case .failed: .red
        }
    }

    private func connect() async {
        feedbackMessage = nil
        let result = await store.connect(
            rawURL: urlInput,
            token: tokenInput.isEmpty ? nil : tokenInput
        )
        switch result {
        case .success(let count):
            tokenInput = ""
            feedbackIsError = false
            feedbackMessage = "Подключено. Найдено устройств и сенсоров: \(count)."
        case .failure(let error):
            feedbackIsError = true
            feedbackMessage = error.localizedDescription
        }
    }
}
