import SwiftUI

struct NotchGeneralSettingsSection: View {
    @ObservedObject private var appearanceSettings = AppAppearanceSettings.shared
    @ObservedObject var model: NotchViewModel
    @ObservedObject var settings: NotchVisualSettings
    @ObservedObject var launchAtLogin: LaunchAtLoginManager

    init(
        model: NotchViewModel,
        settings: NotchVisualSettings,
        launchAtLogin: LaunchAtLoginManager
    ) {
        self.model = model
        self.settings = settings
        self.launchAtLogin = launchAtLogin
    }

    var body: some View {
        VStack(spacing: 12) {
            SettingsCard(title: "Тема интерфейса", icon: "circle.lefthalf.filled") {
                Picker("Тема", selection: $appearanceSettings.theme) {
                    ForEach(AppTheme.allCases) { theme in
                        Text(theme.title).tag(theme)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .accessibilityLabel("Тема интерфейса")

                Text("Системная тема следует настройкам macOS. Выбор применяется ко всем окнам NooL App; компактная чёлка остаётся чёрной.")
                    .settingsHintStyle()
            }

            SettingsCard(title: "Поведение", icon: "cursorarrow.motionlines") {
                VStack(alignment: .leading, spacing: 10) {
                    Picker("Раскрытие наведением", selection: Binding(
                        get: { model.hoverExpansionDelay },
                        set: model.setHoverExpansionDelay
                    )) {
                        Text("Выключено").tag(0.0)
                        Text("0,5 с").tag(0.5)
                        Text("1 с").tag(1.0)
                        Text("1,5 с").tag(1.5)
                    }
                    .pickerStyle(.menu)
                    Text("Короткое наведение слегка увеличивает челку. Клик всегда открывает панели сразу.")
                        .settingsHintStyle()
                }
            }

            panelConfigurationCard

            SettingsCard(title: "Оформление челки", icon: "paintbrush") {
                VStack(alignment: .leading, spacing: 12) {
                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Text("Высота компактной челки")
                            Spacer()
                            Text("\(Int(settings.compactHeight.rounded())) px")
                                .foregroundStyle(NotchPalette.accent)
                                .monospacedDigit()
                        }

                        HStack(spacing: 8) {
                            Text("39")
                                .foregroundStyle(NotchPalette.secondary)
                                .monospacedDigit()

                            Slider(
                                value: $settings.compactHeight,
                                in: NotchLayout.compactHeightRange,
                                step: 1
                            )
                            .frame(minHeight: 40)
                            .accessibilityLabel("Высота компактной челки")
                            .accessibilityValue("\(Int(settings.compactHeight.rounded())) пикселей")

                            Text("42")
                                .foregroundStyle(NotchPalette.secondary)
                                .monospacedDigit()
                        }
                        .font(.system(size: 10, weight: .semibold))
                    }

                    Divider()
                        .overlay(NotchPalette.separator)

                    Toggle(
                        "Показывать маскота в открытой челке",
                        isOn: $settings.showsExpandedMascot
                    )

                    Toggle("Показывать линию", isOn: $settings.showsLine)
                    Toggle("Анимация линии", isOn: $settings.pulsesLine)

                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Text("Сила свечения")
                            Spacer()
                            Text("\(Int((settings.pulseIntensity * 100).rounded()))%")
                                .foregroundStyle(NotchPalette.text.opacity(0.52))
                                .monospacedDigit()
                        }
                        Slider(value: $settings.pulseIntensity, in: 0...2)
                            .tint(NotchPalette.accent)
                    }

                    Picker("Режим цвета", selection: $settings.lineMode) {
                        ForEach(IndicatorColorMode.allCases) { mode in
                            Text(mode.title).tag(mode)
                        }
                    }
                    .pickerStyle(.segmented)

                    ColorPicker(
                        "Основной цвет",
                        selection: $settings.lineColor,
                        supportsOpacity: false
                    )

                    if settings.lineMode == .gradient {
                        ColorPicker(
                            "Цвет градиента",
                            selection: $settings.lineGradientColor,
                            supportsOpacity: false
                        )
                        .transition(.opacity.combined(with: .move(edge: .top)))
                    }
                }
                .font(.system(size: 12, weight: .medium))
                .tint(NotchPalette.accent)
                .animation(.easeInOut(duration: 0.18), value: settings.lineMode)
            }

