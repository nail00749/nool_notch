import AppKit
import SwiftUI

struct DockMusicDetails: View {
    @ObservedObject var model: NotchViewModel
    let artwork: NSImage?
    @State private var scrubbing: Double?

    private var snapshot: NowPlayingSnapshot? { model.nowPlayingSnapshot }

    var body: some View {
        VStack(spacing: 12) {
            DockMusicArtwork(image: artwork, size: 120)
                .shadow(color: .black.opacity(0.35), radius: 10, y: 4)
            VStack(spacing: 3) {
                Text(snapshot?.title ?? "Ничего не играет").font(.headline).lineLimit(2).multilineTextAlignment(.center)
                Text(snapshot?.artist ?? "").foregroundStyle(.secondary).lineLimit(1)
                if let app = snapshot?.appName { Text(app).font(.caption).foregroundStyle(.tertiary) }
            }
            if let snapshot, snapshot.duration > 0 {
                TimelineView(.periodic(from: .now, by: 1)) { context in
                    let elapsed = scrubbing ?? snapshot.elapsedTime(at: snapshot.playbackState.isPlaying ? context.date : snapshot.updatedAt)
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
                        }.font(.system(size: 10).monospacedDigit()).foregroundStyle(.secondary)
                    }
                }
            }
            HStack(spacing: 28) {
                Button(action: model.nowPlayingPreviousTrack) { Image(systemName: "backward.fill") }
                    .accessibilityLabel("Предыдущий трек")
                Button(action: model.nowPlayingTogglePlayPause) {
                    Image(systemName: snapshot?.playbackState.isPlaying == true ? "pause.fill" : "play.fill")
                        .font(.system(size: 22)).frame(width: 28)
                        .contentTransition(.symbolEffect(.replace))
                }.accessibilityLabel(snapshot?.playbackState.isPlaying == true ? "Пауза" : "Воспроизвести")
                Button(action: model.nowPlayingNextTrack) { Image(systemName: "forward.fill") }
                    .accessibilityLabel("Следующий трек")
            }.font(.system(size: 16)).buttonStyle(.plain).disabled(snapshot == nil)
        }.padding(20).frame(width: 260).preferredColorScheme(.dark)
    }

    static func format(_ seconds: TimeInterval) -> String {
        let total = max(0, Int(seconds.rounded(.down)))
        return String(format: "%d:%02d", total / 60, total % 60)
    }
}
