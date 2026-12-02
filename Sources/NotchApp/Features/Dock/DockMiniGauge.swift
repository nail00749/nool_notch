import SwiftUI

// Shared gauge and layout helpers for dock mini widgets (batteries, system load, AI limits).
// One cell shows the single most useful value; wider cells add more gauges.

/// Ring gauge with an icon inside and a short value underneath.
struct DockMiniGauge<Center: View>: View {
    let fraction: Double?
    let color: Color
    let value: String
    var size: CGFloat = 28
    @ViewBuilder let center: () -> Center

    var body: some View {
        VStack(spacing: 2) {
            ZStack {
                DockMiniGaugeRing(fraction: fraction, color: color)
                center().foregroundStyle(color)
            }.frame(width: size, height: size)
            Text(value)
                .font(.system(size: 9.5, weight: .semibold).monospacedDigit())
                .foregroundStyle(.white.opacity(0.82))
                .lineLimit(1).minimumScaleFactor(0.7)
        }.frame(maxWidth: .infinity)
    }
}

enum DockMiniWidgetLayout {
    /// How many gauges fit: one per cell, three at most.
    static func gaugeCount(span: Int, available: Int, maximum: Int = 3) -> Int {
        min(max(available, 0), min(max(span, 1), maximum))
    }

    static func levelColor(remaining fraction: Double) -> Color {
        fraction <= 0.15 ? .signalCoral : fraction <= 0.35 ? .signalAmber : .signalMint
    }

    static func loadColor(used fraction: Double) -> Color {
        fraction >= 0.9 ? .signalCoral : fraction >= 0.75 ? .signalAmber : .signalMint
    }
}
