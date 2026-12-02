import NotchCore
import SwiftUI

/// One provider line of the limits widget: the most constrained window wins.
struct DockQuotaSummary: Identifiable, Equatable {
    let id: String
    let name: String
    let remaining: Double?
    let resetAt: Date?
    let windowLabel: String?
    let isConnected: Bool

    var percentText: String {
        guard isConnected else { return "—" }
        return remaining.map { "\(Int(($0 * 100).rounded()))%" } ?? "—"
    }

    static func summaries(snapshots: [String: QuotaSnapshot], order: [String],
                          hidden: Set<String>) -> [DockQuotaSummary] {
        let ordered = order + snapshots.keys.filter { !order.contains($0) }.sorted()
        return ordered.compactMap { id -> DockQuotaSummary? in
            guard hidden.contains(id) == false, let snapshot = snapshots[id] else { return nil }
            let tightest = snapshot.windows
                .filter { $0.remainingRatio != nil }
                .min { ($0.remainingRatio ?? 1) < ($1.remainingRatio ?? 1) }
            return DockQuotaSummary(
                id: id,
                name: snapshot.providerName,
                remaining: tightest?.remainingRatio,
                resetAt: tightest?.resetAt,
                windowLabel: tightest?.label,
                isConnected: snapshot.connection == .live || snapshot.connection == .stale
            )
        }
    }

    /// "2 ч", "3 д", "<1 ч" — fits under a 28 pt ring.
    static func shortReset(_ date: Date?, now: Date) -> String? {
        guard let date else { return nil }
        let seconds = date.timeIntervalSince(now)
        guard seconds > 0 else { return nil }
        if seconds < 3_600 { return "\(max(1, Int(seconds / 60))) мин" }
        if seconds < 86_400 { return "\(Int(seconds / 3_600)) ч" }
        return "\(Int(seconds / 86_400)) д"
    }
}

struct DockQuotaWidget: View {
    @ObservedObject var model: NotchViewModel
    let span: Int

    private var summaries: [DockQuotaSummary] {
        DockQuotaSummary.summaries(snapshots: model.snapshots, order: model.quotaProviderOrder,
                                   hidden: model.hiddenQuotaProviderIDs)
    }

    var body: some View {
        let all = summaries
        let shown = Array(all.prefix(DockMiniWidgetLayout.gaugeCount(span: span, available: all.count)))
        TimelineView(.periodic(from: .now, by: 60)) { context in
            HStack(spacing: 4) {
                if shown.isEmpty {
                    DockMiniGauge(fraction: nil, color: .white.opacity(0.5), value: "нет") {
                        Image(systemName: "gauge.with.dots.needle.67percent").font(.system(size: 11))
                    }
                } else {
                    ForEach(shown) { summary in
                        let visuals = QuotaProviderVisuals(providerID: summary.id)
                        let reset = span > 1 ? DockQuotaSummary.shortReset(summary.resetAt, now: context.date) : nil
                        DockMiniGauge(fraction: summary.isConnected ? summary.remaining : nil,
                                      color: summary.remaining.map { $0 <= 0.15 ? Color.signalCoral : visuals.color }
                                          ?? visuals.color,
                                      value: [summary.percentText, reset].compactMap { $0 }.joined(separator: " · ")) {
                            QuotaProviderBrandIcon(providerID: summary.id, size: 13,
                                                   color: visuals.color)
                        }
                    }
                }
            }
        }
        .padding(.horizontal, 6).dockWidgetSurface()
        .dockTapTarget("Лимиты AI") { model.openQuotaLimits() }
        .help(Self.tooltip(all, now: Date()))
    }

    static func tooltip(_ summaries: [DockQuotaSummary], now: Date) -> String {
        guard summaries.isEmpty == false else { return "Лимиты AI: нет подключённых провайдеров" }
        return summaries.map { summary in
            var line = "\(summary.name): осталось \(summary.percentText)"
            if let label = summary.windowLabel { line += " (\(label))" }
            if let reset = DockQuotaSummary.shortReset(summary.resetAt, now: now) { line += ", сброс через \(reset)" }
            return line
        }.joined(separator: "\n")
    }
}
