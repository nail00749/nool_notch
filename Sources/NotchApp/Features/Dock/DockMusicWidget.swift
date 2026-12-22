import AppKit
import SwiftUI

/// Dock music tile: artwork with a live equalizer while playing, play/pause on hover,
/// scroll to change tracks, a progress line, and a details popover with seeking.
struct DockMusicWidget: View {
    @ObservedObject var model: NotchViewModel
    let span: Int
    let interactionChanged: (Bool) -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var showsDetails = false
    @State private var artworkImage: NSImage?
    @State private var hovered = false

    static let showDetails = Notification.Name("nool.dock.music.showDetails")

    private var snapshot: NowPlayingSnapshot? { model.nowPlayingSnapshot }
    private var isPlaying: Bool { snapshot?.playbackState.isPlaying == true }
    private var isRemoteSpeaker: Bool { model.homeAssistantMusic.isUsingHomeAssistantTarget }

    var body: some View {
        HStack(spacing: 9) {
            artworkControl
            if span > 1 {
                VStack(alignment: .leading, spacing: 2) {
                    VStack(alignment: .leading, spacing: 1) {
                        DockMarqueeText(
                            text: snapshot?.title ?? (isRemoteSpeaker ? model.homeAssistantMusic.activeTargetName : "Музыка"),
                            font: .system(size: 11, weight: .semibold),
                            isActive: isPlaying && !reduceMotion
                        )
                        Text(
                            snapshot?.artist
                                ?? (isRemoteSpeaker ? (model.homeAssistantMusic.activePlayer?.stateDisplayText ?? "Ожидание") : "Ничего не играет")
                        ).lineLimit(1)
                            .font(.system(size: 10)).foregroundStyle(.white.opacity(0.56))
                    }.frame(maxWidth: .infinity, alignment: .leading)
                        .dockTapTarget("Подробнее о треке") { showsDetails = true }
                    HStack(spacing: 6) {
                        if snapshot == nil && !isRemoteSpeaker {
                            DockYouTubeQuickPlayButton(action: model.openAndPlayYouTubeMusic)
                        } else {
                            DockMusicTransportControls(model: model, isPlaying: isPlaying,
                                                       isEnabled: snapshot != nil || isRemoteSpeaker, compact: span == 2)
                            if span > 2, let snapshot, snapshot.duration > 0 {
                                DockMusicProgressLine(snapshot: snapshot)
                            }
                        }
                    }
                    // Two cells have no room beside the buttons, so progress sits below them.
                    if span == 2, let snapshot, snapshot.duration > 0 {
                        DockMusicProgressLine(snapshot: snapshot)
                    }
                }.frame(maxWidth: .infinity, alignment: .leading)
            }
        }.padding(.horizontal, span > 1 ? 8 : 0).dockWidgetSurface()
            .background(DockScrollWheelReader { delta in
                guard snapshot != nil else { return }
                // Like scrolling a playlist: down or right moves forward.
                if delta > 0 { model.nowPlayingNextTrack() } else { model.nowPlayingPreviousTrack() }
            })
            .onHover { hovered = $0 }
            .help(snapshot.map { "\($0.title) — \($0.artist)\nПрокрутка: переключить трек" } ?? "Музыка")
            .onChange(of: snapshot?.artworkData, initial: true) { _, data in
                artworkImage = data.flatMap { NSImage(data: $0) }
            }
            // The cell's menu (width, removal) belongs to DockView; it adds the player items
            // and asks for details through this notification.
            .onReceive(NotificationCenter.default.publisher(for: DockMusicWidget.showDetails)) { _ in
                showsDetails = true
            }
            .dockPopover(isPresented: $showsDetails, arrowEdge: .top) {
                DockMusicDetails(
                    model: model,
                    youTubeMusic: model.youTubeMusic,
                    homeAssistant: model.homeAssistantMusic,
                    artwork: artworkImage
                )
                    .onAppear { interactionChanged(true) }.onDisappear { interactionChanged(false) }
            }
    }

