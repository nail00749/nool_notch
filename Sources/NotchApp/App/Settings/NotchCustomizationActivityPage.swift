import SwiftUI

struct NotchCustomizationActivityPage: View {
    @ObservedObject var settings: NotchCustomizationSettings
    @ObservedObject var modules: AppModuleStore

    var body: some View {
        VStack(spacing: 12) {
            SettingsCard(title: "В покое", icon: "moon.zzz") {
                VStack(alignment: .leading, spacing: 10) {
                    Picker("Показывать в покое", selection: $settings.showsQuotaWhenIdle) {
                        Text("Ничего").tag(false)
                        Text("Лимит AI").tag(true)
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    .disabled(!settings.showsQuotaIndicator || !modules.isEnabled(.quotas))
                    Text("Индикатор лимитов появляется, когда нет музыки или активного события.")
                        .settingsHintStyle()
                }
            }

            SettingsCard(title: "Компактные индикаторы", icon: "waveform.path") {
                VStack(alignment: .leading, spacing: 8) {
                    Toggle("Текущая музыка", isOn: $settings.showsMusicIndicator)
                        .disabled(!modules.isEnabled(.music))
                    Toggle("Лимит AI", isOn: $settings.showsQuotaIndicator)
                        .disabled(!modules.isEnabled(.quotas))
                    Text("Индикаторы занимают место по сторонам от физической камеры и не меняют её область.")
                        .settingsHintStyle()
                }
            }
        }
    }
}
