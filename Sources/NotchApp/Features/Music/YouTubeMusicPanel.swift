import SwiftUI

struct YouTubeMusicPanel: View {
    @ObservedObject var store: YouTubeMusicSafariStore
    @State private var searchQuery = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            header
            searchBar
            if let message = store.statusMessage {
                Text(message)
                    .font(.system(size: 11))
                    .foregroundStyle(NotchPalette.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            content
        }
        .padding(.horizontal, 22)
        .padding(.bottom, 8)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var header: some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text("YouTube Music")
                    .font(.system(size: 14, weight: .semibold))
                Text("Safari · без встроенного браузера")
                    .font(.system(size: 10))
                    .foregroundStyle(NotchPalette.secondary)
            }
            Spacer(minLength: 4)
            if store.isControlEnabled {
                Button { store.refresh() } label: {
                    Image(systemName: "arrow.clockwise")
                        .frame(width: 36, height: 36)
                }
                .buttonStyle(NotchButtonStyle())
                .disabled(store.isBusy)
                .accessibilityLabel("Обновить состояние YouTube Music")
            }
            Button { store.openYouTubeMusic() } label: {
                Image(systemName: "safari")
                    .frame(width: 36, height: 36)
            }
            .buttonStyle(NotchButtonStyle())
            .help("Открыть или переключиться на YouTube Music в Safari")
            .accessibilityLabel("Открыть YouTube Music в Safari")
        }
    }

    private var searchBar: some View {
        HStack(spacing: 6) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(NotchPalette.secondary)
            TextField("Поиск в YouTube Music…", text: $searchQuery)
                .textFieldStyle(.plain)
                .font(.system(size: 12))
                .onSubmit { submitSearch() }
            if !searchQuery.isEmpty {
                Button { searchQuery = "" } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 11))
                        .foregroundStyle(NotchPalette.secondary)
                }
                .buttonStyle(.plain)
            }
            Button("Найти") { submitSearch() }
                .font(.system(size: 11, weight: .semibold))
                .buttonStyle(NotchButtonStyle())
                .disabled(searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(NotchPalette.text.opacity(0.06), in: RoundedRectangle(cornerRadius: 10))
    }

    @ViewBuilder
    private var content: some View {
        if !store.isControlEnabled {
            placeholder(
                "Базовый режим Safari",
                detail: "Трек, обложка, текст и плеер работают автоматически через Safari или Safari Web App. Включите управление вкладкой для очереди и лайков.",
                primaryTitle: "Открыть в Safari",
                primaryAction: { store.openYouTubeMusic() },
                secondaryTitle: "Включить очередь и лайки",
                secondaryAction: { store.isControlEnabled = true }
            )
        } else {
            switch store.state {
            case .idle, .loading:
                ProgressView()
                    .controlSize(.small)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            case .safariNotRunning:
                placeholder(
                    "Safari не запущен",
                    detail: "Откройте YouTube Music в Safari — вкладка и очередь появятся здесь.",
                    primaryTitle: "Открыть YouTube Music",
                    primaryAction: { store.openYouTubeMusic() }
                )
            case .tabNotOpen:
                placeholder(
                    "Вкладка YouTube Music не найдена",
                    detail: "Откройте music.youtube.com в Safari, чтобы видеть очередь и ставить лайки.",
                    primaryTitle: "Открыть в Safari",
                    primaryAction: { store.openYouTubeMusic() }
                )
            case .automationPermissionRequired:
                placeholder(
                    "Нужно разрешение Автоматизации",
                    detail: "Разрешите NooL App управлять Safari в Системные настройки → Конфиденциальность и безопасность → Автоматизация.",
                    primaryTitle: "Обновить",
                    primaryAction: { store.refresh() }
                )
            case .javaScriptFromAppleEventsDisabled:
                placeholder(
                    "Включите JS для Apple Events в Safari",
                    detail: "В Safari откройте меню Разработка → Разрешить JavaScript из событий Apple (включается в Настройки → Дополнения).",
                    primaryTitle: "Проверить снова",
                    primaryAction: { store.refresh() }
                )
            case .failed(let message):
                placeholder(
                    "Не удалось подключиться к вкладке",
                    detail: message,
                    primaryTitle: "Обновить",
                    primaryAction: { store.refresh() }
                )
            case .loaded(let snapshot):
                loadedView(snapshot)
            }
        }
    }

    private func loadedView(_ snapshot: YouTubeMusicTabSnapshot) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(snapshot.title ?? "YouTube Music")
                        .font(.system(size: 12, weight: .semibold))
                        .lineLimit(1)
                    if let artist = snapshot.artist {
                        Text(artist)
                            .font(.system(size: 10))
                            .foregroundStyle(NotchPalette.secondary)
                            .lineLimit(1)
                    }
                }
                Spacer(minLength: 4)
                miniControl("backward.fill", label: "Предыдущий") { store.perform(.previousTrack) }
                miniControl(
                    snapshot.isPlaying ? "pause.fill" : "play.fill",
                    label: snapshot.isPlaying ? "Пауза" : "Играть",
                    accent: true
                ) { store.perform(.togglePlayPause) }
                miniControl("forward.fill", label: "Следующий") { store.perform(.nextTrack) }
                miniControl(
                    snapshot.likeStatus == .liked ? "hand.thumbsup.fill" : "hand.thumbsup",
                    label: "Нравится",
                    accent: snapshot.likeStatus == .liked
                ) { store.perform(.toggleLike) }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(NotchPalette.text.opacity(0.055), in: RoundedRectangle(cornerRadius: 12))

            if snapshot.queue.isEmpty {
                placeholder(
                    "Очередь пуста",
                    detail: "Запустите трек или плейлист в YouTube Music, чтобы управлять очередью отсюда.",
                    primaryTitle: "Открыть в Safari",
                    primaryAction: { store.openYouTubeMusic() }
                )
            } else {
                ScrollView {
                    LazyVStack(spacing: 2) {
                        ForEach(snapshot.queue) { item in
                            Button { store.perform(.playQueueItem(index: item.index)) } label: {
                                HStack(spacing: 8) {
                                    Image(systemName: item.isSelected ? "speaker.wave.2.fill" : "play.fill")
                                        .font(.system(size: 9))
                                        .foregroundStyle(item.isSelected ? NotchPalette.accent : NotchPalette.secondary)
                                        .frame(width: 18)
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(item.title)
                                            .font(.system(size: 12, weight: item.isSelected ? .semibold : .medium))
                                            .lineLimit(1)
                                        if !item.artist.isEmpty {
                                            Text(item.artist)
                                                .font(.system(size: 10))
                                                .foregroundStyle(NotchPalette.secondary)
                                                .lineLimit(1)
                                        }
                                    }
                                    Spacer(minLength: 4)
                                    if let duration = item.duration {
                                        Text(duration)
                                            .font(.system(size: 10, design: .monospaced))
                                            .foregroundStyle(NotchPalette.secondary)
                                    }
                                }
                                .foregroundStyle(NotchPalette.text)
                                .frame(minHeight: 36)
                                .padding(.horizontal, 8)
                                .background(
                                    item.isSelected ? NotchPalette.accent.opacity(0.12) : .clear,
                                    in: RoundedRectangle(cornerRadius: 9)
                                )
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(NotchButtonStyle())
                            .disabled(store.isBusy)
                        }
                    }
                }
            }
        }
    }

    private func miniControl(
        _ icon: String,
        label: String,
        accent: Bool = false,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(accent ? NotchPalette.accent : NotchPalette.text.opacity(0.8))
                .frame(width: 28, height: 28)
                .background(NotchPalette.text.opacity(0.08), in: Circle())
        }
        .buttonStyle(NotchButtonStyle())
        .disabled(store.isBusy)
        .accessibilityLabel(label)
    }

    private func placeholder(
        _ title: String,
        detail: String,
        primaryTitle: String,
        primaryAction: @escaping () -> Void,
        secondaryTitle: String? = nil,
        secondaryAction: (() -> Void)? = nil
    ) -> some View {
        VStack(spacing: 8) {
            Text(title)
                .font(.system(size: 13, weight: .semibold))
            Text(detail)
                .font(.system(size: 11))
                .foregroundStyle(NotchPalette.secondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 340)
            HStack(spacing: 8) {
                Button(primaryTitle, action: primaryAction)
                    .font(.system(size: 11, weight: .semibold))
                    .buttonStyle(NotchButtonStyle())
                if let secondaryTitle, let secondaryAction {
                    Button(secondaryTitle, action: secondaryAction)
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(NotchPalette.accent)
                        .buttonStyle(NotchButtonStyle())
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func submitSearch() {
        let query = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return }
        store.openYouTubeMusic(query: query)
    }
}
