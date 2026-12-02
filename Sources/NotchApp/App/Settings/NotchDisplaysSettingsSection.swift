import SwiftUI

struct NotchDisplaysSettingsSection: View {
    @ObservedObject var model: NotchViewModel
    @ObservedObject var modules: AppModuleStore
    @ObservedObject var settings: NotchVisualSettings
    @ObservedObject var displaySettings: NotchDisplaySettings

    var body: some View {
        VStack(spacing: 12) {
            SettingsCard(title: "Управление дисплеями", icon: "display") {
                VStack(alignment: .leading, spacing: 12) {
                    Toggle("Управление дисплеями", isOn: Binding(
                        get: { modules.isEnabled(.displays) },
                        set: { modules.setEnabled(.displays, enabled: $0) }
                    ))
                    if modules.isEnabled(.displays) {
                        DisplaySettingsView(model: model.displays)
                    }
                }
            }
            SettingsCard(title: "Расположение", icon: "display.2") {
                VStack(alignment: .leading, spacing: 10) {
                    Picker("Показывать NooL App", selection: displayModeBinding) {
                        ForEach(NotchDisplayMode.allCases) { mode in
                            Text(mode.title).tag(mode)
                        }
                    }
                    .pickerStyle(.menu)

                    if displaySettings.mode == .fixed {
                        Picker("Дисплей", selection: fixedDisplayBinding) {
                            ForEach(displaySettings.connectedDisplays) { display in
                                Text(display.selectionTitle).tag(display.id)
                            }
                        }
                        .pickerStyle(.menu)
                    }

                    HStack(spacing: 8) {
                        Circle()
                            .fill(NotchPalette.accent)
                            .frame(width: 6, height: 6)
                        Text("Сейчас: \(displaySettings.activeDisplay?.name ?? "дисплей не определён")")
                            .foregroundStyle(NotchPalette.text.opacity(0.68))
                            .lineLimit(1)
                        Spacer(minLength: 8)
                        Button("Обновить") { displaySettings.refreshConnectedDisplays() }
                            .buttonStyle(NotchButtonStyle())
                            .foregroundStyle(NotchPalette.accent)
                            .frame(minHeight: 40)
                    }

                    Text(displayModeHint)
                        .settingsHintStyle()
                }
                .font(.system(size: 12, weight: .medium))
                .tint(NotchPalette.accent)
            }

            SettingsCard(title: "Размеры по дисплеям", icon: "arrow.up.left.and.arrow.down.right") {
                VStack(alignment: .leading, spacing: 10) {
                    Toggle(
                        "Отдельная высота для каждого дисплея",
                        isOn: $displaySettings.usesPerDisplayCompactHeight
                    )
                    .frame(minHeight: 40)

                    if displaySettings.usesPerDisplayCompactHeight {
                        ForEach(displaySettings.connectedDisplays) { display in
                            displayHeightRow(display)

                            if display.id != displaySettings.connectedDisplays.last?.id {
                                Divider().overlay(NotchPalette.text.opacity(0.06))
                            }
                        }
                    } else {
                        Text("Используется общая высота из раздела «Основные».")
                            .settingsHintStyle()
                    }
                }
                .font(.system(size: 12, weight: .medium))
                .tint(NotchPalette.accent)
            }
        }
        .onAppear { displaySettings.refreshConnectedDisplays() }
    }

    private func displayHeightRow(_ display: NotchDisplayDescriptor) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack(spacing: 8) {
                Image(systemName: display.isBuiltIn ? "laptopcomputer" : "display")
                    .foregroundStyle(
                        display.id == displaySettings.activeDisplayID
                            ? NotchPalette.accent : NotchPalette.secondary
                    )
                    .frame(width: 18)
                Text(display.name)
                    .lineLimit(1)
                Spacer(minLength: 8)
                Text("\(Int(displayHeight(for: display).rounded())) px")
                    .foregroundStyle(NotchPalette.accent)
                    .monospacedDigit()
            }

            Slider(
                value: Binding(
                    get: { displayHeight(for: display) },
                    set: { displaySettings.setCompactHeight($0, for: display.id) }
                ),
                in: NotchLayout.compactHeightRange,
                step: 1
            )
            .frame(minHeight: 40)
            .accessibilityLabel("Высота челки на дисплее \(display.name)")
        }
        .padding(.vertical, 3)
    }

    private var displayModeBinding: Binding<NotchDisplayMode> {
        Binding(
            get: { displaySettings.mode },
            set: { mode in
                if mode == .fixed, displaySettings.fixedDisplayID == nil {
                    displaySettings.fixedDisplayID = displaySettings.activeDisplayID
                        ?? displaySettings.connectedDisplays.first?.id
                }
                displaySettings.mode = mode
            }
        )
    }

    private var fixedDisplayBinding: Binding<String> {
        Binding(
            get: {
                displaySettings.fixedDisplayID
                    ?? displaySettings.activeDisplayID
                    ?? displaySettings.connectedDisplays.first?.id
                    ?? ""
            },
            set: { displaySettings.fixedDisplayID = $0 }
        )
    }

    private func displayHeight(for display: NotchDisplayDescriptor) -> CGFloat {
        displaySettings.compactHeight(for: display.id, fallback: settings.compactHeight)
    }

    private var displayModeHint: String {
        switch displaySettings.mode {
        case .automatic:
            "NooL App остаётся на встроенном дисплее. Если его нет, используется экран под указателем."
        case .followPointer:
            "Свернутая челка переезжает, когда указатель переходит на другой экран. Открытая панель остаётся на месте."
        case .fixed:
            "Если выбранный дисплей отключён, NooL App временно вернётся на встроенный или основной экран."
        }
    }
}
