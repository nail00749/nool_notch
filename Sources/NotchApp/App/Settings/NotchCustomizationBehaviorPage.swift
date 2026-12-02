import SwiftUI

struct NotchCustomizationBehaviorPage: View {
    @ObservedObject var settings: NotchCustomizationSettings
    @ObservedObject var model: NotchViewModel
    @ObservedObject var modules: AppModuleStore
    @ObservedObject var displaySettings: NotchDisplaySettings
    @ObservedObject var gestureSettings: NotchGestureSettings

    var body: some View {
        VStack(spacing: 12) {
            SettingsCard(title: "Открытие", icon: "cursorarrow.motionlines") {
                VStack(alignment: .leading, spacing: 8) {
                    Picker("Раскрывать после наведения", selection: Binding(
                        get: { model.hoverExpansionDelay },
                        set: model.setHoverExpansionDelay
                    )) {
                        Text("Только по нажатию").tag(0.0)
                        Text("Через 0,5 с").tag(0.5)
                        Text("Через 1 с").tag(1.0)
                        Text("Через 1,5 с").tag(1.5)
                    }
                    .pickerStyle(.menu)
                    Text("Нажатие по чёлке всегда открывает её сразу. Наведение можно отключить или задать задержку.")
                        .settingsHintStyle()
                }
            }

            SettingsCard(title: "Отклик и жесты", icon: "hand.draw") {
                VStack(alignment: .leading, spacing: 8) {
                    Toggle("Тактильный отклик", isOn: $settings.hapticsEnabled)
                    Toggle("Включить жесты на чёлке", isOn: Binding(
                        get: { modules.isEnabled(.gestures) },
                        set: { modules.setEnabled(.gestures, enabled: $0) }
                    ))
                    if modules.isEnabled(.gestures) {
                        NotchGestureSettingsView(settings: gestureSettings)
                    } else {
                        Text("Жесты меняют системную громкость и управляют воспроизведением.")
                            .settingsHintStyle()
                    }
                }
            }

            SettingsCard(title: "Дисплей", icon: "display.2") {
                VStack(alignment: .leading, spacing: 8) {
                    Picker("Показывать на", selection: $displaySettings.mode) {
                        ForEach(NotchDisplayMode.allCases) { mode in
                            Text(mode.title).tag(mode)
                        }
                    }
                    .pickerStyle(.menu)
                    if displaySettings.mode == .fixed {
                        Picker("Дисплей", selection: fixedDisplayBinding) {
                            ForEach(displaySettings.connectedDisplays) { display in
                                Text(display.selectionTitle).tag(Optional(display.id))
                            }
                        }
                        .pickerStyle(.menu)
                    }
                    Text("Выбор экрана и размер окна применяются сразу.")
                        .settingsHintStyle()
                }
            }
        }
        .onAppear { displaySettings.refreshConnectedDisplays() }
    }

    private var fixedDisplayBinding: Binding<String?> {
        Binding(
            get: { displaySettings.fixedDisplayID },
            set: { displaySettings.fixedDisplayID = $0 }
        )
    }
}
