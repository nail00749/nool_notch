import SwiftUI

struct LiveWallpaperSceneSettingsCard: View {
    @ObservedObject var controller: LiveWallpaperController

    var body: some View {
        SettingsCard(title: "Сцены и картинки", icon: "sparkles") {
            VStack(alignment: .leading, spacing: 12) {
                Picker("Курсор", selection: controller.scenePreferenceBinding(\.cursorMode)) {
                    ForEach(LiveWallpaperCursorMode.allCases) { Text($0.title).tag($0) }
                }
                .pickerStyle(.segmented)
                LiveWallpaperSettingsSlider(
                    title: "Сила реакции",
                    value: controller.scenePreferenceBinding(\.cursorStrength),
                    range: 0...1,
                    valueLabel: "\(Int(controller.preferences.scene.cursorStrength * 100))%"
                )
                .disabled(controller.preferences.scene.cursorMode == .off)
                LiveWallpaperSettingsSlider(
                    title: "Параллакс",
                    value: controller.scenePreferenceBinding(\.parallax),
                    range: 0...1,
                    valueLabel: controller.preferences.scene.parallax == 0
                        ? "Выключен" : "\(Int(controller.preferences.scene.parallax * 100))%"
                )
                LiveWallpaperSettingsSlider(
                    title: "Количество частиц",
                    value: controller.scenePreferenceBinding(\.density),
                    range: 0.25...2,
                    valueLabel: "\(Int(controller.preferences.scene.density * 100))%"
                )
                Picker("Частицы на картинках", selection: controller.scenePreferenceBinding(\.imageParticles)) {
                    ForEach(LiveWallpaperParticleStyle.allCases) { Text($0.title).tag($0) }
                }
                Picker("Частота кадров", selection: controller.scenePreferenceBinding(\.framesPerSecond)) {
                    Text("30 к/с").tag(30)
                    Text("60 к/с").tag(60)
                }
                .pickerStyle(.segmented)
                Text(controller.usesScenes
                     ? "Сцены следят за курсором без кликов: рабочий стол и иконки работают как обычно. 60 к/с плавнее, но заметнее расходует батарею."
                     : "Настройки применятся, когда на экране будет сцена или картинка из библиотеки.")
                    .settingsHintStyle()
            }
        }
    }
}
