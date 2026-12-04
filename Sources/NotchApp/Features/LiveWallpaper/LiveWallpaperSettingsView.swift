import SwiftUI

struct LiveWallpaperSettingsView: View {
    @ObservedObject var controller: LiveWallpaperController
    @ObservedObject var model: NotchViewModel
    @State private var target: LiveWallpaperTarget = .allDisplays

    var body: some View {
        VStack(spacing: 12) {
            SettingsCard(title: "Живые обои", icon: "play.rectangle") {
                VStack(alignment: .leading, spacing: 12) {
                    Toggle("Показывать живые обои на рабочем столе", isOn: controller.preferenceBinding(\.enabled))
                        .frame(minHeight: 40)
                    Text(statusText)
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(NotchPalette.accent)
                        .fixedSize(horizontal: false, vertical: true)
                    Text("Видео зацикливается под иконками рабочего стола на всех дисплеях и не перехватывает клики.")
                        .settingsHintStyle()
                }
            }

            if controller.displays.count > 1 {
                LiveWallpaperDisplaysCard(controller: controller, target: $target)
            }

            LiveWallpaperLibraryCard(controller: controller, target: target)

            if controller.usesWallpaperEngine {
                SettingsCard(title: "Wallpaper Engine", icon: "sparkles.tv") {
                    Picker("Частота кадров", selection: controller.scenePreferenceBinding(\.framesPerSecond)) {
                        Text("30 FPS").tag(30)
                        Text("60 FPS").tag(60)
                    }
                    .pickerStyle(.segmented)
                }
            }

            SettingsCard(title: "Воспроизведение", icon: "slider.horizontal.3") {
                VStack(alignment: .leading, spacing: 12) {
                    Picker("Масштаб", selection: controller.preferenceBinding(\.scaleMode)) {
                        ForEach(LiveWallpaperScaleMode.allCases) { Text($0.title).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    LiveWallpaperSettingsSlider(
                        title: "Громкость видео",
                        value: controller.preferenceBinding(\.volume),
                        range: 0...1,
                        valueLabel: controller.preferences.volume == 0
                            ? "Без звука" : "\(Int(controller.preferences.volume * 100))%"
                    )
                    LiveWallpaperSettingsSlider(
                        title: "Скорость видео",
                        value: controller.preferenceBinding(\.playbackRate),
                        range: 0.25...2,
                        valueLabel: String(format: "%.2g×", controller.preferences.playbackRate)
                    )
                }
            }

            LiveWallpaperSceneSettingsCard(controller: controller)

            LiveWallpaperOverlaySettingsCard(controller: controller, model: model)

            SettingsCard(title: "Энергосбережение", icon: "leaf") {
                VStack(alignment: .leading, spacing: 10) {
                    Toggle("Пауза от батареи и в режиме энергосбережения",
                           isOn: controller.preferenceBinding(\.pausesOnBattery))
                        .frame(minHeight: 32)
                    Toggle("Пауза, когда рабочий стол закрыт окнами",
                           isOn: controller.preferenceBinding(\.pausesWhenCovered))
                        .frame(minHeight: 32)
                    Text("Во сне и на экране блокировки видео всегда останавливается. На паузе остаётся последний кадр.")
                        .settingsHintStyle()
                }
            }

            SettingsCard(title: "Системные обои", icon: "photo") {
                VStack(alignment: .leading, spacing: 10) {
                    Toggle("Ставить кадр обоев системными обоями",
                           isOn: controller.preferenceBinding(\.syncsSystemWallpaper))
                        .frame(minHeight: 32)
                    Text("Кадр видео, картинку или снимок сцены видно на экране блокировки, в Mission Control, при переключении Spaces и после выхода из NooL — убирает мелькание стандартных обоев macOS. Прежние обои автоматически не возвращаются, их можно выбрать в Системных настройках.")
                        .settingsHintStyle()
                }
            }

            if let message = controller.message {
                Text(message).settingsHintStyle()
                    .foregroundStyle(Color.signalCoral)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .font(.system(size: 12, weight: .medium, design: .default))
        .task { controller.reloadLibrary() }
        .onChange(of: controller.displays) { _, displays in
            if case .display(let key) = target, !displays.contains(where: { $0.key == key }) { target = .allDisplays }
        }
    }

    private var statusText: String {
        switch controller.playbackState {
        case .playing:
            let count = controller.activeDisplays.count
            return count == controller.displays.count
                ? "Воспроизводится на всех экранах"
                : "Воспроизводится на экранах: \(count) из \(controller.displays.count)"
        case .paused(let reason): return reason.title
        case .hidden:
            if controller.items.isEmpty { return "Добавьте видео, чтобы включить живые обои." }
            else if controller.activeDisplays.isEmpty { return "Выберите обои в библиотеке." }
            else { return "Выключено" }
        }
    }
}
