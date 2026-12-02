import AppKit
import SwiftUI

/// One list both shows what each display plays and picks where the next chosen video goes.
struct LiveWallpaperDisplaysCard: View {
    @ObservedObject var controller: LiveWallpaperController
    @Binding var target: LiveWallpaperTarget

    var body: some View {
        SettingsCard(title: "Экраны", icon: "display.2") {
            VStack(alignment: .leading, spacing: 6) {
                targetRow(.allDisplays, icon: "rectangle.on.rectangle", title: "Все экраны",
                          subtitle: sharedSummary, fileName: controller.preferences.selectedFileName,
                          resetAction: resetAllAction,
                          resetHelp: "Убрать свои обои у всех экранов")
                ForEach(controller.displays) { display in
                    targetRow(.display(display.key),
                              icon: CGDisplayIsBuiltin(display.displayID) != 0 ? "laptopcomputer" : "display",
                              title: display.name,
                              subtitle: displaySummary(display),
                              fileName: controller.preferences.fileName(forDisplay: display.key),
                              resetAction: resetAction(for: display),
                              resetHelp: "Показывать общее видео")
                }
                Text(targetHint).settingsHintStyle().padding(.top, 4)
            }
        }
    }

    private var targetHint: String {
        switch target {
        case .allDisplays:
            "Общее видео показывают все экраны без своего выбора."
        case .display(let key):
            controller.preferences.displayFileNames[key] == nil
                ? "Экран показывает общее видео. Выберите ролик ниже, чтобы задать ему свои обои."
                : "У экрана свои обои, остальные экраны не меняются."
        }
    }

    private func targetRow(_ rowTarget: LiveWallpaperTarget, icon: String, title: String, subtitle: String,
                           fileName: String?, resetAction: (() -> Void)?, resetHelp: String) -> some View {
        let isSelected = target == rowTarget
        return HStack(spacing: 12) {
            Button { target = rowTarget } label: {
                HStack(spacing: 12) {
                    LiveWallpaperPosterView(controller: controller, fileName: fileName, cornerRadius: 6)
                        .frame(width: 72, height: 45)
                    VStack(alignment: .leading, spacing: 2) {
                        Label(title, systemImage: icon)
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(NotchPalette.text)
                            .lineLimit(1)
                        Text(subtitle)
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(NotchPalette.secondary)
                            .lineLimit(1).truncationMode(.middle)
                    }
                    Spacer(minLength: 8)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityAddTraits(isSelected ? .isSelected : [])
            if let resetAction {
                Button(action: resetAction) {
                    Image(systemName: "arrow.uturn.backward.circle")
                        .font(.system(size: 15, weight: .medium))
                        .frame(width: 32, height: 32)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .foregroundStyle(NotchPalette.secondary)
                .help(resetHelp)
                .accessibilityLabel(resetHelp)
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
        .background(NotchPalette.accent.opacity(isSelected ? 0.12 : 0),
                    in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(NotchPalette.accent.opacity(isSelected ? 0.6 : 0), lineWidth: 1)
        }
    }

    private var resetAllAction: (() -> Void)? {
        guard !controller.preferences.displayFileNames.isEmpty else { return nil }
        return { controller.resetAllDisplays() }
    }

    private func resetAction(for display: LiveWallpaperDisplay) -> (() -> Void)? {
        guard controller.hasOverride(display) else { return nil }
        return { controller.resetDisplay(display.key) }
    }

    private var sharedSummary: String {
        controller.item(named: controller.preferences.selectedFileName)?.title ?? "Не выбрано"
    }

    private func displaySummary(_ display: LiveWallpaperDisplay) -> String {
        let name = controller.item(named: controller.preferences.fileName(forDisplay: display.key))?.title
        guard let name else { return "Системные обои" }
        return controller.hasOverride(display) ? "Свои · \(name)" : "Общие · \(name)"
    }
}
