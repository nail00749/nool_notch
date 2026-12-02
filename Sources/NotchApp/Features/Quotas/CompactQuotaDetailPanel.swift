import NotchCore
import SwiftUI

struct CompactQuotaDetailPanel: View {
    @ObservedObject var model: NotchViewModel
    let providerID: String
    let edge: QuotaPanelEdge

    private var provider: (any QuotaProvider)? {
        model.visibleQuotaProviders.first { $0.id == providerID }
    }

    private var snapshot: QuotaSnapshot? {
        model.snapshot(for: providerID)
    }

    private var visuals: QuotaProviderVisuals {
        QuotaProviderVisuals(providerID: providerID)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                QuotaProviderBrandIcon(
                    providerID: providerID,
                    size: 13,
                    color: NotchPalette.text.opacity(0.9)
                )
                Text(provider?.displayName ?? snapshot?.providerName ?? "Лимит")
                    .font(.system(size: 11, weight: .semibold, design: .default))
                    .foregroundStyle(NotchPalette.text)
                Spacer(minLength: 4)
                Text(snapshot?.connection.label ?? "ОЖИДАНИЕ")
                    .font(.system(size: 7, weight: .bold, design: .monospaced))
                    .tracking(0.4)
                    .foregroundStyle(statusColor)
            }

            if let snapshot, snapshot.windows.isEmpty == false {
                LazyVGrid(
                    columns: [
                        GridItem(.flexible(), spacing: 8, alignment: .topLeading),
                        GridItem(.flexible(), spacing: 8, alignment: .topLeading)
                    ],
                    alignment: .leading,
                    spacing: 8
                ) {
                    ForEach(Array(snapshot.windows.prefix(4))) { window in
                        CompactQuotaHoverWindow(window: window, accent: visuals.color)
                    }
                }

                if snapshot.windows.count > 4 {
                    Text("Еще \(snapshot.windows.count - 4) — в полной панели")
                        .font(.system(size: 7, weight: .medium, design: .default))
                        .foregroundStyle(NotchPalette.secondary.opacity(0.72))
                }
            } else {
                Text(snapshot?.message ?? "Обновляю данные…")
                    .font(.system(size: 9, weight: .medium, design: .default))
                    .foregroundStyle(NotchPalette.secondary)
                    .lineLimit(2)
            }
        }
        .padding(.leading, edge == .left ? 16 : 10)
        .padding(.trailing, edge == .right ? 16 : 10)
        .padding(.vertical, 10)
        .frame(width: QuotaEdgePanelLayout.detailContentWidth)
        .fixedSize(horizontal: false, vertical: true)
        .background {
            ZStack {
                NativePanelBackground(material: .popover)
                QuotaDetailBubbleShape(edge: edge)
                    .fill(NotchPalette.surface.opacity(0.82))
            }
            .clipShape(QuotaDetailBubbleShape(edge: edge))
            .shadow(color: .black.opacity(0.40), radius: 12, y: 6)
        }
        .overlay {
            QuotaDetailBubbleShape(edge: edge)
                .stroke(NotchPalette.separator, lineWidth: 0.5)
        }
        .padding(QuotaEdgePanelLayout.detailShadowPadding)
        .frame(
            width: QuotaEdgePanelLayout.detailWindowSize.width,
            height: QuotaEdgePanelLayout.detailWindowSize.height
        )
        .accessibilityElement(children: .contain)
    }

    private var statusColor: Color {
        switch snapshot?.connection {
        case .live: .signalMint
        case .stale, .requiresAuthentication: .signalAmber
        case .unavailable, nil: NotchPalette.secondary.opacity(0.72)
        }
    }
}

private struct QuotaDetailBubbleShape: Shape {
    let edge: QuotaPanelEdge

    func path(in rect: CGRect) -> Path {
        let arrowWidth: CGFloat = 8
        let bodyRect = edge == .left
            ? CGRect(x: arrowWidth, y: 0, width: rect.width - arrowWidth, height: rect.height)
            : CGRect(x: 0, y: 0, width: rect.width - arrowWidth, height: rect.height)
        var path = Path(roundedRect: bodyRect, cornerRadius: 14, style: .continuous)
        let midY = rect.midY
        if edge == .left {
            path.move(to: CGPoint(x: arrowWidth + 1, y: midY - 8))
            path.addQuadCurve(
                to: CGPoint(x: 0, y: midY),
                control: CGPoint(x: arrowWidth * 0.35, y: midY - 4)
            )
            path.addQuadCurve(
                to: CGPoint(x: arrowWidth + 1, y: midY + 8),
                control: CGPoint(x: arrowWidth * 0.35, y: midY + 4)
            )
        } else {
            let baseX = rect.maxX - arrowWidth - 1
            path.move(to: CGPoint(x: baseX, y: midY - 8))
            path.addQuadCurve(
                to: CGPoint(x: rect.maxX, y: midY),
                control: CGPoint(x: rect.maxX - arrowWidth * 0.35, y: midY - 4)
            )
            path.addQuadCurve(
                to: CGPoint(x: baseX, y: midY + 8),
                control: CGPoint(x: rect.maxX - arrowWidth * 0.35, y: midY + 4)
            )
        }
        path.closeSubpath()
        return path
    }
}

private struct CompactQuotaHoverWindow: View {
    let window: QuotaWindow
    let accent: Color

    private var percentage: Int? {
        window.remainingRatio.map { Int((min(max($0, 0), 1) * 100).rounded()) }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .firstTextBaseline, spacing: 5) {
                Text(window.label)
                    .font(.system(size: 9, weight: .semibold, design: .default))
                    .foregroundStyle(NotchPalette.secondary)
                    .lineLimit(1)
                Spacer(minLength: 4)
                Text(percentage.map { "\($0)%" } ?? "--")
                    .font(.system(size: 11, weight: .bold, design: .monospaced))
                    .monospacedDigit()
                    .foregroundStyle(NotchPalette.text.opacity(0.90))
            }

            if let remainingRatio = window.remainingRatio {
                GeometryReader { proxy in
                    ZStack(alignment: .leading) {
                        Capsule().fill(NotchPalette.track)
                        Capsule()
                            .fill(remainingRatio < 0.2 ? Color.signalCoral : accent)
                            .frame(width: proxy.size.width * min(max(remainingRatio, 0), 1))
                    }
                }
                .frame(height: 3)
            }

            if let resetAt = window.resetAt {
                (Text("Сброс ") + Text(resetAt, style: .relative))
                    .font(.system(size: 7, weight: .medium, design: .default))
                    .foregroundStyle(NotchPalette.secondary.opacity(0.72))
                    .lineLimit(1)
            }
        }
    }
}
