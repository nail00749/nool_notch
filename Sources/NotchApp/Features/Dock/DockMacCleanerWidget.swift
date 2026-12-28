import SwiftUI

struct DockMacCleanerWidget: View {
    @ObservedObject var store: MacCleanerStore
    let span: Int
    let openCleaner: () -> Void

    init(store: MacCleanerStore = .shared, span: Int, openCleaner: @escaping () -> Void) {
        self.store = store
        self.span = span
        self.openCleaner = openCleaner
    }

    var body: some View {
        TimelineView(.periodic(from: .now, by: 60)) { _ in
            let disk = MacCleanerFileSizer.diskOverview() ?? store.diskOverview
            let used = disk?.usedFraction
            let color = used.map(DockMiniWidgetLayout.loadColor(used:)) ?? ObsidianTheme.mint
            let freeLabel = disk.map { compactBytes($0.availableBytes) } ?? "—"

            Group {
                if span == 1 {
                    DockMiniGauge(fraction: used, color: color, value: freeLabel) {
                        Image(systemName: "bubbles.and.sparkles")
                            .font(.system(size: 11, weight: .semibold))
                    }
                } else {
                    HStack(spacing: 8) {
                        DockMiniGauge(fraction: used, color: color, value: used.map { "\(Int(($0 * 100).rounded()))%" } ?? "—") {
                            Image(systemName: "bubbles.and.sparkles")
                                .font(.system(size: 11, weight: .semibold))
                        }
                        .frame(width: 44)

                        VStack(alignment: .leading, spacing: 2) {
                            Text("Очистка")
                                .font(.system(size: 10.5, weight: .semibold))
                                .foregroundStyle(.white.opacity(0.92))
                            Text(store.selectedTotalBytes > 0
                                ? "К очистке \(compactBytes(store.selectedTotalBytes))"
                                : "Свободно \(freeLabel)")
                                .font(.system(size: 9.5, weight: .medium).monospacedDigit())
                                .foregroundStyle(store.selectedTotalBytes > 0 ? ObsidianTheme.mint : .white.opacity(0.58))
                        }
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .padding(.horizontal, 8)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .dockWidgetSurface()
            .dockTapTarget("Очистка Mac", action: openCleaner)
            .help("Очистка Mac · свободно \(freeLabel)")
        }
    }

    private func compactBytes(_ bytes: UInt64) -> String {
        let gb = Double(bytes) / 1_000_000_000
        if gb >= 100 { return String(format: "%.0f ГБ", gb) }
        if gb >= 1 { return String(format: "%.1f ГБ", gb) }
        let mb = Double(bytes) / 1_000_000
        return String(format: "%.0f МБ", mb)
    }
}
