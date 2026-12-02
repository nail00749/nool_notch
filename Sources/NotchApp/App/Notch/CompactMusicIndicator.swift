import AppKit
import SwiftUI

enum CompactMusicArtwork {
    static func image(from data: Data?) -> NSImage? {
        guard let data else { return nil }
        return NSImage(data: data)
    }
}

struct CompactMusicIndicator: View {
    let snapshot: NowPlayingSnapshot
    let reduceMotion: Bool

    var body: some View {
        HStack(spacing: 5) {
            CompactMusicArtworkView(data: snapshot.artworkData)

            CompactMusicActivityBars(
                isPlaying: snapshot.playbackState.isPlaying,
                reduceMotion: reduceMotion
            )
            .frame(width: 12, height: 14)
        }
        .frame(maxHeight: .infinity)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilityLabel)
    }

    private var accessibilityLabel: String {
        if snapshot.playbackState.isPlaying {
            "Сейчас играет: \(snapshot.title), \(snapshot.artist)"
        } else {
            "Музыка на паузе: \(snapshot.title), \(snapshot.artist)"
        }
    }
}

private struct CompactMusicArtworkView: View {
    let data: Data?

    var body: some View {
        Group {
            if let image = CompactMusicArtwork.image(from: data) {
                Image(nsImage: image)
                    .resizable()
                    .scaledToFill()
                    .overlay {
                        RoundedRectangle(cornerRadius: 4, style: .continuous)
                            .stroke(.white.opacity(0.14), lineWidth: 0.5)
                    }
            } else {
                Image(systemName: "music.note")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(Color.signalMint)
            }
        }
        .frame(width: 18, height: 18)
        .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
    }
}

private struct CompactMusicActivityBars: NSViewRepresentable {
    let isPlaying: Bool
    let reduceMotion: Bool

    func makeNSView(context: Context) -> CompactMusicActivityBarsView {
        let view = CompactMusicActivityBarsView(frame: .zero)
        view.update(isPlaying: isPlaying, reduceMotion: reduceMotion)
        return view
    }

    func updateNSView(_ nsView: CompactMusicActivityBarsView, context: Context) {
        nsView.update(isPlaying: isPlaying, reduceMotion: reduceMotion)
    }

    static func dismantleNSView(_ nsView: CompactMusicActivityBarsView, coordinator: ()) {
        nsView.stopAnimating()
    }
}

private final class CompactMusicActivityBarsView: NSView {
    private static let animationKey = "musicActivity"
    private static let pausedScales: [CGFloat] = [0.45, 0.72, 0.55]
    private static let playingScales: [[CGFloat]] = [
        [0.42, 1.0, 0.68, 0.42],
        [0.78, 0.46, 1.0, 0.78],
        [1.0, 0.72, 0.42, 1.0]
    ]

    private let barLayers = (0..<3).map { _ in CALayer() }
    private var currentState: (isPlaying: Bool, reduceMotion: Bool)?

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true

        for barLayer in barLayers {
            barLayer.cornerRadius = 1.25
            layer?.addSublayer(barLayer)
        }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func layout() {
        super.layout()

        let barWidth: CGFloat = 2.5
        let barHeight: CGFloat = 12
        let spacing: CGFloat = 2
        let contentWidth = barWidth * 3 + spacing * 2
        let originX = (bounds.width - contentWidth) / 2

        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for (index, barLayer) in barLayers.enumerated() {
            barLayer.bounds = CGRect(x: 0, y: 0, width: barWidth, height: barHeight)
            barLayer.position = CGPoint(
                x: originX + barWidth / 2 + CGFloat(index) * (barWidth + spacing),
                y: bounds.midY
            )
        }
        CATransaction.commit()
    }

    func update(isPlaying: Bool, reduceMotion: Bool) {
        guard currentState?.isPlaying != isPlaying || currentState?.reduceMotion != reduceMotion else {
            return
        }
        currentState = (isPlaying, reduceMotion)

        CATransaction.begin()
        CATransaction.setDisableActions(true)
        let color = NSColor(
            red: 0.37,
            green: 0.96,
            blue: 0.72,
            alpha: isPlaying ? 0.9 : 0.42
        ).cgColor

        for (index, barLayer) in barLayers.enumerated() {
            barLayer.backgroundColor = color
            barLayer.removeAnimation(forKey: Self.animationKey)

            if isPlaying, reduceMotion == false {
                barLayer.transform = CATransform3DIdentity
                barLayer.add(activityAnimation(for: index), forKey: Self.animationKey)
            } else {
                let scales = isPlaying ? Self.playingScales.map { $0[0] } : Self.pausedScales
                barLayer.transform = CATransform3DMakeScale(1, scales[index], 1)
            }
        }
        CATransaction.commit()
    }

    func stopAnimating() {
        barLayers.forEach { $0.removeAnimation(forKey: Self.animationKey) }
    }

    private func activityAnimation(for index: Int) -> CAKeyframeAnimation {
        let animation = CAKeyframeAnimation(keyPath: "transform.scale.y")
        animation.values = Self.playingScales[index]
        animation.keyTimes = [0, 0.33, 0.66, 1]
        animation.timingFunctions = Array(
            repeating: CAMediaTimingFunction(name: .easeInEaseOut),
            count: 3
        )
        animation.duration = 1.14
        animation.repeatCount = .infinity
        return animation
    }
}
