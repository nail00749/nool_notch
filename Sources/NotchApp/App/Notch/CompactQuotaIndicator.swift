import AppKit
import SwiftUI

struct CompactWeeklyQuotaIndicator: View {
    let remainingRatio: Double?
    let providerName: String

    private var percentage: Int? {
        remainingRatio.map { ratio in
            Int((min(max(ratio, 0), 1) * 100).rounded())
        }
    }

    private var valueColor: Color {
        guard let remainingRatio else { return .white.opacity(0.34) }
        return remainingRatio < 0.2 ? .signalCoral : .signalMint
    }

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 3) {
            Text("7d")
                .font(.system(size: 8, weight: .semibold, design: .rounded))
                .foregroundStyle(.white.opacity(0.42))

            Text(percentage.map { "\($0)%" } ?? "--")
                .font(.system(size: 11, weight: .bold, design: .monospaced))
                .monospacedDigit()
                .foregroundStyle(valueColor)
        }
        .frame(maxHeight: .infinity)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilityLabel)
    }

    private var accessibilityLabel: String {
        if let percentage {
            return "Недельный лимит \(providerName): осталось \(percentage) процентов"
        }
        return "Недельный лимит \(providerName) недоступен"
    }
}

private struct CompactQuotaGradient: NSViewRepresentable {
    let primaryColor: Color
    let secondaryColor: Color
    let isAnimating: Bool
    let rotationsPerSecond: Double

    func makeNSView(context: Context) -> CompactQuotaGradientView {
        let view = CompactQuotaGradientView(frame: .zero)
        update(view)
        return view
    }

    func updateNSView(_ nsView: CompactQuotaGradientView, context: Context) {
        update(nsView)
    }

    static func dismantleNSView(_ nsView: CompactQuotaGradientView, coordinator: ()) {
        nsView.stopAnimating()
    }

    private func update(_ view: CompactQuotaGradientView) {
        view.update(
            primaryColor: NSColor(primaryColor).usingColorSpace(.deviceRGB) ?? .white,
            secondaryColor: NSColor(secondaryColor).usingColorSpace(.deviceRGB) ?? .white,
            isAnimating: isAnimating,
            rotationsPerSecond: rotationsPerSecond
        )
    }
}

final class CompactQuotaGradientView: NSView {
    private static let animationKey = "quotaGradientRotation"

    private let gradientLayer = CAGradientLayer()
    private var currentPrimaryColor: NSColor?
    private var currentSecondaryColor: NSColor?
    private var currentAnimationSpeed: Double?

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        layer?.masksToBounds = true

        gradientLayer.type = .conic
        gradientLayer.startPoint = CGPoint(x: 0.5, y: 0.5)
        gradientLayer.endPoint = CGPoint(x: 0.5, y: 0)
        gradientLayer.locations = [0, 0.5, 1]
        layer?.addSublayer(gradientLayer)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func layout() {
        super.layout()

        let side = hypot(bounds.width, bounds.height)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        gradientLayer.bounds = CGRect(x: 0, y: 0, width: side, height: side)
        gradientLayer.position = CGPoint(x: bounds.midX, y: bounds.midY)
        CATransaction.commit()
    }

    func update(
        primaryColor: NSColor,
        secondaryColor: NSColor,
        isAnimating: Bool,
        rotationsPerSecond: Double
    ) {
        if currentPrimaryColor != primaryColor || currentSecondaryColor != secondaryColor {
            currentPrimaryColor = primaryColor
            currentSecondaryColor = secondaryColor

            CATransaction.begin()
            CATransaction.setDisableActions(true)
            gradientLayer.colors = [
                primaryColor.cgColor,
                secondaryColor.cgColor,
                primaryColor.cgColor
            ]
            CATransaction.commit()
        }

        let animationSpeed = isAnimating ? min(max(rotationsPerSecond, 0.1), 1.5) : nil
        guard currentAnimationSpeed != animationSpeed else { return }
        currentAnimationSpeed = animationSpeed

        gradientLayer.removeAnimation(forKey: Self.animationKey)
        guard let animationSpeed else {
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            gradientLayer.transform = CATransform3DIdentity
            CATransaction.commit()
            return
        }

        let animation = CABasicAnimation(keyPath: "transform.rotation.z")
        animation.fromValue = 0
        animation.toValue = Double.pi * 2
        animation.duration = 1 / animationSpeed
        animation.repeatCount = .infinity
        gradientLayer.add(animation, forKey: Self.animationKey)
    }

