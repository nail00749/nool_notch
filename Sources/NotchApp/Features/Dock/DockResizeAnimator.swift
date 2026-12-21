import AppKit
import QuartzCore

/// Drives smooth, display-refresh-synchronized frame updates when the Dock
/// grows or shrinks along its axis (e.g. an app opens, closes, or minimizes).
@MainActor
final class DockResizeAnimator: NSObject {
    static let duration: CFTimeInterval = 0.24

    private var displayLink: CADisplayLink?
    private var startTime: CFTimeInterval = 0
    private var startSize: CGSize = .zero
    private var targetFrame: CGRect = .zero
    private var position: DockPosition = .bottom
    private var onStep: ((CGRect, Bool) -> Void)?

    var isAnimating: Bool { displayLink != nil }

    func animate(
        in window: NSWindow,
        from startSize: CGSize,
        to targetFrame: CGRect,
        position: DockPosition,
        onStep: @escaping (CGRect, Bool) -> Void
    ) {
        cancel()
        self.startSize = startSize
        self.targetFrame = targetFrame
        self.position = position
        self.onStep = onStep
        startTime = CACurrentMediaTime()

        let link = window.displayLink(target: self, selector: #selector(handleTick(_:)))
        link.add(to: .main, forMode: .common)
        displayLink = link
    }

    func cancel() {
        displayLink?.invalidate()
        displayLink = nil
        onStep = nil
    }

    @objc private func handleTick(_ link: CADisplayLink) {
        let elapsed = max(0, CACurrentMediaTime() - startTime)
        let progress = min(1, elapsed / Self.duration)
        let eased = Self.easeOutCubic(progress)
        let size = CGSize(
            width: startSize.width + (targetFrame.width - startSize.width) * eased,
            height: startSize.height + (targetFrame.height - startSize.height) * eased
        )
        let origin = CGPoint(
            x: position.isVertical ? targetFrame.minX : targetFrame.midX - size.width / 2,
            y: position.isVertical ? targetFrame.midY - size.height / 2 : targetFrame.minY
        )
        let isFinal = progress >= 1
        let step = onStep
        if isFinal {
            cancel()
            step?(targetFrame, true)
        } else {
            step?(CGRect(origin: origin, size: size), false)
        }
    }

    nonisolated static func easeOutCubic(_ t: Double) -> CGFloat {
        let clamped = min(1, max(0, t))
        let inv = 1 - clamped
        return CGFloat(1 - inv * inv * inv)
    }
}
