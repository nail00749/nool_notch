import SwiftUI

private enum NotchCustomizationTab: String, CaseIterable, Identifiable {
    case layout
    case content
    case activity
    case behavior

    var id: Self { self }
    var title: String {
        switch self {
        case .layout: "Макет"
        case .content: "Содержимое"
        case .activity: "Активность"
        case .behavior: "Поведение"
        }
    }
}

struct NotchCustomizationSettingsView: View {
    @ObservedObject var settings: NotchCustomizationSettings
    @ObservedObject var model: NotchViewModel
    @ObservedObject var modules: AppModuleStore
    @ObservedObject var displaySettings: NotchDisplaySettings
    @ObservedObject var gestureSettings: NotchGestureSettings
    @State private var selectedTab = NotchCustomizationTab.layout

    var body: some View {
        VStack(spacing: 20) {
            Picker("Настройки чёлки", selection: $selectedTab) {
                ForEach(NotchCustomizationTab.allCases) { tab in
                    Text(tab.title).tag(tab)
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .accessibilityLabel("Настройки чёлки")

            switch selectedTab {
            case .layout:
                NotchCustomizationLayoutPage(settings: settings)
            case .content:
                NotchCustomizationContentPage(model: model)
            case .activity:
                NotchCustomizationActivityPage(
                    settings: settings,
                    modules: modules
                )
            case .behavior:
                NotchCustomizationBehaviorPage(
                    settings: settings,
                    model: model,
                    modules: modules,
                    displaySettings: displaySettings,
                    gestureSettings: gestureSettings
                )
            }
        }
        .font(.system(size: 13))
    }
}