    /// Artwork with the equalizer badge; hovering shows play/pause, a click toggles playback.
    private var artworkControl: some View {
        DockMusicArtwork(image: artworkImage, size: 42)
            .overlay(alignment: .topTrailing) {
                if isRemoteSpeaker, !hovered {
                    Image(systemName: "hifispeaker.fill")
                        .font(.system(size: 7.5, weight: .bold))
                        .foregroundStyle(.white)
                        .padding(3)
                        .background(NotchPalette.accent.opacity(0.85), in: Circle())
                        .padding(2)
                        .transition(.opacity)
                }
            }
            .overlay(alignment: .bottomLeading) {
                if snapshot != nil, !hovered {
                    DockEqualizerView(isPlaying: isPlaying && !reduceMotion)
                        .frame(width: 14, height: 11)
                        .padding(3)
                        .background(.black.opacity(0.55), in: RoundedRectangle(cornerRadius: 4))
                        .padding(3)
                        .transition(.opacity)
                }
            }
            .overlay {
                if hovered, snapshot != nil {
                    ZStack {
                        RoundedRectangle(cornerRadius: 9).fill(.black.opacity(0.45))
                        Image(systemName: isPlaying ? "pause.fill" : "play.fill")
                            .font(.system(size: 17, weight: .semibold))
                            .contentTransition(.symbolEffect(.replace))
                    }.transition(.opacity)
                }
            }
            .scaleEffect(isPlaying && !reduceMotion ? 1 : 0.94)
            .animation(reduceMotion ? nil : .spring(response: 0.3, dampingFraction: 0.7), value: isPlaying)
            .animation(.easeOut(duration: 0.15), value: hovered)
            .dockTapTarget(snapshot == nil ? "Информация о музыке" : (isPlaying ? "Пауза" : "Воспроизвести")) {
                if snapshot == nil { showsDetails = true } else { model.nowPlayingTogglePlayPause() }
            }
    }
}

struct DockMusicArtwork: View {
    let image: NSImage?
    let size: CGFloat

    var body: some View {
        Group {
            if let image {
                Image(nsImage: image).resizable().scaledToFill()
            } else {
                Image(systemName: "music.note").font(.system(size: size * 0.52))
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(.white.opacity(0.07))
            }
        }.frame(width: size, height: size).clipShape(RoundedRectangle(cornerRadius: size * 0.21))
    }
}

private struct DockYouTubeQuickPlayButton: View {
    let action: () -> Void

    var body: some View {
        HStack(spacing: 4) {
            Image(systemName: "play.fill")
                .font(.system(size: 8, weight: .bold))
            Text("YT Music")
                .font(.system(size: 9, weight: .semibold))
                .lineLimit(1)
        }
        .foregroundStyle(.white.opacity(0.92))
        .padding(.horizontal, 7)
        .padding(.vertical, 3)
        .background(NotchPalette.accent.opacity(0.32), in: Capsule())
        .overlay(Capsule().strokeBorder(NotchPalette.accent.opacity(0.55), lineWidth: 0.75))
        .dockTapTarget("Открыть YouTube Music и воспроизвести", action: action)
    }
}

/// Previous / play-pause / next row for widgets two or three cells wide.
private struct DockMusicTransportControls: View {
    @ObservedObject var model: NotchViewModel
    let isPlaying: Bool
    let isEnabled: Bool
    let compact: Bool

    var body: some View {
        HStack(spacing: compact ? 0 : 2) {
            button("backward.fill", label: "Предыдущий трек", size: 9, action: model.nowPlayingPreviousTrack)
            button(isPlaying ? "pause.fill" : "play.fill", label: isPlaying ? "Пауза" : "Воспроизвести",
                   size: 12, action: model.nowPlayingTogglePlayPause)
            button("forward.fill", label: "Следующий трек", size: 9, action: model.nowPlayingNextTrack)
        }.opacity(isEnabled ? 1 : 0.35)
    }

    private func button(_ symbol: String, label: String, size: CGFloat, action: @escaping () -> Void) -> some View {
        Image(systemName: symbol)
            .font(.system(size: size, weight: .semibold))
            .contentTransition(.symbolEffect(.replace))
            .frame(width: compact ? 21 : 22, height: compact ? 15 : 18)
            .dockTapTarget(label) { if isEnabled { action() } }
    }
}
