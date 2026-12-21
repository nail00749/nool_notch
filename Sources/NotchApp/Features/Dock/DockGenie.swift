import AppKit
import QuartzCore

/// Hosts the Dock content so its layer can be warped as a whole while the window frame
/// stays put (`DockWindowCoordinator` owns the frame).
final class DockGenieContainerView: NSView {
    init(content: NSView) {
        super.init(frame: .zero)
        wantsLayer = true
        content.frame = bounds
        content.autoresizingMask = [.width, .height]
        addSubview(content)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }
}

/// Genie-style show and hide for the Dock: the strip funnels smoothly into the screen edge
/// it lives on, forming a crisp trapezoid that accelerates into the edge on hide and
/// blossoms back out on show. Everything runs as Core Animation on the render server,
/// so SwiftUI is not re-rendered per frame.
@MainActor
final class DockGenieAnimator {
    static let hideDuration: CFTimeInterval = 0.30
    static let showDuration: CFTimeInterval = 0.36
    private static let key = "nool.dock.genie"

    private struct TimingCurve {
        let c1x: Double, c1y: Double, c2x: Double, c2y: Double

        var caFunction: CAMediaTimingFunction {
            CAMediaTimingFunction(controlPoints: Float(c1x), Float(c1y), Float(c2x), Float(c2y))
        }

        /// Evaluates y(x) for the cubic Bezier timing curve using Newton-Raphson.
        func evaluate(at x: Double) -> Double {
            let clamped = min(1, max(0, x))
            if clamped == 0 || clamped == 1 { return clamped }
            var u = clamped
            for _ in 0..<5 {
                let bx = sample(u, p1: c1x, p2: c2x) - clamped
                let dx = derivative(u, p1: c1x, p2: c2x)
                guard abs(dx) > 1e-6 else { break }
                u = min(1, max(0, u - bx / dx))
            }
            return min(1, max(0, sample(u, p1: c1y, p2: c2y)))
        }

        private func sample(_ t: Double, p1: Double, p2: Double) -> Double {
            let inv = 1 - t
            return 3 * inv * inv * t * p1 + 3 * inv * t * t * p2 + t * t * t
        }

        private func derivative(_ t: Double, p1: Double, p2: Double) -> Double {
            let inv = 1 - t
            return 3 * inv * inv * p1 + 6 * inv * t * (p2 - p1) + 3 * t * t * (1 - p2)
        }
    }

    private static let showCurve = TimingCurve(c1x: 0.16, c1y: 1.0, c2x: 0.30, c2y: 1.0)
    private static let hideCurve = TimingCurve(c1x: 0.45, c1y: 0.0, c2x: 0.85, c2y: 0.35)

    private(set) var isHiding = false
    private var generation = 0
    private var activeFrom: CGFloat?
    private var activeTo: CGFloat?
    private var activeStartTime: CFTimeInterval = 0
    private var activeDuration: CFTimeInterval = 0
    private var activeCurve: TimingCurve = showCurve

    /// Pre-positions the layer in the hidden state before `orderFrontRegardless()` so the
    /// first rendered frame never flashes at full opacity.
    func prepareHidden(_ view: NSView?, position: DockPosition, animated: Bool) {
        guard animated, let view, let layer = view.layer else { return }
        view.layoutSubtreeIfNeeded()
        let size = view.bounds.size
        let anchor = CGPoint(x: layer.anchorPoint.x * size.width, y: layer.anchorPoint.y * size.height)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        layer.removeAnimation(forKey: Self.key)
        layer.sublayerTransform = Self.transform(
            progress: 1, size: size, position: position, anchor: anchor, flipped: view.isFlipped
        )
        layer.opacity = 0
        CATransaction.commit()
        clearActiveTracking()
    }

    /// Shows from the collapsed state, or reverses a hide that is still running.
    func show(_ view: NSView?, position: DockPosition, animated: Bool) {
        generation += 1
        let token = generation
        isHiding = false
        guard let layer = view?.layer, let view else { clearActiveTracking(); return }
        guard animated else { reset(layer); return }
        view.layoutSubtreeIfNeeded()
        let from = currentProgress(layer) ?? 1
        guard from > 0.001 else { reset(layer); return }
        run(layer, view: view, position: position, from: from, to: 0,
            duration: Self.showDuration * Double(from), curve: Self.showCurve) { [weak self] in
            guard let self, self.generation == token else { return }
            self.clearActiveTracking()
        }
    }

    /// Collapses into the edge, then calls `completion` unless a show or reset came first.
    func hide(_ view: NSView?, position: DockPosition, animated: Bool, completion: @escaping () -> Void) {
        guard !isHiding else { return }
        generation += 1
        let token = generation
        guard animated, let view, let layer = view.layer else {
            clearActiveTracking()
            completion()
            return
        }
        view.layoutSubtreeIfNeeded()
        isHiding = true
        let from = currentProgress(layer) ?? 0
        run(layer, view: view, position: position, from: from, to: 1,
            duration: Self.hideDuration * Double(1 - from), curve: Self.hideCurve) { [weak self] in
            guard let self, self.generation == token else { return }
            self.isHiding = false
            self.clearActiveTracking()
            completion()
            // The window is gone; leave the layer ready for an instant show.
            self.reset(layer)
        }
    }

    /// Cancels any animation, e.g. when the Dock is disabled or the Mac sleeps.
    func cancel(_ view: NSView?) {
        generation += 1
        isHiding = false
        clearActiveTracking()
        if let layer = view?.layer { reset(layer) }
    }

    private func clearActiveTracking() {
        activeFrom = nil
        activeTo = nil
        activeStartTime = 0
        activeDuration = 0
    }

