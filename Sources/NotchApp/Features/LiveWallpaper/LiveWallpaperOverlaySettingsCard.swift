import SwiftUI

struct LiveWallpaperOverlaySettingsCard: View {
    @ObservedObject var controller: LiveWallpaperController
    @ObservedObject var model: NotchViewModel

    var body: some View {
        let overlay = controller.preferences.overlay
        return SettingsCard(title: "Данные на обоях", icon: "gauge.with.dots.needle.33percent") {
            VStack(alignment: .leading, spacing: 12) {
                Toggle("Нагрузка на железо", isOn: controller.overlayPreferenceBinding(\.showsSystem))
                    .frame(minHeight: 32)
                HStack(spacing: 6) {
                    ForEach(SystemMonitorMetric.allCases) { metric in
                        Toggle(isOn: metricBinding(metric)) {
                            Label(metric.title, systemImage: metric.symbol)
                        }
                        .toggleStyle(.button)
                    }
                }
                .disabled(!overlay.showsSystem)
                Toggle("Лимиты AI-провайдеров", isOn: controller.overlayPreferenceBinding(\.showsQuotas))
                    .frame(minHeight: 32)
                if overlay.showsQuotas {
                    ForEach(model.visibleQuotaProviders, id: \.id) { provider in
                        Toggle(provider.displayName, isOn: Binding(get: {
                            !controller.preferences.overlay.hiddenQuotaProviderIDs.contains(provider.id)
                        }, set: { visible in
                            var preferences = controller.preferences
                            if visible {
                                preferences.overlay.hiddenQuotaProviderIDs.remove(provider.id)
                            } else {
                                preferences.overlay.hiddenQuotaProviderIDs.insert(provider.id)
                            }
                            controller.setPreferences(preferences)
                        }))
                    }
                    if model.visibleQuotaProviders.isEmpty {
                        Text("Включите провайдеров в модуле «Лимиты», чтобы выбрать их для обоев.")
                            .settingsHintStyle()
                    }
                }
                Toggle("Сцены ускоряются и теплеют под нагрузкой CPU",
                       isOn: controller.overlayPreferenceBinding(\.scenesReactToLoad))
                    .frame(minHeight: 32)
                Picker("Положение", selection: controller.overlayPreferenceBinding(\.position)) {
                    ForEach(LiveWallpaperOverlayPosition.allCases, id: \.self) { Text($0.title).tag($0) }
                }
                Picker("Размер", selection: controller.overlayPreferenceBinding(\.size)) {
                    ForEach(LiveWallpaperOverlaySize.allCases, id: \.self) { Text($0.title).tag($0) }
                }
                .pickerStyle(.segmented)
                LiveWallpaperSettingsSlider(
                    title: "Отступ по горизонтали",
                    value: controller.overlayPreferenceBinding(\.horizontalInset),
                    range: LiveWallpaperOverlaySettings.insetRange,
                    valueLabel: "\(Int(overlay.horizontalInset)) pt"
                )
                .disabled(overlay.position == .center)
                LiveWallpaperSettingsSlider(
                    title: "Отступ по вертикали",
                    value: controller.overlayPreferenceBinding(\.verticalInset),
                    range: LiveWallpaperOverlaySettings.insetRange,
                    valueLabel: "\(Int(overlay.verticalInset)) pt"
                )
                .disabled(overlay.position == .center)
                Text("Отступы от краёв экрана помогают освободить место для Dock. В положении «По центру» не применяются.")
                    .settingsHintStyle()
                LiveWallpaperSettingsSlider(
                    title: "Непрозрачность",
                    value: controller.overlayPreferenceBinding(\.opacity),
                    range: 0.3...1,
                    valueLabel: "\(Int(overlay.opacity * 100))%"
                )
                Toggle("Только на главном экране", isOn: controller.overlayPreferenceBinding(\.mainDisplayOnly))
                    .frame(minHeight: 32)
                Text("Данные рисуются прямо в обоях под иконками рабочего стола и обновляются раз в 2 секунды, пока обои воспроизводятся. Выберите выше, какие из включённых провайдеров модуля «Лимиты» показывать на обоях.")
                    .settingsHintStyle()
            }
        }
    }

    private func metricBinding(_ metric: SystemMonitorMetric) -> Binding<Bool> {
        Binding(get: { controller.preferences.overlay.metrics.contains(metric) }, set: { isOn in
            var preferences = controller.preferences
            preferences.overlay.metrics.removeAll { $0 == metric }
            if isOn { preferences.overlay.metrics.append(metric) }
            controller.setPreferences(preferences)
        })
    }
}
