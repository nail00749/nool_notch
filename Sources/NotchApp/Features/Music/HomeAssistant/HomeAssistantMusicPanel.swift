import SwiftUI

struct HomeAssistantQueuePanel: View {
    @ObservedObject var store: HomeAssistantMediaStore

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Очередь · \(store.activeTargetName)")
                        .font(.system(size: 13, weight: .semibold))
                    Text("Music Assistant")
                        .font(.system(size: 10))
                        .foregroundStyle(NotchPalette.secondary)
                }
                Spacer()
                Button {
                    Task { await store.loadQueue() }
                } label: {
                    Image(systemName: "arrow.clockwise")
                        .frame(width: 32, height: 32)
                }
                .buttonStyle(NotchButtonStyle())
                .disabled(store.isLoadingQueue)
                .accessibilityLabel("Обновить очередь Music Assistant")
            }

            if store.isLoadingQueue && store.queueItems.isEmpty {
                Spacer()
                HStack {
                    Spacer()
                    ProgressView().controlSize(.small)
                    Spacer()
                }
                Spacer()
            } else if store.queueItems.isEmpty {
                Spacer()
                VStack(spacing: 6) {
                    Image(systemName: "list.bullet")
                        .font(.system(size: 22, weight: .light))
                        .foregroundStyle(NotchPalette.secondary)
                    if let player = store.activePlayer, !player.isMusicAssistantPlayer {
                        Text("Не Music Assistant")
                            .font(.system(size: 12, weight: .semibold))
                        Text("Выберите плеер с меткой MA в настройках, чтобы видеть очередь и запускать поиск.")
                            .font(.system(size: 10.5))
                            .foregroundStyle(NotchPalette.secondary)
                            .multilineTextAlignment(.center)
                    } else {
                        Text("Очередь пуста")
                            .font(.system(size: 12, weight: .semibold))
                        Text("Запустите трек на колонке или через поиск Music Assistant.")
                            .font(.system(size: 10.5))
                            .foregroundStyle(NotchPalette.secondary)
                            .multilineTextAlignment(.center)
                    }
                }
                .frame(maxWidth: .infinity)
                Spacer()
            } else {
                ScrollView {
                    LazyVStack(spacing: 3) {
                        ForEach(store.queueItems) { item in
                            Button {
                                Task { await store.playQueueItem(item) }
                            } label: {
                                HStack(spacing: 8) {
                                    Image(systemName: item.isCurrent ? "speaker.wave.2.fill" : "play.fill")
                                        .font(.system(size: 9))
                                        .foregroundStyle(item.isCurrent ? NotchPalette.accent : NotchPalette.secondary)
                                        .frame(width: 14)
                                    VStack(alignment: .leading, spacing: 1) {
                                        Text(item.title)
                                            .font(.system(size: 11.5, weight: item.isCurrent ? .semibold : .regular))
                                            .foregroundStyle(NotchPalette.text)
                                            .lineLimit(1)
                                        if !item.artist.isEmpty {
                                            Text(item.artist)
                                                .font(.system(size: 9.5))
                                                .foregroundStyle(NotchPalette.secondary)
                                                .lineLimit(1)
                                        }
                                    }
                                    Spacer(minLength: 4)
                                    if let duration = item.formattedDuration {
                                        Text(duration)
                                            .font(.system(size: 9.5, design: .monospaced))
                                            .foregroundStyle(NotchPalette.secondary)
                                    }
                                }
                                .padding(.horizontal, 8)
                                .padding(.vertical, 5)
                                .background(
                                    item.isCurrent ? NotchPalette.accent.opacity(0.16) : Color.white.opacity(0.04),
                                    in: RoundedRectangle(cornerRadius: 8)
                                )
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
        }
        .padding(.horizontal, 20)
        .padding(.bottom, 8)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .onAppear {
            if store.queueItems.isEmpty {
                Task { await store.loadQueue() }
            }
        }
    }
}

struct HomeAssistantSearchPanel: View {
    @ObservedObject var store: HomeAssistantMediaStore
    @State private var query = ""
    @State private var selectedFilter: MusicAssistantSearchFilter = .all
    @State private var debounceTask: Task<Void, Never>?

    private var targetPlayer: HomeAssistantPlayerState? {
        store.activePlayer ?? store.primaryHandoffPlayer
    }

    private var filteredResults: [MusicAssistantSearchResult] {
        store.searchResults.filter { selectedFilter.matches($0) }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(NotchPalette.secondary)
                TextField("Поиск в Яндекс Музыке и YT Music…", text: $query)
                    .textFieldStyle(.plain)
                    .font(.system(size: 12))
                    .onSubmit { runSearch(recordHistory: true) }
                if store.isSearching {
                    ProgressView().controlSize(.mini)
                } else if !query.isEmpty {
                    Button {
                        debounceTask?.cancel()
                        query = ""
                        store.clearSearchResults()
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.system(size: 11))
                            .foregroundStyle(NotchPalette.secondary)
                    }
                    .buttonStyle(.plain)
                }
                if !query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                   let target = targetPlayer {
                    Button {
                        Task { await store.playQueryDirectly(query, on: target.entityId) }
                    } label: {
                        Image(systemName: "play.fill")
                            .font(.system(size: 10, weight: .bold))
                            .foregroundStyle(.white)
                            .frame(width: 24, height: 24)
                            .background(NotchPalette.accent, in: Circle())
                    }
                    .buttonStyle(.plain)
                    .disabled(store.isBusy)
                    .help("Сразу включить на \(target.friendlyName)")
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(NotchPalette.text.opacity(0.06), in: RoundedRectangle(cornerRadius: 10))

            HStack(spacing: 4) {
                ForEach(MusicAssistantSearchFilter.allCases) { filter in
                    Button {
                        selectedFilter = filter
                        if !query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                            runSearch(recordHistory: false)
                        }
                    } label: {
                        Text(filter.rawValue)
                            .font(.system(size: 10, weight: selectedFilter == filter ? .semibold : .medium))
                            .padding(.horizontal, 8)
                            .padding(.vertical, 3.5)
                            .foregroundStyle(selectedFilter == filter ? Color.white : NotchPalette.secondary)
                            .background(
                                selectedFilter == filter ? NotchPalette.accent.opacity(0.28) : Color.white.opacity(0.05),
                                in: Capsule()
                            )
                    }
                    .buttonStyle(.plain)
                }
                Spacer(minLength: 4)
                if let target = targetPlayer {
                    Label(target.friendlyName, systemImage: "hifispeaker.fill")
                        .font(.system(size: 9.5, weight: .medium))
                        .foregroundStyle(NotchPalette.secondary)
                        .lineLimit(1)
                }
            }

            if let message = store.statusMessage {
                Text(message)
                    .font(.system(size: 10.5))
                    .foregroundStyle(NotchPalette.secondary)
                    .lineLimit(2)
            } else if let target = targetPlayer, !target.isMusicAssistantPlayer {
                Text("«\(target.friendlyName)» не отмечена как MA — для запуска треков из поиска выберите плеер с меткой MA.")
                    .font(.system(size: 10))
                    .foregroundStyle(Color.orange)
                    .lineLimit(2)
            }

            if filteredResults.isEmpty {
                emptyContent
            } else {
                ScrollView {
                    LazyVStack(spacing: 4) {
                        ForEach(filteredResults) { item in
                            HomeAssistantSearchResultRow(
                                item: item,
                                isBusy: store.isBusy,
                                onPlay: {
                                    Task { await store.playSearchResult(item, enqueue: "play", radioModeOverride: false) }
                                },
                                onPlayNext: {
                                    Task { await store.playSearchResult(item, enqueue: "next") }
                                },
                                onStartRadio: {
                                    Task { await store.playSearchResult(item, enqueue: "play", radioModeOverride: true) }
                                }
                            )
                        }
                    }
                }
            }
        }
        .padding(.horizontal, 20)
        .padding(.bottom, 8)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .onChange(of: query) { _, newValue in
            scheduleDebouncedSearch(newValue)
        }
        .onDisappear {
            debounceTask?.cancel()
        }
    }

    @ViewBuilder
    private var emptyContent: some View {
        Spacer(minLength: 4)
        VStack(spacing: 8) {
            if query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                if !store.recentSearchQueries.isEmpty {
                    Text("Недавние запросы")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(NotchPalette.secondary)
                    HStack(spacing: 5) {
                        ForEach(store.recentSearchQueries.prefix(4), id: \.self) { recent in
                            Button {
                                query = recent
                                runSearch(recordHistory: false)
                            } label: {
                                Text(recent)
                                    .font(.system(size: 10.5, weight: .medium))
                                    .lineLimit(1)
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 4)
                                    .background(Color.white.opacity(0.07), in: Capsule())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                } else {
                    Text(targetPlayer.map { "Введите трек, артиста или плейлист для \($0.friendlyName)" } ?? "Выберите колонку в настройках")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(NotchPalette.secondary)
                        .multilineTextAlignment(.center)
                }
            } else if !store.isSearching {
                Text("Ничего не найдено")
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(NotchPalette.secondary)
                if let target = targetPlayer {
                    Button {
                        Task { await store.playQueryDirectly(query, on: target.entityId) }
                    } label: {
                        Label("Включить «\(query)» на \(target.friendlyName)", systemImage: "play.fill")
                            .font(.system(size: 11, weight: .semibold))
                            .padding(.horizontal, 10)
                            .padding(.vertical, 6)
                            .background(NotchPalette.accent.opacity(0.22), in: Capsule())
                    }
                    .buttonStyle(.plain)
                    .disabled(store.isBusy)
                }
            }
        }
        .frame(maxWidth: .infinity)
        Spacer(minLength: 4)
    }

    private func scheduleDebouncedSearch(_ text: String) {
        debounceTask?.cancel()
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.count >= 2 else {
            if trimmed.isEmpty { store.clearSearchResults() }
            return
        }
        debounceTask = Task {
            try? await Task.sleep(for: .milliseconds(350))
            guard !Task.isCancelled else { return }
            await store.search(query: trimmed, filter: selectedFilter, recordHistory: false)
        }
    }

    private func runSearch(recordHistory: Bool) {
        debounceTask?.cancel()
        Task { await store.search(query: query, filter: selectedFilter, recordHistory: recordHistory) }
    }
}

struct HomeAssistantIdleState: View {
    @ObservedObject var store: HomeAssistantMediaStore
    let onRefresh: () -> Void
    let onOpenSearch: () -> Void
    let onSwitchToMac: () -> Void

    var body: some View {
        VStack(spacing: 10) {
            Image(systemName: "hifispeaker.fill")
                .font(.system(size: 28, weight: .light))
                .foregroundStyle(NotchPalette.accent)

            Text(store.activeTargetName)
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(NotchPalette.text)

            Text(store.activePlayer?.stateDisplayText ?? store.connectionStatus.displayText)
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(NotchPalette.secondary)

            if store.activePlayer?.supportsVolume == true {
                HomeAssistantVolumeBar(store: store)
                    .frame(maxWidth: 240)
                    .padding(.top, 2)
            }

            HStack(spacing: 8) {
                Button(action: onOpenSearch) {
                    Label("Найти трек", systemImage: "magnifyingglass")
                        .font(.system(size: 11, weight: .semibold))
                        .padding(.horizontal, 10)
                        .frame(minHeight: 34)
                }
                .buttonStyle(NotchButtonStyle())
                .foregroundStyle(NotchPalette.accent)

                Button(action: onRefresh) {
                    Label("Обновить", systemImage: "arrow.clockwise")
                        .font(.system(size: 11, weight: .semibold))
                        .padding(.horizontal, 8)
                        .frame(minHeight: 34)
                }
                .buttonStyle(NotchButtonStyle())
                .foregroundStyle(NotchPalette.text.opacity(0.8))

                Button(action: onSwitchToMac) {
                    Label("Mac", systemImage: "laptopcomputer")
                        .font(.system(size: 11, weight: .semibold))
                        .padding(.horizontal, 8)
                        .frame(minHeight: 34)
                }
                .buttonStyle(NotchButtonStyle())
                .foregroundStyle(NotchPalette.secondary)
            }
        }
        .padding(18)
    }
}
