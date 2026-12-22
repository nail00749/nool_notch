import SwiftUI

struct MusicSourcePickerStrip: View {
    @ObservedObject var store: HomeAssistantMediaStore
    let onSelectTarget: (MusicPlaybackTarget) -> Void
    var compact: Bool = false

    var body: some View {
        let players = store.enabledPlayers
        if !players.isEmpty {
            if players.count <= 2 && !compact {
                HStack(spacing: 4) {
                    sourceChip(
                        title: "Mac",
                        icon: "laptopcomputer",
                        isSelected: store.selectedTarget == .localMac,
                        isPlaying: false
                    ) {
                        onSelectTarget(.localMac)
                    }
                    ForEach(players) { player in
                        sourceChip(
                            title: player.friendlyName,
                            icon: player.isMusicAssistantPlayer ? "hifispeaker.2.fill" : "hifispeaker.fill",
                            isSelected: store.selectedTarget == .homeAssistant(entityId: player.entityId),
                            isPlaying: player.playbackState.isPlaying
                        ) {
                            onSelectTarget(.homeAssistant(entityId: player.entityId))
                        }
                    }
                }
            } else {
                Menu {
                    Button {
                        onSelectTarget(.localMac)
                    } label: {
                        Label("Mac (локально)", systemImage: store.selectedTarget == .localMac ? "checkmark" : "laptopcomputer")
                    }
                    Divider()
                    ForEach(players) { player in
                        let isSelected = store.selectedTarget == .homeAssistant(entityId: player.entityId)
                        Button {
                            onSelectTarget(.homeAssistant(entityId: player.entityId))
                        } label: {
                            Label(
                                "\(player.friendlyName) · \(player.stateDisplayText)",
                                systemImage: isSelected ? "checkmark" : "hifispeaker.fill"
                            )
                        }
                    }
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: store.isUsingHomeAssistantTarget ? "hifispeaker.fill" : "laptopcomputer")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(store.isUsingHomeAssistantTarget ? NotchPalette.accent : NotchPalette.text.opacity(0.85))
                        Text(store.activeTargetName)
                            .font(.system(size: 10.5, weight: .semibold))
                            .lineLimit(1)
                        Image(systemName: "chevron.up.chevron.down")
                            .font(.system(size: 8, weight: .semibold))
                            .foregroundStyle(.secondary)
                    }
                    .padding(.horizontal, 9)
                    .padding(.vertical, 5)
                    .background(
                        store.isUsingHomeAssistantTarget
                            ? NotchPalette.accent.opacity(0.18)
                            : Color.white.opacity(0.08),
                        in: Capsule()
                    )
                    .overlay(
                        Capsule().strokeBorder(
                            store.isUsingHomeAssistantTarget
                                ? NotchPalette.accent.opacity(0.45)
                                : Color.white.opacity(0.1),
                            lineWidth: 0.75
                        )
                    )
                }
                .menuStyle(.borderlessButton)
                .fixedSize()
                .accessibilityLabel("Выбор источника воспроизведения")
            }
        }
    }

    private func sourceChip(
        title: String,
        icon: String,
        isSelected: Bool,
        isPlaying: Bool,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 4) {
                Image(systemName: icon)
                    .font(.system(size: 10, weight: .semibold))
                Text(title)
                    .font(.system(size: 10.5, weight: .semibold))
                    .lineLimit(1)
                if isPlaying && !isSelected {
                    Circle()
                        .fill(NotchPalette.accent)
                        .frame(width: 5, height: 5)
                }
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 5)
            .foregroundStyle(isSelected ? Color.white : NotchPalette.text.opacity(0.72))
            .background(
                isSelected ? NotchPalette.accent.opacity(0.28) : Color.white.opacity(0.07),
                in: Capsule()
            )
            .overlay(
                Capsule().strokeBorder(
                    isSelected ? NotchPalette.accent.opacity(0.55) : Color.white.opacity(0.08),
                    lineWidth: 0.75
                )
            )
        }
        .buttonStyle(.plain)
    }
}

struct MusicHandoffButton: View {
    @ObservedObject var store: HomeAssistantMediaStore
    let hasLocalTrack: Bool
    let onHandoff: (String) -> Void

    var body: some View {
        let players = store.enabledPlayers
        if !players.isEmpty, hasLocalTrack, !store.isUsingHomeAssistantTarget {
            if players.count == 1, let target = players.first {
                Button {
                    onHandoff(target.entityId)
                } label: {
                    handoffLabel("На \(target.friendlyName)")
                }
                .buttonStyle(.plain)
                .disabled(store.isBusy)
                .help("Отправить текущий трек на \(target.friendlyName) через Music Assistant")
            } else {
                Menu {
                    ForEach(players) { player in
                        Button {
                            onHandoff(player.entityId)
                        } label: {
                            Label(player.friendlyName, systemImage: "hifispeaker.fill")
                        }
                    }
                } label: {
                    handoffLabel("На колонку")
                }
                .menuStyle(.borderlessButton)
                .fixedSize()
                .disabled(store.isBusy)
                .help("Отправить текущий трек на выбранную колонку")
            }
        }
    }

    private func handoffLabel(_ title: String) -> some View {
        HStack(spacing: 4) {
            Image(systemName: "airplayaudio")
                .font(.system(size: 10, weight: .semibold))
            Text(title)
                .font(.system(size: 10, weight: .semibold))
                .lineLimit(1)
        }
        .foregroundStyle(NotchPalette.accent)
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .background(NotchPalette.accent.opacity(0.16), in: Capsule())
        .overlay(Capsule().strokeBorder(NotchPalette.accent.opacity(0.35), lineWidth: 0.75))
    }
}

struct HomeAssistantVolumeBar: View {
    @ObservedObject var store: HomeAssistantMediaStore
    @State private var draggedVolume: Double?

    var body: some View {
        if let player = store.activePlayer, player.supportsVolume {
            let current = draggedVolume ?? player.volumeLevel ?? 0
            HStack(spacing: 8) {
                Button { store.toggleMute() } label: {
                    Image(systemName: volumeIcon(level: current, muted: player.isVolumeMuted))
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(player.isVolumeMuted ? NotchPalette.secondary : NotchPalette.text.opacity(0.85))
                        .frame(width: 20, height: 20)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(player.isVolumeMuted ? "Включить звук" : "Выключить звук")

                Slider(
                    value: Binding(
                        get: { current },
                        set: { draggedVolume = $0 }
                    ),
                    in: 0...1,
                    onEditingChanged: { editing in
                        if !editing, let target = draggedVolume {
                            draggedVolume = nil
                            store.setVolume(target)
                        }
                    }
                )
                .tint(NotchPalette.accent)
                .controlSize(.small)
                .accessibilityLabel("Громкость колонки")

                Text("\(Int((current * 100).rounded()))%")
                    .font(.system(size: 9.5, weight: .medium, design: .monospaced))
                    .foregroundStyle(NotchPalette.secondary)
                    .frame(width: 30, alignment: .trailing)
            }
        }
    }

    private func volumeIcon(level: Double, muted: Bool) -> String {
        if muted || level <= 0.01 { return "speaker.slash.fill" }
        if level < 0.35 { return "speaker.wave.1.fill" }
        if level < 0.7 { return "speaker.wave.2.fill" }
        return "speaker.wave.3.fill"
    }
}
