import SwiftUI

struct NotchCustomizationContentPage: View {
    @ObservedObject var model: NotchViewModel

    var body: some View {
        VStack(spacing: 12) {
            SettingsCard(title: "Панели чёлки", icon: "rectangle.stack") {
                VStack(spacing: 4) {
                    ForEach(model.panelOrder) { panel in
                        panelRow(panel, index: model.panelOrder.firstIndex(of: panel) ?? 0)
                    }
                    Text("Скрытие здесь влияет только на чёлку. Чтобы выключить функцию и её фоновые задачи, откройте каталог модулей.")
                        .settingsHintStyle()
                        .padding(.top, 6)
                }
            }

            SettingsCard(title: "При открытии", icon: "arrow.turn.down.right") {
                Picker("Открывать", selection: startupPanelBinding) {
                    Text("Последнюю открытую панель").tag("")
                    Text("Обзор разделов").tag("overview")
                    ForEach(model.visiblePanels) { panel in
                        Text(panel.title).tag(panel.rawValue)
                    }
                }
                .pickerStyle(.menu)
            }
        }
    }

    private func panelRow(_ panel: PanelID, index: Int) -> some View {
        let available = model.isPanelAvailable(panel)
        let visible = model.visiblePanels.contains(panel)
        return HStack(spacing: 8) {
            Image(systemName: panel.iconName)
                .frame(width: 18)
                .foregroundStyle(available ? NotchPalette.accent : NotchPalette.secondary.opacity(0.55))
            VStack(alignment: .leading, spacing: 2) {
                Text(panel.title)
                    .foregroundStyle(available ? NotchPalette.text : NotchPalette.secondary)
                if !available {
                    Text("Модуль выключен")
                        .font(.system(size: 9))
                        .foregroundStyle(NotchPalette.secondary)
                }
            }
            Spacer()
            Button {
                model.movePanel(panel, by: -1)
            } label: {
                Image(systemName: "arrow.up")
            }
            .disabled(index == 0)
            .help("Переместить выше")
            Button {
                model.movePanel(panel, by: 1)
            } label: {
                Image(systemName: "arrow.down")
            }
            .disabled(index == model.panelOrder.count - 1)
            .help("Переместить ниже")
            Toggle(panel.title, isOn: Binding(
                get: { model.isPanelAvailable(panel) && model.hiddenPanelIDs.contains(panel) == false },
                set: { model.setPanelVisible(panel, isVisible: $0) }
            ))
            .labelsHidden()
            .disabled(!available || (visible && model.visiblePanels.count <= 1))
            .accessibilityLabel("Показывать панель \(panel.title)")
        }
        .font(.system(size: 11, weight: .medium))
        .padding(.vertical, 7)
        .overlay(alignment: .bottom) { Rectangle().fill(NotchPalette.separator).frame(height: 1) }
    }

    private var startupPanelBinding: Binding<String> {
        Binding(
            get: { model.opensOverviewOnExpansion ? "overview" : (model.startupPanel?.rawValue ?? "") },
            set: { rawValue in
                if rawValue == "overview" {
                    model.setOverviewAsStartup()
                } else {
                    model.setStartupPanel(rawValue.isEmpty ? nil : PanelID(rawValue: rawValue))
                }
            }
        )
    }
}
