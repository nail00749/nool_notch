import AppKit
import SwiftUI

struct DockMusicDetails: View {
    @ObservedObject var model: NotchViewModel
    @ObservedObject var youTubeMusic: YouTubeMusicSafariStore
    @ObservedObject var homeAssistant: HomeAssistantMediaStore
    let artwork: NSImage?
    @State private var scrubbing: Double?
    @State private var showsQueue = false

    private var snapshot: NowPlayingSnapshot? { model.nowPlayingSnapshot }
    private var isRemoteSpeaker: Bool { homeAssistant.isUsingHomeAssistantTarget }

    private var tabSnapshot: YouTubeMusicTabSnapshot? {
        guard !isRemoteSpeaker, case .loaded(let tab) = youTubeMusic.state else { return nil }
        return tab
    }

    private var displayTitle: String {
        if let snapshot { return snapshot.title }
        if isRemoteSpeaker { return homeAssistant.activeTargetName }
        return tabSnapshot?.title ?? "Ничего не играет"
    }

    private var displayArtist: String {
        if let snapshot { return snapshot.artist }
        if isRemoteSpeaker { return homeAssistant.activePlayer?.stateDisplayText ?? homeAssistant.connectionStatus.displayText }
        return tabSnapshot?.artist ?? ""
    }

    private var displayApp: String? {
        if isRemoteSpeaker { return homeAssistant.activePlayer?.appName ?? "Home Assistant" }
        return snapshot?.appName ?? (tabSnapshot != nil ? "YouTube Music (Safari)" : nil)
    }

    private var isPlaying: Bool {
        snapshot?.playbackState.isPlaying ?? tabSnapshot?.isPlaying ?? false
    }

    private var hasAnyPlayer: Bool {
        snapshot != nil || tabSnapshot != nil || isRemoteSpeaker
    }

