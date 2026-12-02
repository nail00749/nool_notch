import SwiftUI

struct ExpandedNotchFooter: View {
    @ObservedObject var model: NotchViewModel

    var body: some View {
        HStack(spacing: 9) {
            Circle()
                .fill(NotchPalette.accent)
                .frame(width: 6, height: 6)

            Text(freshnessText)
                .lineLimit(1)

            Spacer(minLength: 8)

            if model.activeUtility == nil, model.visiblePanels.count > 1 {
                HStack(spacing: 5) {
                    ForEach(model.visiblePanels) { panel in
                        Capsule()
                            .fill(
                                panel == model.selectedPanel
                                    ? NotchPalette.accent
                                    : NotchPalette.track
                            )
                            .frame(width: panel == model.selectedPanel ? 12 : 5, height: 5)
                    }
                }

                if model.hasCompletedPanelSwipe == false {
                    Text("свайп двумя пальцами")
                        .foregroundStyle(NotchPalette.secondary)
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
