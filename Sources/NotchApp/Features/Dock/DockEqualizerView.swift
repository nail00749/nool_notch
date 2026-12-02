import AppKit
import QuartzCore
import SwiftUI

/// Equalizer bars animated by Core Animation on the render server: no SwiftUI updates
/// per frame. Paused, the bars settle low and stop.
struct DockEqualizerView: NSViewRepresentable {
    let isPlaying: Bool

    func makeNSView(context: Context) -> DockEqualizerNSView { DockEqualizerNSView() }

    func updateNSView(_ view: DockEqualizerNSView, context: Context) { view.isPlaying = isPlaying }
}

final class DockEqualizerNSView: NSView {
    static let barCount = 4
    /// Distinct periods so the bars never fall into step.
    static let periods: [CFTimeInterval] = [0.42, 0.57, 0.36, 0.49]
    private let bars: [CALayer] = (0..<DockEqualizerNSView.barCount).map { _ in CALayer() }

    var isPlaying = false {
        didSet { if isPlaying != oldValue { updateAnimations() } }
    }

    init() {
        super.init(frame: .zero)
        wantsLayer = true
        for bar in bars {
            bar.backgroundColor = NSColor.white.cgColor
            bar.anchorPoint = CGPoint(x: 0.5, y: 0)
            layer?.addSublayer(bar)
        }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func layout() {
        super.layout()
        let gap: CGFloat = 1.5
        let width = max(1, (bounds.width - gap * CGFloat(bars.count - 1)) / CGFloat(bars.count))
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for (index, bar) in bars.enumerated() {
            bar.bounds = CGRect(x: 0, y: 0, width: width, height: bounds.height)
            bar.position = CGPoint(x: CGFloat(index) * (width + gap) + width / 2, y: 0)
            bar.cornerRadius = width / 2
        }
        CATransaction.commit()
        updateAnimations()
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        updateAnimations()
    }

    private func updateAnimations() {
        let animate = isPlaying && window != nil
        for (index, bar) in bars.enumerated() {
            if animate {
                guard bar.animation(forKey: "eq") == nil else { continue }
                let pulse = CABasicAnimation(keyPath: "transform.scale.y")
                pulse.fromValue = 0.25
                pulse.toValue = 1
                pulse.duration = Self.periods[index % Self.periods.count]
                pulse.autoreverses = true
                pulse.repeatCount = .infinity
                pulse.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
                pulse.timeOffset = Double(index) * 0.13
                bar.add(pulse, forKey: "eq")
            } else {
                bar.removeAnimation(forKey: "eq")
                bar.transform = CATransform3DMakeScale(1, [0.35, 0.55, 0.3, 0.45][index % 4], 1)
            }
        }
        if animate {
            for bar in bars { bar.transform = CATransform3DIdentity }
        }
    }
}
