import SwiftUI

struct DockMusicHomeAssistantSection: View {
    @ObservedObject var homeAssistant: HomeAssistantMediaStore
    @Binding var showsQueue: Bool
    @State private var searchQuery = ""
    @State private var debounceTask: Task<Void, Never>?

    private var hasSearchText: Bool {
        !searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var body: some View {
        VStack(spacing: 6) {
            HStack(spacing: 6) {
                HStack(spacing: 5) {
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(.secondary)
                    TextField("Найти и включить на колонке…", text: $searchQuery)
                        .textFieldStyle(.plain)
                        .font(.system(size: 11))
                        .onSubmit { playQuickQuery() }
                    if homeAssistant.isSearching {
                        ProgressView().controlSize(.mini)
                    } else if !searchQuery.isEmpty {
                        Button {
                            debounceTask?.cancel()
                            searchQuery = ""
                            homeAssistant.clearSearchResults()
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                                .font(.system(size: 10))
                                .foregroundStyle(.secondary)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 5)
                .background(.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 8))

                Button(action: playQuickQuery) {
                    Image(systemName: "play.fill")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(.white)
                        .frame(width: 26, height: 26)
                        .background(NotchPalette.accent.opacity(hasSearchText ? 0.9 : 0.35), in: Circle())
                }
                .buttonStyle(.plain)
                .disabled(!hasSearchText || homeAssistant.isBusy)
                .help("Сразу включить лучший результат на колонке")

                Button {
                    showsQueue.toggle()
                    if showsQueue {
                        Task { await homeAssistant.loadQueue() }
                    }
                } label: {
                    Image(systemName: "list.bullet")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(showsQueue ? NotchPalette.accent : .white.opacity(0.85))
                        .frame(width: 26, height: 26)
                        .background(.white.opacity(0.08), in: Circle())
                }
                .buttonStyle(.plain)
                .help("Очередь Music Assistant")
            }

            if let message = homeAssistant.statusMessage {
                Text(message)
                    .font(.system(size: 10))
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .fixedSize(horizontal: false, vertical: true)
            } else if let player = homeAssistant.activePlayer, !player.isMusicAssistantPlayer {
                Text("«\(player.friendlyName)» без MA — выберите плеер с меткой MA для поиска и очереди.")
                    .font(.system(size: 10))
                    .foregroundStyle(.orange)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .fixedSize(horizontal: false, vertical: true)
            }

            if hasSearchText, !homeAssistant.searchResults.isEmpty {
                ScrollView {
                    LazyVStack(spacing: 3) {
                        ForEach(homeAssistant.searchResults.prefix(8)) { item in
                            HomeAssistantSearchResultRow(
                                item: item,
                                isBusy: homeAssistant.isBusy,
                                compact: true,
                                onPlay: {
                                    debounceTask?.cancel()
                                    Task {
                                        if await homeAssistant.playSearchResult(item, enqueue: "play", radioModeOverride: false) {
                                            searchQuery = ""
                                            homeAssistant.clearSearchResults()
                                        }
                                    }
                                },
                                onPlayNext: {
                                    Task { await homeAssistant.playSearchResult(item, enqueue: "next") }
                                },
                                onStartRadio: {
                                    debounceTask?.cancel()
                                    Task {
                                        if await homeAssistant.playSearchResult(item, enqueue: "play", radioModeOverride: true) {
                                            searchQuery = ""
                                            homeAssistant.clearSearchResults()
                                        }
                                    }
                                }
                            )
                        }
                    }
                }
                .frame(maxHeight: 168)
            } else if showsQueue, !homeAssistant.queueItems.isEmpty {
                queueList
            }
        }
        .onChange(of: searchQuery) { _, newValue in
            scheduleDebouncedSearch(newValue)
        }
        .onDisappear {
            debounceTask?.cancel()
        }
    }

    private var queueList: some View {
        ScrollView {
            LazyVStack(spacing: 2) {
                ForEach(homeAssistant.queueItems.prefix(15)) { item in
                    Button {
                        Task { await homeAssistant.playQueueItem(item) }
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: item.isCurrent ? "speaker.wave.2.fill" : "play.fill")
                                .font(.system(size: 8))
                                .foregroundStyle(item.isCurrent ? NotchPalette.accent : .secondary)
                                .frame(width: 14)
                            VStack(alignment: .leading, spacing: 1) {
                                Text(item.title)
                                    .font(.system(size: 11, weight: item.isCurrent ? .semibold : .regular))
                                    .lineLimit(1)
                                if !item.artist.isEmpty {
                                    Text(item.artist)
                                        .font(.system(size: 9))
                                        .foregroundStyle(.secondary)
                                        .lineLimit(1)
                                }
                            }
                            Spacer(minLength: 4)
                            if let duration = item.formattedDuration {
                                Text(duration)
                                    .font(.system(size: 9, design: .monospaced))
                                    .foregroundStyle(.secondary)
                            }
                        }
                        .padding(.horizontal, 6)
                        .padding(.vertical, 4)
                        .background(
                            item.isCurrent ? NotchPalette.accent.opacity(0.14) : .clear,
                            in: RoundedRectangle(cornerRadius: 7)
                        )
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .disabled(homeAssistant.isBusy)
                }
            }
        }
        .frame(maxHeight: 140)
    }

    private func scheduleDebouncedSearch(_ text: String) {
        debounceTask?.cancel()
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.count >= 2 else {
            if trimmed.isEmpty { homeAssistant.clearSearchResults() }
            return
        }
        debounceTask = Task {
            try? await Task.sleep(for: .milliseconds(350))
            guard !Task.isCancelled else { return }
            await homeAssistant.search(query: trimmed, filter: .all, recordHistory: false)
        }
    }

    private func playQuickQuery() {
        debounceTask?.cancel()
        let query = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return }
        Task {
            if await homeAssistant.playQueryDirectly(query) {
                searchQuery = ""
                homeAssistant.clearSearchResults()
            }
        }
    }
}