    var body: some View {
        VStack(spacing: 12) {
            if !homeAssistant.enabledPlayers.isEmpty {
                MusicSourcePickerStrip(
                    store: homeAssistant,
                    onSelectTarget: model.selectMusicTarget
                )
            }

            DockMusicArtwork(image: artwork, size: 112)
                .shadow(color: .black.opacity(0.35), radius: 10, y: 4)

            VStack(spacing: 3) {
                Text(displayTitle)
                    .font(.headline)
                    .lineLimit(2)
                    .multilineTextAlignment(.center)
                if !displayArtist.isEmpty {
                    Text(displayArtist)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                if let app = displayApp {
                    Text(app)
                        .font(.caption)
                        .foregroundStyle(.tertiary)
                }
            }

            if let snapshot, snapshot.duration > 0 {
                TimelineView(.periodic(from: .now, by: 1)) { context in
                    let elapsed = scrubbing ?? snapshot.elapsedTime(
                        at: snapshot.playbackState.isPlaying ? context.date : snapshot.updatedAt
                    )
                    VStack(spacing: 2) {
                        Slider(value: Binding(get: { elapsed }, set: { scrubbing = $0 }),
                               in: 0...max(snapshot.duration, 1)) { editing in
                            if !editing, let target = scrubbing {
                                model.nowPlayingSeek(to: target)
                                scrubbing = nil
                            }
                        }.controlSize(.small)
                        HStack {
                            Text(Self.format(elapsed))
                            Spacer()
                            Text("-" + Self.format(max(0, snapshot.duration - elapsed)))
                        }
                        .font(.system(size: 10).monospacedDigit())
                        .foregroundStyle(.secondary)
                    }
                }
            }

            if hasAnyPlayer {
                transportControls
            } else {
                Button(action: model.openAndPlayYouTubeMusic) {
                    Label("Открыть YouTube Music и воспроизвести", systemImage: "play.circle.fill")
                        .font(.system(size: 11, weight: .semibold))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 7)
                        .padding(.horizontal, 10)
                        .background(NotchPalette.accent.opacity(0.24), in: RoundedRectangle(cornerRadius: 10))
                        .overlay(
                            RoundedRectangle(cornerRadius: 10)
                                .strokeBorder(NotchPalette.accent.opacity(0.45), lineWidth: 0.75)
                        )
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Открыть YouTube Music и воспроизвести")
            }

            if isRemoteSpeaker {
                HomeAssistantVolumeBar(store: homeAssistant)
            } else {
                MusicHandoffButton(
                    store: homeAssistant,
                    hasLocalTrack: model.localNowPlayingSnapshot != nil || tabSnapshot?.title != nil
                ) { entityId in
                    model.handoffCurrentTrackToHomeAssistant(entityId: entityId)
                }
            }

            Divider().opacity(0.25)

            if isRemoteSpeaker {
                DockMusicHomeAssistantSection(homeAssistant: homeAssistant, showsQueue: $showsQueue)
            } else {
                youTubeBar
                if showsQueue, let queue = tabSnapshot?.queue, !queue.isEmpty {
                    queueList(queue)
                }
            }
        }
        .padding(18)
        .frame(width: 288)
        .preferredColorScheme(.dark)
        .onAppear {
            youTubeMusic.setDockDetailsActive(true)
            if isRemoteSpeaker {
                Task { await homeAssistant.loadQueue() }
            }
        }
        .onDisappear { youTubeMusic.setDockDetailsActive(false) }
    }

    private var transportControls: some View {
        HStack(spacing: 24) {
            Button(action: previousTrack) { Image(systemName: "backward.fill") }
                .accessibilityLabel("Предыдущий трек")
            Button(action: togglePlayPause) {
                Image(systemName: isPlaying ? "pause.fill" : "play.fill")
                    .font(.system(size: 22))
                    .frame(width: 28)
                    .contentTransition(.symbolEffect(.replace))
            }
            .accessibilityLabel(isPlaying ? "Пауза" : "Воспроизвести")
            Button(action: nextTrack) { Image(systemName: "forward.fill") }
                .accessibilityLabel("Следующий трек")
        }
        .font(.system(size: 16))
        .buttonStyle(.plain)
    }

    private var youTubeBar: some View {
        VStack(spacing: 6) {
            HStack(spacing: 8) {
                Button { model.openYouTubeMusic() } label: {
                    Label("YouTube Music", systemImage: "safari")
                        .font(.system(size: 11, weight: .medium))
                        .padding(.horizontal, 9)
                        .padding(.vertical, 5)
                        .background(.white.opacity(0.08), in: Capsule())
                }
                .buttonStyle(.plain)
                .help("Открыть или переключиться на YouTube Music в Safari")

                Spacer(minLength: 0)

                if youTubeMusic.isControlEnabled {
                    if let tab = tabSnapshot {
                        Button { youTubeMusic.perform(.toggleLike) } label: {
                            Image(systemName: tab.likeStatus == .liked ? "hand.thumbsup.fill" : "hand.thumbsup")
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(tab.likeStatus == .liked ? NotchPalette.accent : .white.opacity(0.85))
                                .frame(width: 28, height: 28)
                                .background(.white.opacity(0.08), in: Circle())
                        }
                        .buttonStyle(.plain)
                        .disabled(youTubeMusic.isBusy)
                        .accessibilityLabel("Нравится в YouTube Music")
                        .help("Нравится в YouTube Music")

                        if !tab.queue.isEmpty {
                            Button { showsQueue.toggle() } label: {
                                Image(systemName: "list.bullet")
                                    .font(.system(size: 12, weight: .semibold))
                                    .foregroundStyle(showsQueue ? NotchPalette.accent : .white.opacity(0.85))
                                    .frame(width: 28, height: 28)
                                    .background(.white.opacity(0.08), in: Circle())
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("Очередь YouTube Music")
                            .help("Очередь YouTube Music")
                        }
                    } else if case .loading = youTubeMusic.state {
                        ProgressView().controlSize(.mini)
                    }
                } else {
                    Button { youTubeMusic.isControlEnabled = true } label: {
                        Label("Лайк и очередь", systemImage: "hand.thumbsup")
                            .font(.system(size: 10, weight: .medium))
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 5)
                            .background(.white.opacity(0.06), in: Capsule())
                    }
                    .buttonStyle(.plain)
                    .help("Включить управление вкладкой Safari (очередь и лайки)")
                }
            }

            if let hint = youTubeStatusHint {
                Text(hint)
                    .font(.system(size: 10))
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private var youTubeStatusHint: String? {
        if let message = youTubeMusic.statusMessage { return message }
        guard youTubeMusic.isControlEnabled else { return nil }
        switch youTubeMusic.state {
        case .javaScriptFromAppleEventsDisabled:
            return "Включите в Safari: Разработка → Разрешить JavaScript из событий Apple."
        case .automationPermissionRequired:
            return "Разрешите NooL App автоматизацию Safari в Системных настройках."
        default:
            return nil
        }
    }

    private func queueList(_ queue: [YouTubeMusicQueueItem]) -> some View {
        ScrollView {
            LazyVStack(spacing: 2) {
                ForEach(queue.prefix(15)) { item in
                    Button { youTubeMusic.perform(.playQueueItem(index: item.index)) } label: {
                        HStack(spacing: 6) {
                            Image(systemName: item.isSelected ? "speaker.wave.2.fill" : "play.fill")
                                .font(.system(size: 8))
                                .foregroundStyle(item.isSelected ? NotchPalette.accent : .secondary)
                                .frame(width: 14)
                            VStack(alignment: .leading, spacing: 1) {
                                Text(item.title)
                                    .font(.system(size: 11, weight: item.isSelected ? .semibold : .regular))
                                    .lineLimit(1)
                                if !item.artist.isEmpty {
                                    Text(item.artist)
                                        .font(.system(size: 9))
                                        .foregroundStyle(.secondary)
                                        .lineLimit(1)
                                }
                            }
                            Spacer(minLength: 4)
                            if let duration = item.duration {
                                Text(duration)
                                    .font(.system(size: 9, design: .monospaced))
                                    .foregroundStyle(.secondary)
                            }
                        }
                        .padding(.horizontal, 6)
                        .padding(.vertical, 4)
                        .background(
                            item.isSelected ? NotchPalette.accent.opacity(0.14) : .clear,
                            in: RoundedRectangle(cornerRadius: 7)
                        )
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .disabled(youTubeMusic.isBusy)
                }
            }
        }
        .frame(maxHeight: 140)
    }

    private func togglePlayPause() {
        if snapshot != nil || isRemoteSpeaker {
            model.nowPlayingTogglePlayPause()
        } else {
            youTubeMusic.perform(.togglePlayPause)
        }
    }

    private func nextTrack() {
        if snapshot != nil || isRemoteSpeaker {
            model.nowPlayingNextTrack()
        } else {
            youTubeMusic.perform(.nextTrack)
        }
    }

    private func previousTrack() {
        if snapshot != nil || isRemoteSpeaker {
            model.nowPlayingPreviousTrack()
        } else {
            youTubeMusic.perform(.previousTrack)
        }
    }

    static func format(_ seconds: TimeInterval) -> String {
        let total = max(0, Int(seconds.rounded(.down)))
        return String(format: "%d:%02d", total / 60, total % 60)
    }
}
