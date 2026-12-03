import AppKit
import AVFoundation
import SwiftUI

struct MediaQuickEditSection: View {
    @ObservedObject var store: FileActionStore
    @StateObject private var playerModel = MediaPreviewPlayerModel()

    private var isAudioMode: Bool {
        store.kind == .compressAudio || store.options.media.extractAudioOnly
    }

    private var showsEditingControls: Bool {
        store.kind == .quickEditVideo || store.kind == .compressAudio
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            if let summary = store.mediaSummary {
                mediaSummaryCard(summary)
            }

            if showsEditingControls, let summary = store.mediaSummary, summary.duration > 0.2 {
                trimCard(duration: summary.duration)
            }

            if store.kind == .quickEditVideo {
                videoTransformCard
            }

            if isAudioMode {
                audioCompressionCard
            } else {
                videoCompressionCard
            }
        }
        .onDisappear { playerModel.stop() }
    }

    private func mediaSummaryCard(_ summary: MediaAssetSummary) -> some View {
        HStack(spacing: 12) {
            ZStack {
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(Color.black.opacity(0.45))
                if let thumb = summary.thumbnail {
                    Image(nsImage: NSImage(cgImage: thumb, size: NSSize(width: thumb.width, height: thumb.height)))
                        .resizable()
                        .aspectRatio(contentMode: .fit)
                        .rotationEffect(.degrees(Double(store.options.media.normalizedRotationDegrees)))
                        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                        .padding(3)
                } else {
                    Image(systemName: summary.hasVideo ? "film" : "waveform")
                        .font(.system(size: 22, weight: .medium))
                        .foregroundStyle(NotchPalette.accent)
                }
            }
            .frame(width: 96, height: 60)

            VStack(alignment: .leading, spacing: 5) {
                Text(summary.url.lastPathComponent)
                    .font(.system(size: 12, weight: .semibold))
                    .lineLimit(1)
                HStack(spacing: 8) {
                    if let res = summary.formattedResolution {
                        metaBadge(res)
                    }
                    metaBadge(summary.formattedDuration)
                    if let size = summary.formattedSize {
                        metaBadge(size)
                    }
                }
            }
            Spacer(minLength: 0)

            if summary.duration > 0.1 {
                Button {
                    let end = store.options.media.trimEnd ?? summary.duration
                    playerModel.toggle(url: summary.url, start: store.options.media.trimStart, end: end)
                } label: {
                    Image(systemName: playerModel.isPlaying ? "stop.fill" : "play.fill")
                        .font(.system(size: 12, weight: .semibold))
                        .frame(width: 30, height: 30)
                        .background(NotchPalette.accent.opacity(0.16), in: Circle())
                        .foregroundStyle(NotchPalette.accent)
                }
                .buttonStyle(.plain)
                .help(playerModel.isPlaying ? "Остановить предпросмотр" : "Прослушать / просмотреть фрагмент")
                .accessibilityLabel(playerModel.isPlaying ? "Остановить предпросмотр" : "Воспроизвести фрагмент")
            }
        }
        .padding(12)
        .background(NotchPalette.raised.opacity(0.72), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }

    private func trimCard(duration: Double) -> some View {
        let effectiveEnd = min(duration, store.options.media.trimEnd ?? duration)
        let selectedLength = max(0, effectiveEnd - store.options.media.trimStart)
        let isTrimmed = store.options.media.trimStart > 0.05 || effectiveEnd < duration - 0.05

        return card(title: "Обрезка по времени", icon: "scissors") {
            HStack {
                Text("Фрагмент: \(MediaTimeFormat.string(from: selectedLength))")
                    .font(.system(size: 11, weight: .medium).monospacedDigit())
                    .foregroundStyle(NotchPalette.accent)
                Spacer()
                if isTrimmed {
                    Button("Весь ролик", action: store.resetMediaTrim)
                        .buttonStyle(.bordered)
                        .controlSize(.mini)
                }
            }

            HStack(spacing: 10) {
                Text("Начало")
                    .font(.system(size: 11))
                    .foregroundStyle(NotchPalette.secondary)
                    .frame(width: 52, alignment: .leading)
                Slider(value: trimStartBinding(duration: duration), in: 0...max(0.1, duration - 0.1))
                    .tint(NotchPalette.accent)
                Text(MediaTimeFormat.string(from: store.options.media.trimStart))
                    .font(.system(size: 11, weight: .semibold).monospacedDigit())
                    .frame(width: 56, alignment: .trailing)
            }

            HStack(spacing: 10) {
                Text("Конец")
                    .font(.system(size: 11))
                    .foregroundStyle(NotchPalette.secondary)
                    .frame(width: 52, alignment: .leading)
                Slider(value: trimEndBinding(duration: duration), in: 0.1...max(0.2, duration))
                    .tint(NotchPalette.accent)
                Text(MediaTimeFormat.string(from: effectiveEnd))
                    .font(.system(size: 11, weight: .semibold).monospacedDigit())
                    .frame(width: 56, alignment: .trailing)
            }
        }
    }

    private var videoTransformCard: some View {
        card(title: "Быстрая правка", icon: "wand.and.rays") {
            HStack(spacing: 10) {
                Text("Поворот")
                    .font(.system(size: 12))
                Spacer()
                if store.options.media.normalizedRotationDegrees != 0 {
                    metaBadge("\(store.options.media.normalizedRotationDegrees)°")
                }
                Button {
                    store.options.media.rotationDegrees -= 90
                } label: {
                    Label("−90°", systemImage: "rotate.left")
                }
                .buttonStyle(.bordered)
                .controlSize(.small)

                Button {
                    store.options.media.rotationDegrees += 90
                } label: {
                    Label("+90°", systemImage: "rotate.right")
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
            }

            HStack(spacing: 10) {
                Text("Скорость")
                    .font(.system(size: 12))
                Spacer()
                Picker("Скорость", selection: $store.options.media.playbackSpeed) {
                    Text("0.5×").tag(0.5)
                    Text("1×").tag(1.0)
                    Text("1.5×").tag(1.5)
                    Text("2×").tag(2.0)
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .frame(width: 220)
            }
        }
    }

    private var videoCompressionCard: some View {
        let presets: [VideoCompressionPreset] = store.kind == .quickEditVideo
            ? [.passthrough, .hevcHigh, .hd1080, .hd720, .compact480]
            : [.hevcHigh, .hd1080, .hd720, .compact480]

        return card(title: "Сжатие и формат видео", icon: "film") {
            Picker("Пресет", selection: $store.options.media.videoPreset) {
                ForEach(presets) { preset in
                    Text(preset.title).tag(preset)
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()

            Text(store.options.media.videoPreset.subtitle)
                .font(.system(size: 10))
                .foregroundStyle(NotchPalette.secondary)

            HStack(spacing: 14) {
                Picker("Формат", selection: $store.options.media.videoFormat) {
                    ForEach(VideoOutputFormat.allCases) { format in
                        Text(format.title).tag(format)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .frame(width: 120)

                Toggle("Убрать звук", isOn: $store.options.media.muteAudio)
                    .toggleStyle(.checkbox)
                    .font(.system(size: 12))

                Spacer(minLength: 0)

                Toggle("Только аудио (M4A)", isOn: $store.options.media.extractAudioOnly)
                    .toggleStyle(.checkbox)
                    .font(.system(size: 12))
            }
        }
    }

    private var audioCompressionCard: some View {
        card(title: "Сжатие аудио (AAC / M4A)", icon: "waveform") {
            Picker("Битрейт", selection: $store.options.media.audioBitrate) {
                ForEach(AudioBitratePreset.allCases) { preset in
                    Text(preset.shortTitle).tag(preset)
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()

            HStack {
                Text(store.options.media.audioBitrate.title)
                    .font(.system(size: 10))
                    .foregroundStyle(NotchPalette.secondary)
                Spacer()
                if store.kind != .compressAudio {
                    Toggle("Только аудио (M4A)", isOn: $store.options.media.extractAudioOnly)
                        .toggleStyle(.checkbox)
                        .font(.system(size: 11))
                }
            }

            if store.kind == .compressAudio {
                HStack(spacing: 10) {
                    Text("Скорость")
                        .font(.system(size: 12))
                    Spacer()
                    Picker("Скорость", selection: $store.options.media.playbackSpeed) {
                        Text("0.5×").tag(0.5)
                        Text("1×").tag(1.0)
                        Text("1.5×").tag(1.5)
                        Text("2×").tag(2.0)
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    .frame(width: 220)
                }
            }
        }
    }

    private func trimStartBinding(duration: Double) -> Binding<Double> {
        Binding(
            get: { min(store.options.media.trimStart, max(0, duration - 0.1)) },
            set: { next in
                let clamped = min(max(0, next), max(0, duration - 0.1))
                store.options.media.trimStart = clamped
                let currentEnd = store.options.media.trimEnd ?? duration
                if currentEnd < clamped + 0.1 {
                    store.options.media.trimEnd = min(duration, clamped + 0.1)
                }
            }
        )
    }

    private func trimEndBinding(duration: Double) -> Binding<Double> {
        Binding(
            get: { min(duration, store.options.media.trimEnd ?? duration) },
            set: { next in
                let minEnd = min(duration, store.options.media.trimStart + 0.1)
                let clamped = min(duration, max(minEnd, next))
                store.options.media.trimEnd = clamped >= duration - 0.02 ? nil : clamped
            }
        )
    }

    private func metaBadge(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 10, weight: .semibold).monospacedDigit())
            .foregroundStyle(NotchPalette.secondary)
            .padding(.horizontal, 7)
            .padding(.vertical, 3)
            .background(NotchPalette.surface.opacity(0.72), in: Capsule())
    }

    private func card<Content: View>(
        title: String,
        icon: String,
        @ViewBuilder content: () -> Content
    ) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Label(title, systemImage: icon)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(NotchPalette.text)
            content()
        }
        .padding(14)
        .background(NotchPalette.raised.opacity(0.72), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }
}

@MainActor
private final class MediaPreviewPlayerModel: ObservableObject {
    @Published private(set) var isPlaying = false
    private var player: AVPlayer?
    private var stopTask: Task<Void, Never>?

    func toggle(url: URL, start: Double, end: Double) {
        if isPlaying {
            stop()
            return
        }
        let item = AVPlayerItem(url: url)
        let player = AVPlayer(playerItem: item)
        self.player = player
        let startTime = CMTime(seconds: max(0, start), preferredTimescale: 600)
        player.seek(to: startTime, toleranceBefore: .zero, toleranceAfter: .zero)
        player.play()
        isPlaying = true

        let playbackDuration = max(0.1, end - start)
        stopTask?.cancel()
        stopTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(playbackDuration))
            guard !Task.isCancelled else { return }
            self?.stop()
        }
    }

    func stop() {
        stopTask?.cancel()
        stopTask = nil
        player?.pause()
        player = nil
        isPlaying = false
    }
}