    private func currentProgress(_ layer: CALayer) -> CGFloat? {
        guard layer.animation(forKey: Self.key) != nil,
              let from = activeFrom, let to = activeTo, activeDuration > 0 else { return nil }
        let elapsed = max(0, CACurrentMediaTime() - activeStartTime)
        let eased = activeCurve.evaluate(at: elapsed / activeDuration)
        return min(1, max(0, from + (to - from) * CGFloat(eased)))
    }

    private func run(_ layer: CALayer, view: NSView, position: DockPosition, from: CGFloat, to: CGFloat,
                     duration: CFTimeInterval, curve: TimingCurve, completion: @escaping () -> Void) {
        let size = view.bounds.size
        let anchor = CGPoint(x: layer.anchorPoint.x * size.width, y: layer.anchorPoint.y * size.height)
        let flipped = view.isFlipped
        func transform(_ value: CGFloat) -> CATransform3D {
            Self.transform(progress: value, size: size, position: position, anchor: anchor, flipped: flipped)
        }
        func opacity(_ value: CGFloat) -> Float {
            Self.opacity(progress: value)
        }
        let actualDuration = max(0.06, duration)
        activeFrom = from
        activeTo = to
        activeStartTime = CACurrentMediaTime()
        activeDuration = actualDuration
        activeCurve = curve

        // Dense keyframes keep the genie funnel silky-smooth on 120 Hz ProMotion displays.
        let steps = 36
        let values = (0...steps).map { step -> CGFloat in from + (to - from) * CGFloat(step) / CGFloat(steps) }
        let warp = CAKeyframeAnimation(keyPath: "sublayerTransform")
        warp.values = values.map { NSValue(caTransform3D: transform($0)) }
        let fade = CAKeyframeAnimation(keyPath: "opacity")
        fade.values = values.map { opacity($0) }
        let group = CAAnimationGroup()
        group.animations = [warp, fade]
        group.duration = actualDuration
        group.timingFunction = curve.caFunction
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        CATransaction.setCompletionBlock(completion)
        layer.sublayerTransform = transform(to)
        layer.opacity = opacity(to)
        layer.add(group, forKey: Self.key)
        CATransaction.commit()
    }

    private func reset(_ layer: CALayer) {
        clearActiveTracking()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        layer.removeAnimation(forKey: Self.key)
        layer.sublayerTransform = CATransform3DIdentity
        layer.opacity = 1
        CATransaction.commit()
    }

    /// Keeps the genie silhouette crisp while funneling, then fades cleanly as it enters the edge.
    nonisolated static func opacity(progress: CGFloat) -> Float {
        let t = min(1, max(0, Double(progress)))
        guard t > 0.45 else { return 1 }
        let fade = (t - 0.45) / 0.55
        return Float(max(0, 1 - fade * fade))
    }

    /// The genie warp at `progress` (0 shown, 1 collapsed) in the layer's own coordinates, where
    /// `anchor` is the layer's anchor point in points.
    nonisolated static func transform(progress: CGFloat, size: CGSize, position: DockPosition,
                                      anchor: CGPoint, flipped: Bool) -> CATransform3D {
        let t = min(1, max(0, progress))
        guard t > 0, size.width > 0, size.height > 0 else { return CATransform3DIdentity }
        // Two-phase genie feel: the funnel forms early while the pull into the edge accelerates.
        let funnel = CGFloat(pow(Double(t), 0.85))
        let suck = CGFloat(pow(Double(t), 1.35))
        let tilt = 0.78 * CGFloat(sin(min(1, Double(t) * 1.15) * .pi / 2)) // ~45° peak perspective
        // Pivot on the screen edge the Dock is attached to.
        let bottomY = flipped ? size.height : 0
        let pivot: CGPoint
        var scaleX: CGFloat = 1, scaleY: CGFloat = 1
        var slide = CGPoint.zero
        var rotation = CATransform3DIdentity
        switch position {
        case .bottom:
            pivot = CGPoint(x: size.width / 2, y: bottomY)
            scaleX = 1 - 0.72 * funnel
            scaleY = 1 - 0.35 * suck
            slide.y = (flipped ? 1 : -1) * size.height * 0.68 * suck
            // The far side tilts towards the viewer: wide away from the edge, narrow into it.
            rotation = CATransform3DMakeRotation(flipped ? -tilt : tilt, 1, 0, 0)
        case .left:
            pivot = CGPoint(x: 0, y: size.height / 2)
            scaleX = 1 - 0.35 * suck
            scaleY = 1 - 0.72 * funnel
            slide.x = -size.width * 0.68 * suck
            rotation = CATransform3DMakeRotation(-tilt, 0, 1, 0)
        case .right:
            pivot = CGPoint(x: size.width, y: size.height / 2)
            scaleX = 1 - 0.35 * suck
            scaleY = 1 - 0.72 * funnel
            slide.x = size.width * 0.68 * suck
            rotation = CATransform3DMakeRotation(tilt, 0, 1, 0)
        }
        let offset = CGPoint(x: pivot.x - anchor.x, y: pivot.y - anchor.y)
        var perspective = CATransform3DIdentity
        perspective.m34 = -1 / 340
        var result = CATransform3DMakeTranslation(-offset.x, -offset.y, 0)
        result = CATransform3DConcat(result, CATransform3DMakeScale(scaleX, scaleY, 1))
        result = CATransform3DConcat(result, rotation)
        result = CATransform3DConcat(result, perspective)
        result = CATransform3DConcat(result, CATransform3DMakeTranslation(offset.x + slide.x, offset.y + slide.y, 0))
        return result
    }
}
