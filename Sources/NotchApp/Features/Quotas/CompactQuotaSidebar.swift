import NotchCore
import SwiftUI

struct CompactQuotaEdgeTrigger: View {
    let edge: QuotaPanelEdge
    let onHover: (Bool) -> Void

    var body: some View {
        ZStack(alignment: edge == .left ? .leading : .trailing) {
            Color.clear

            Capsule(style: .continuous)
                .fill(NotchPalette.accent)
                .frame(
                    width: QuotaEdgePanelLayout.triggerIndicatorWidth,
                    height: QuotaEdgePanelLayout.triggerIndicatorHeight
                )
        }
        .contentShape(Rectangle())
        .onHover(perform: onHover)
        .accessibilityElement()
        .accessibilityLabel("Показать панель лимитов")
    }
}

struct CompactQuotaSidebar: View {
    @ObservedObject var model: NotchViewModel
    let edge: QuotaPanelEdge
    let onOpen: () -> Void
    let onPanelHover: (Bool) -> Void
    let onProviderHover: (String?) -> Void

    private var providers: [any QuotaProvider] {
        model.visibleQuotaProviders
    }

    var body: some View {
        VStack(spacing: 0) {
            ForEach(providers, id: \.id) { provider in
                providerButton(provider)
            }
        }
        .padding(.vertical, QuotaEdgePanelLayout.verticalPadding)
        .frame(
            width: QuotaEdgePanelLayout.railWidth,
            height: QuotaEdgePanelLayout.railSize(providerCount: providers.count).height
        )
        .background {
            ZStack {
                NativePanelBackground(material: .popover)
                QuotaEdgeWaveShape(edge: edge)
                    .fill(NotchPalette.surface.opacity(0.78))
            }
            .clipShape(QuotaEdgeWaveShape(edge: edge))
            .shadow(color: .black.opacity(0.34), radius: 12, x: edge == .left ? 5 : -5, y: 4)
        }
        .overlay {
            QuotaEdgeWaveShape(edge: edge)
                .stroke(NotchPalette.separator, lineWidth: 0.5)
        }
        .onHover(perform: onPanelHover)
        .onDisappear {
            onPanelHover(false)
            onProviderHover(nil)
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Панель лимитов")
    }

    private func providerButton(_ provider: any QuotaProvider) -> some View {
        let snapshot = model.snapshot(for: provider.id)
        let remainingRatio = preferredWindow(in: snapshot)?.remainingRatio
        let visuals = QuotaProviderVisuals(providerID: provider.id)

        return Button(action: onOpen) {
            VStack(spacing: 3) {
                ZStack {
                    Circle()
                        .stroke(
                            NotchPalette.track,
                            lineWidth: QuotaProviderRingStyle.trackLineWidth
                        )

                    if let remainingRatio {
                        Circle()
                            .trim(from: 0, to: min(max(remainingRatio, 0), 1))
                            .stroke(
                                visuals.color,
                                style: StrokeStyle(
                                    lineWidth: QuotaProviderRingStyle.activeLineWidth,
                                    lineCap: .round
                                )
                            )
                            .rotationEffect(.degrees(-90))
                            .shadow(
                                color: visuals.color.opacity(QuotaProviderRingStyle.glowOpacity),
                                radius: QuotaProviderRingStyle.glowRadius
                            )
                    }

                    QuotaProviderBrandIcon(
                        providerID: provider.id,
                        size: 15,
                        color: NotchPalette.text.opacity(0.9)
                    )
                }
                .frame(width: 34, height: 34)
                .contentShape(Circle())
                .onHover { isHovering in
                    onProviderHover(isHovering ? provider.id : nil)
                }

                Text(percentageText(remainingRatio))
                    .font(.system(size: 10, weight: .bold, design: .monospaced))
                    .monospacedDigit()
                    .foregroundStyle(NotchPalette.text.opacity(remainingRatio == nil ? 0.38 : 0.82))
            }
            .frame(width: 58, height: QuotaEdgePanelLayout.rowHeight)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .frame(
            width: QuotaEdgePanelLayout.railWidth,
            height: QuotaEdgePanelLayout.rowHeight,
            alignment: edge == .left ? .trailing : .leading
        )
        .accessibilityLabel(accessibilityLabel(
            providerName: provider.displayName,
            remainingRatio: remainingRatio
        ))
        .accessibilityHint("Открывает AI, Лимиты")
    }

    private func preferredWindow(in snapshot: QuotaSnapshot?) -> QuotaWindow? {
        guard let windows = snapshot?.windows else { return nil }
        return windows.first { $0.label == "7d" && $0.unit == .percentage }
            ?? windows.first { $0.label.hasSuffix("· 7d") && $0.unit == .percentage }
            ?? windows.first { $0.unit == .percentage }
    }

    private func percentageText(_ remainingRatio: Double?) -> String {
        remainingRatio.map { "\(Int((min(max($0, 0), 1) * 100).rounded()))%" } ?? "--"
    }

    private func accessibilityLabel(providerName: String, remainingRatio: Double?) -> String {
        guard let remainingRatio else { return "\(providerName): лимит недоступен" }
        return "\(providerName): осталось \(Int((remainingRatio * 100).rounded())) процентов"
    }
}

struct QuotaEdgeWaveShape: Shape {
    let edge: QuotaPanelEdge

    func path(in rect: CGRect) -> Path {
        let mirroredX: (CGFloat) -> CGFloat = { x in
            edge == .right ? x : rect.width - x
        }
        let edgeX = mirroredX(rect.width)
        let bodyX = mirroredX(1)
        let shoulderHeight = min(56, rect.height * 0.24)
        let topShoulderY = rect.minY + shoulderHeight
        let bottomShoulderY = rect.maxY - shoulderHeight
        var path = Path()

        path.move(to: CGPoint(x: edgeX, y: rect.minY))
        path.addCurve(
            to: CGPoint(x: bodyX, y: topShoulderY),
            control1: CGPoint(x: edgeX, y: rect.minY + shoulderHeight * 0.76),
            control2: CGPoint(x: bodyX, y: rect.minY + shoulderHeight * 0.38)
        )
        path.addLine(to: CGPoint(x: bodyX, y: bottomShoulderY))
        path.addCurve(
            to: CGPoint(x: edgeX, y: rect.maxY),
            control1: CGPoint(x: bodyX, y: rect.maxY - shoulderHeight * 0.38),
            control2: CGPoint(x: edgeX, y: rect.maxY - shoulderHeight * 0.76)
        )
        path.addLine(to: CGPoint(x: edgeX, y: rect.minY))
        path.closeSubpath()
        return path
    }
}