            SettingsCard(title: "Система", icon: "macwindow") {
                VStack(alignment: .leading, spacing: 8) {
                    Toggle(
                        "Запускать при входе",
                        isOn: Binding(
                            get: { launchAtLogin.isEnabled },
                            set: { launchAtLogin.setEnabled($0) }
                        )
                    )
                    .frame(minHeight: 40)

                    if let statusMessage = launchAtLogin.statusMessage {
                        Text(statusMessage)
                            .settingsHintStyle()
                    }
                }
                .font(.system(size: 12, weight: .medium))
                .tint(NotchPalette.accent)
            }
        }
    }

    private var panelConfigurationCard: some View {
        SettingsCard(title: "Панели", icon: "rectangle.3.group") {
            VStack(spacing: 6) {
                ForEach(model.panelOrder) { panel in
                    panelConfigurationRow(panel)
                }

                Divider()
                    .overlay(NotchPalette.separator)
                    .padding(.vertical, 4)

                Picker("При открытии", selection: startupPanelBinding) {
                    Text("Последняя открытая").tag("")
                    Text("Обзор разделов").tag("overview")
                    ForEach(model.visiblePanels) { panel in
                        Text(panel.title).tag(panel.rawValue)
                    }
                }
                .pickerStyle(.menu)
                .font(.system(size: 11, weight: .medium))

                Text("Скрывайте ненужные панели и меняйте порядок стрелками. Минимум одна панель всегда остаётся.")
                    .settingsHintStyle()
            }
        }
    }

    private func panelConfigurationRow(_ panel: PanelID) -> some View {
        let isVisible = model.hiddenPanelIDs.contains(panel) == false
        let index = model.panelOrder.firstIndex(of: panel) ?? 0

        return HStack(spacing: 8) {
            Image(systemName: panel.iconName)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(isVisible ? NotchPalette.accent : NotchPalette.text.opacity(0.28))
                .frame(width: 18)

            Text(panel.title)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(isVisible ? NotchPalette.text.opacity(0.82) : NotchPalette.text.opacity(0.34))

            Spacer(minLength: 4)

            Button {
                model.movePanel(panel, by: -1)
            } label: {
                Image(systemName: "chevron.up")
                    .frame(width: 40, height: 40)
            }
            .buttonStyle(NotchButtonStyle())
            .disabled(index == model.panelOrder.startIndex)
            .accessibilityLabel("Переместить \(panel.title) выше")

            Button {
                model.movePanel(panel, by: 1)
            } label: {
                Image(systemName: "chevron.down")
                    .frame(width: 40, height: 40)
            }
            .buttonStyle(NotchButtonStyle())
            .disabled(index == model.panelOrder.index(before: model.panelOrder.endIndex))
            .accessibilityLabel("Переместить \(panel.title) ниже")

            Toggle(
                "",
                isOn: Binding(
                    get: { model.hiddenPanelIDs.contains(panel) == false },
                    set: { model.setPanelVisible(panel, isVisible: $0) }
                )
            )
            .labelsHidden()
            .disabled(isVisible && model.canHidePanel(panel) == false)
            .accessibilityLabel("Показывать панель \(panel.title)")
        }
        .frame(minHeight: 40)
    }

    private var startupPanelBinding: Binding<String> {
        Binding(
            get: { model.opensOverviewOnExpansion ? "overview" : (model.startupPanel?.rawValue ?? "") },
            set: { rawValue in
                if rawValue == "overview" { model.setOverviewAsStartup() }
                else { model.setStartupPanel(rawValue.isEmpty ? nil : PanelID(rawValue: rawValue)) }
            }
        )
    }
}
