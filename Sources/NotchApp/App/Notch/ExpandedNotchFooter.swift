import SwiftUI

struct ExpandedNotchFooter: View {
    @ObservedObject var model: NotchViewModel

    var body: some View {
        HStack(spacing: 7) {
            Circle()
                .fill(NotchPalette.accent.opacity(0.85))
                .frame(width: 5, height: 5)

            Text(freshnessText)
                .foregroundStyle(NotchPalette.muted)
                .lineLimit(1)

            Spacer(minLength: 8)

            if model.activeUtility == nil, model.visiblePanels.count > 1 {
                HStack(spacing: 4) {
                    ForEach(model.visiblePanels) { panel in
                        Capsule()
                            .fill(
                                panel == model.selectedPanel
                                    ? NotchPalette.accent
                                    : NotchPalette.track
                            )
                            .frame(width: panel == model.selectedPanel ? 12 : 4, height: 4)
                    }
                }

                if model.hasCompletedPanelSwipe == false {
                    Text("свайп")
                        .font(.system(size: 9.5, weight: .medium))
                        .foregroundStyle(NotchPalette.muted)
                }
            }
        }
    }

    private var freshnessText: String {
        if model.activeUtility == .overview { return "\(model.visiblePanels.count) панелей в чёлке" }
        if let utility = model.activeUtility { return utility.title }
        guard let date = model.lastUpdatedAt(for: model.selectedPanel) else {
            return "нет свежих данных"
        }
        return "обновлено \(date.formatted(date: .omitted, time: .shortened))"
    }
}