    func stopAnimating() {
        gradientLayer.removeAnimation(forKey: Self.animationKey)
    }
}

struct CompactQuotaBorder: View {
    let remainingRatio: Double?
    let lineColor: Color
    let lineGradientColor: Color
    let lineMode: IndicatorColorMode
    let showsLine: Bool
    let pulsesLine: Bool
    let pulseIntensity: Double
    let pulseSpeed: Double
    let reduceMotion: Bool

    var body: some View {
        borderContent(glow: pulsesLine ? min(max(pulseIntensity, 0), 2) : 0)
    }

    @ViewBuilder
    private func borderContent(glow: Double) -> some View {
        ZStack {
            if showsLine {
                LowerNotchBorderShape(radius: NotchLayout.compactBottomRadius - 1)
                    .stroke(.white.opacity(0.11), lineWidth: 1)

                if let remainingRatio, remainingRatio > 0 {
                    let clampedRatio = min(max(remainingRatio, 0), 1)

                    progressStroke(
                        to: clampedRatio,
                        style: StrokeStyle(lineWidth: 2.5 + glow * 0.6)
                    )
                        .opacity(0.3 + glow * 0.12)
                        .blur(radius: 2.5 + glow * 0.8)

                    progressStroke(
                        to: clampedRatio,
                        style: StrokeStyle(
                            lineWidth: 1.6,
                            lineCap: .round,
                            lineJoin: .round
                        )
                    )
                        .opacity(0.78)
                        .shadow(
                            color: lineColor.opacity(0.35 + glow * 0.18),
                            radius: 3 + glow * 1.2
                        )
                        .animation(.easeInOut(duration: 0.25), value: remainingRatio)
                }
            }
        }
        .clipShape(
            UnevenRoundedRectangle(
                cornerRadii: RectangleCornerRadii(
                    topLeading: 0,
                    bottomLeading: NotchLayout.compactBottomRadius,
                    bottomTrailing: NotchLayout.compactBottomRadius,
                    topTrailing: 0
                ),
                style: .continuous
            )
        )
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    @ViewBuilder
    private func progressStroke(to ratio: Double, style: StrokeStyle) -> some View {
        let shape = LowerNotchBorderShape(radius: NotchLayout.compactBottomRadius - 1)

        if lineMode == .gradient {
            CompactQuotaGradient(
                primaryColor: lineColor,
                secondaryColor: lineGradientColor,
                isAnimating: pulsesLine && reduceMotion == false,
                rotationsPerSecond: pulseSpeed
            )
            .mask {
                shape
                    .trim(from: 0, to: ratio)
                    .stroke(style: style)
            }
        } else {
            shape
                .trim(from: 0, to: ratio)
                .stroke(lineColor, style: style)
        }
    }
}

private struct LowerNotchBorderShape: Shape {
    let radius: CGFloat

    func path(in rect: CGRect) -> Path {
        let insetRect = rect.insetBy(dx: 1, dy: 1)
        let radius = min(self.radius, min(insetRect.width, insetRect.height / 2))

        var path = Path()
        path.move(to: CGPoint(x: insetRect.minX, y: insetRect.minY))
        path.addLine(to: CGPoint(x: insetRect.minX, y: insetRect.maxY - radius))
        path.addQuadCurve(
            to: CGPoint(x: insetRect.minX + radius, y: insetRect.maxY),
            control: CGPoint(x: insetRect.minX, y: insetRect.maxY)
        )
        path.addLine(to: CGPoint(x: insetRect.maxX - radius, y: insetRect.maxY))
        path.addQuadCurve(
            to: CGPoint(x: insetRect.maxX, y: insetRect.maxY - radius),
            control: CGPoint(x: insetRect.maxX, y: insetRect.maxY)
        )
        path.addLine(to: CGPoint(x: insetRect.maxX, y: insetRect.minY))
        return path
    }
}
