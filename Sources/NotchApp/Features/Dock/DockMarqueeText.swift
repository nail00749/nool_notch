import AppKit
import QuartzCore
import SwiftUI

/// One-line label that scrolls like a ticker when the text does not fit.
/// It moves only while `isActive`; otherwise it is truncated in place.
struct DockMarqueeText: View {
    let text: String
    let font: Font
    let isActive: Bool
    static let gap: CGFloat = 28
    static let pointsPerSecond: CGFloat = 26
    static let pauseBetweenPasses: TimeInterval = 1.6

    static func overflows(textWidth: CGFloat, containerWidth: CGFloat) -> Bool {
        containerWidth > 0 && textWidth > containerWidth + 0.5
    }

    static func passDuration(textWidth: CGFloat) -> TimeInterval {
        TimeInterval((textWidth + gap) / pointsPerSecond)
    }

    var body: some View {
        // Keep SwiftUI's original font metrics and accessibility. Only the static labels
        // are hosted below; their translation and fade run on the render server.
        Text(text).font(font).lineLimit(1).hidden()
            .frame(maxWidth: .infinity, alignment: .leading)
            .overlay {
                DockMarqueeNativeText(text: text, font: font, isActive: isActive)
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(text)
    }
}

private struct DockMarqueeNativeText: NSViewRepresentable {
    let text: String
    let font: Font
    let isActive: Bool

    func makeNSView(context: Context) -> DockMarqueeNSView { DockMarqueeNSView() }
    func updateNSView(_ view: DockMarqueeNSView, context: Context) {
        view.configure(text: text, font: font, isActive: isActive)
    }
    static func dismantleNSView(_ view: DockMarqueeNSView, coordinator: ()) { view.stopAnimations() }
}

/// Retains static SwiftUI Text rendering while Core Animation moves its layers.
/// No SwiftUI state, display-link, Task loop, or per-frame layout is involved.
final class DockMarqueeNSView: DockMusicAnimationNSView {
    private let resting = NSHostingView(rootView: AnyView(EmptyView()))
    private let first = NSHostingView(rootView: AnyView(EmptyView()))
    private let second = NSHostingView(rootView: AnyView(EmptyView()))
    private let strip = NSView()
    private let fade = CAGradientLayer()
    private var text = ""
    private var font: Font = .body
    private var isActive = false
    private var titleWidth: CGFloat = 0
    private var animationSize: CGSize?
    static let translationKey = "marquee.translation"
    static let fadeKey = "marquee.fade"

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        layer?.masksToBounds = true
        strip.wantsLayer = true
        resting.sizingOptions = []
        // Full titles supply their intrinsic width once; the viewport itself never
        // participates in hosting-window sizing.
        first.sizingOptions = [.intrinsicContentSize]
        second.sizingOptions = [.intrinsicContentSize]
        addSubview(resting)
        addSubview(strip)
        strip.addSubview(first)
        strip.addSubview(second)
        fade.startPoint = CGPoint(x: 0, y: 0.5)
        fade.endPoint = CGPoint(x: 1, y: 0.5)
        fade.colors = [NSColor.black.cgColor, NSColor.black.cgColor, NSColor.black.cgColor, NSColor.clear.cgColor]
    }

    convenience init() { self.init(frame: .zero) }
    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    func configure(text: String, font: Font, isActive: Bool) {
        let labelsChanged = self.text != text || self.font != font
        let activityChanged = self.isActive != isActive
        guard labelsChanged || activityChanged else { return }
        self.text = text
        self.font = font
        self.isActive = isActive
        if labelsChanged {
            let label = Text(text).font(font).foregroundStyle(.white).lineLimit(1)
            resting.rootView = AnyView(label.truncationMode(.tail).frame(maxWidth: .infinity, alignment: .leading))
            first.rootView = AnyView(label.fixedSize())
            second.rootView = AnyView(label.fixedSize())
            first.layoutSubtreeIfNeeded()
            titleWidth = first.fittingSize.width
        }
        stopAnimations()
        needsLayout = true
    }

    override func layout() {
        super.layout()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        resting.frame = bounds
        strip.frame = CGRect(x: 0, y: 0, width: 2 * titleWidth + DockMarqueeText.gap, height: bounds.height)
        first.frame = CGRect(x: 0, y: 0, width: titleWidth, height: bounds.height)
        second.frame = CGRect(x: titleWidth + DockMarqueeText.gap, y: 0, width: titleWidth, height: bounds.height)
        fade.frame = bounds
        let width = max(bounds.width, 1)
        fade.locations = [0, NSNumber(value: Double(min(6 / width, 0.5))),
                          NSNumber(value: Double(max(1 - 10 / width, 0.5))), 1]
        CATransaction.commit()
        updateAnimation()
    }

    override func visibilityChanged() { updateAnimation() }

    override func stopAnimations() {
        strip.layer?.removeAnimation(forKey: Self.translationKey)
        fade.removeAnimation(forKey: Self.fadeKey)
        animationSize = nil
    }

    private func updateAnimation() {
        let scrolls = isActive && DockMarqueeText.overflows(textWidth: titleWidth, containerWidth: bounds.width)
        resting.isHidden = scrolls
        strip.isHidden = !scrolls
        layer?.mask = scrolls ? fade : nil
        guard scrolls && animationIsVisible else { stopAnimations(); return }
        guard animationSize != bounds.size else { return }
        stopAnimations()
        animationSize = bounds.size
        let duration = DockMarqueeText.passDuration(textWidth: titleWidth)
        let cycle = duration + DockMarqueeText.pauseBetweenPasses
        let pause = DockMarqueeText.pauseBetweenPasses / cycle
        let translation = CAKeyframeAnimation(keyPath: "transform.translation.x")
        translation.values = [0, 0, -(titleWidth + DockMarqueeText.gap)]
        translation.keyTimes = [0, NSNumber(value: pause), 1]
        translation.duration = cycle
        translation.repeatCount = .infinity
        translation.calculationMode = .linear
        let solid = NSColor.black.cgColor
        let clear = NSColor.clear.cgColor
        let restingColors = [solid, solid, solid, clear]
        let movingColors = [clear, solid, solid, clear]
        fade.colors = restingColors
        let edge = CAKeyframeAnimation(keyPath: "colors")
        edge.values = [restingColors, restingColors, movingColors, movingColors]
        edge.keyTimes = [0, NSNumber(value: pause), NSNumber(value: min(1, pause + 0.001)), 1]
        edge.duration = cycle
        edge.repeatCount = .infinity
        // One clock for text and mask keeps the leading fade solid during every pause.
        let begin = CACurrentMediaTime()
        translation.beginTime = strip.layer?.convertTime(begin, from: nil) ?? begin
        edge.beginTime = fade.convertTime(begin, from: nil)
        strip.layer?.add(translation, forKey: Self.translationKey)
        fade.add(edge, forKey: Self.fadeKey)
    }

    var marqueeAnimation: CAKeyframeAnimation? { strip.layer?.animation(forKey: Self.translationKey) as? CAKeyframeAnimation }
}
