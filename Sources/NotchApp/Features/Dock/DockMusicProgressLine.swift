import AppKit
import QuartzCore
import SwiftUI

/// Smooth playback progress interpolated on the render server, without a TimelineView.
struct DockMusicProgressLine: NSViewRepresentable {
    let snapshot: NowPlayingSnapshot

    func makeNSView(context: Context) -> DockMusicProgressNSView { DockMusicProgressNSView() }
    func updateNSView(_ view: DockMusicProgressNSView, context: Context) {
        view.configure(snapshot: snapshot)
    }
    func sizeThatFits(_ proposal: ProposedViewSize, nsView: DockMusicProgressNSView, context: Context) -> CGSize? {
        CGSize(width: proposal.width ?? 0, height: 2.5)
    }
    static func dismantleNSView(_ view: DockMusicProgressNSView, coordinator: ()) { view.stopAnimations() }
}

final class DockMusicProgressNSView: DockMusicAnimationNSView {
    private let fill = CALayer()
    private var snapshot: NowPlayingSnapshot?
    static let progressKey = "playback.progress"

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        layer?.backgroundColor = NSColor.white.withAlphaComponent(0.15).cgColor
        layer?.masksToBounds = true
        fill.backgroundColor = NSColor.white.withAlphaComponent(0.75).cgColor
        fill.anchorPoint = CGPoint(x: 0, y: 0.5)
        layer?.addSublayer(fill)
        setAccessibilityElement(false)
    }

    convenience init() { self.init(frame: .zero) }
    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    func configure(snapshot: NowPlayingSnapshot) {
        guard self.snapshot != snapshot else { return }
        self.snapshot = snapshot
        updateAnimation()
    }

    override func layout() { super.layout(); updateAnimation() }
    override func visibilityChanged() { updateAnimation() }
    override func stopAnimations() { fill.removeAnimation(forKey: Self.progressKey) }

    private func updateAnimation() {
        guard let snapshot else { return }
        stopAnimations()
        let now = Date()
        let progress = snapshot.progress(at: now)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        layer?.cornerRadius = bounds.height / 2
        fill.cornerRadius = bounds.height / 2
        fill.position = CGPoint(x: 0, y: bounds.midY)
        fill.bounds = CGRect(x: 0, y: 0, width: bounds.width * progress, height: bounds.height)
        CATransaction.commit()
        // This functional time indicator remains accurate with Reduce Motion, as
        // before; only the decorative title/equalizer motion is disabled there.
        guard animationIsVisible, snapshot.playbackState.isPlaying,
              snapshot.playbackRate > 0, progress < 1, snapshot.duration > 0, bounds.width > 0 else { return }
        let remaining = (snapshot.duration - snapshot.elapsedTime(at: now)) / snapshot.playbackRate
        let animation = CABasicAnimation(keyPath: "bounds.size.width")
        animation.fromValue = bounds.width * progress
        animation.toValue = bounds.width
        animation.duration = remaining
        animation.timingFunction = CAMediaTimingFunction(name: .linear)
        animation.isRemovedOnCompletion = false
        animation.fillMode = .forwards
        fill.add(animation, forKey: Self.progressKey)
    }

    var progressAnimation: CABasicAnimation? { fill.animation(forKey: Self.progressKey) as? CABasicAnimation }
    var progressWidth: CGFloat { fill.bounds.width }
}
