import AppKit
import NoolCoolingCore
import SwiftUI

struct CoolingFanOverview: View {
    let fan: CoolingFan
    var selected = false

    private var fraction: Double {
        guard fan.currentRPM.isFinite, fan.maximumRPM.isFinite, fan.maximumRPM > 0 else { return 0 }
        return min(1, max(0, fan.currentRPM / fan.maximumRPM))
    }

    var body: some View {
        HStack(spacing: 13) {
            CoolingRotor(rpm: fan.currentRPM, fraction: fraction)
                .frame(width: 57, height: 57)
            VStack(alignment: .leading, spacing: 5) {
                HStack(spacing: 4) {
                    Text(CoolingPanel.fanName(fan)).font(.system(size: 12, weight: .semibold)).lineLimit(1)
                    Spacer(minLength: 0)
                    Text("\(Int((fraction * 100).rounded()))%")
                        .font(.system(size: 10)).monospacedDigit().foregroundStyle(.secondary)
                }
                HStack(alignment: .firstTextBaseline, spacing: 3) {
                    Text(CoolingPanel.rpm(fan.currentRPM)).font(.system(size: 24, weight: .medium, design: .rounded)).monospacedDigit()
                    Text("RPM").font(.system(size: 9, weight: .medium)).foregroundStyle(.secondary)
                }
                Text(CoolingPanel.modeTitle(fan.mode)).font(.system(size: 10)).foregroundStyle(fan.mode == .automatic ? Color.secondary : Color.teal)
            }
        }
        .padding(13)
        .frame(maxWidth: .infinity)
        .background(selected ? Color.teal.opacity(0.075) : NotchPalette.raised.opacity(0.5), in: RoundedRectangle(cornerRadius: 13))
        .overlay { RoundedRectangle(cornerRadius: 13).strokeBorder(selected ? Color.teal.opacity(0.45) : NotchPalette.separator.opacity(0.3), lineWidth: 1) }
        .help("Фактические обороты; процент от максимальной скорости вентилятора")
    }
}

struct CoolingRotor: NSViewRepresentable {
    let rpm: Double
    let fraction: Double
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeNSView(context: Context) -> CoolingRotorNSView { CoolingRotorNSView() }
    func updateNSView(_ view: CoolingRotorNSView, context: Context) { view.configure(rpm: rpm, fraction: fraction, reduceMotion: reduceMotion) }
    static func dismantleNSView(_ view: CoolingRotorNSView, coordinator: ()) { view.stopAnimations() }
}

final class CoolingRotorNSView: DockMusicAnimationNSView {
    private let track = CAShapeLayer()
    private let progress = CAShapeLayer()
    private let rotor = CAShapeLayer()
    private let hub = CAShapeLayer()
    private var rpm = 0.0
    private var fraction = 0.0
    private var reduceMotion = false
    private var animationDuration: Double?

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        track.fillColor = nil; track.lineWidth = 2
        progress.fillColor = nil; progress.lineWidth = 2; progress.lineCap = .round
        [track, progress, rotor, hub].forEach { layer?.addSublayer($0) }
        setAccessibilityElement(false)
    }
    convenience init() { self.init(frame: .zero) }
    @available(*, unavailable) required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    func configure(rpm: Double, fraction: Double, reduceMotion: Bool) {
        self.rpm = rpm.isFinite ? max(0, rpm) : 0
        self.fraction = min(1, max(0, fraction))
        self.reduceMotion = reduceMotion
        needsLayout = true
        updateAnimation()
    }
    override func layout() {
        super.layout()
        let side = min(bounds.width, bounds.height)
        let circle = CGRect(x: 2, y: 2, width: max(0, side - 4), height: max(0, side - 4))
        CATransaction.begin(); CATransaction.setDisableActions(true)
        track.frame = bounds; progress.frame = bounds
        let ring = CGPath(ellipseIn: circle, transform: nil)
        track.path = ring; track.strokeColor = NSColor.tertiaryLabelColor.withAlphaComponent(0.25).cgColor
        progress.path = ring; progress.strokeColor = NSColor.systemTeal.cgColor
        progress.transform = CATransform3DMakeRotation(-.pi / 2, 0, 0, 1)
        progress.strokeEnd = fraction
        let rotorSide = side * 0.54
        rotor.bounds = CGRect(x: 0, y: 0, width: rotorSide, height: rotorSide)
        rotor.position = .init(x: side / 2, y: side / 2)
        let center = CGPoint(x: rotorSide / 2, y: rotorSide / 2)
        let blade = CGMutablePath()
        for i in 0..<4 {
            var transform = CGAffineTransform(translationX: center.x, y: center.y).rotated(by: CGFloat(i) * .pi / 2)
            let petal = CGMutablePath()
            petal.move(to: .init(x: rotorSide * 0.04, y: rotorSide * 0.04))
            petal.addCurve(to: .init(x: rotorSide * 0.16, y: rotorSide * 0.43), control1: .init(x: -rotorSide * 0.10, y: rotorSide * 0.11), control2: .init(x: -rotorSide * 0.13, y: rotorSide * 0.35))
            petal.addCurve(to: .init(x: rotorSide * 0.12, y: rotorSide * 0.11), control1: .init(x: rotorSide * 0.33, y: rotorSide * 0.47), control2: .init(x: rotorSide * 0.38, y: rotorSide * 0.15))
            petal.closeSubpath()
            if let copy = petal.copy(using: &transform) { blade.addPath(copy) }
        }
        rotor.path = blade; rotor.fillColor = NSColor.systemTeal.withAlphaComponent(0.8).cgColor
        hub.frame = bounds; hub.path = CGPath(ellipseIn: .init(x: side / 2 - 3, y: side / 2 - 3, width: 6, height: 6), transform: nil)
        hub.fillColor = NSColor.systemTeal.cgColor
        CATransaction.commit()
        updateAnimation()
    }
    override func visibilityChanged() { updateAnimation() }
    override func stopAnimations() {
        if animationDuration != nil {
            let angle = (rotor.presentation() ?? rotor).value(forKeyPath: "transform.rotation.z") as? Double ?? 0
            CATransaction.begin(); CATransaction.setDisableActions(true)
            rotor.setValue(angle, forKeyPath: "transform.rotation.z")
            rotor.removeAnimation(forKey: "cooling.rotation")
            CATransaction.commit()
        }
        animationDuration = nil
    }

    /// Visually slow the physical rotation by 100× so individual blades remain
    /// readable: doubling the measured RPM doubles the displayed angular speed.
    static func rotationDuration(rpm: Double) -> Double? {
        guard rpm.isFinite, rpm > 0 else { return nil }
        return min(6, max(0.5, 6_000 / rpm))
    }

    private func updateAnimation() {
        guard animationIsVisible, !reduceMotion,
              let duration = Self.rotationDuration(rpm: rpm) else { stopAnimations(); return }
        // Ignore sensor noise, while retaining the current angle when speed changes.
        guard animationDuration.map({ abs($0 - duration) / $0 > 0.02 }) ?? true else { return }
        let angle = (rotor.presentation() ?? rotor).value(forKeyPath: "transform.rotation.z") as? Double ?? 0
        let rotation = CABasicAnimation(keyPath: "transform.rotation.z")
        rotation.fromValue = angle; rotation.toValue = angle + 2 * Double.pi
        rotation.duration = duration; rotation.repeatCount = .infinity
        rotation.timingFunction = .init(name: .linear)
        rotor.add(rotation, forKey: "cooling.rotation")
        animationDuration = duration
    }
}
