import AppKit
import SwiftUI

struct NotchUpdatesSettingsSection: View {
    @ObservedObject var updateProvider: AppUpdateProvider

    var body: some View {
        VStack(spacing: 12) {
            SettingsCard(title: "Версия", icon: "shippingbox") {
                VStack(alignment: .leading, spacing: 10) {
                    DiagnosticRow(
                        title: "Установлена",
                        value: updateProvider.installedVersion.description,
                        showsDivider: updateProvider.state != .idle
                    )

                    updateStatusContent
                }
            }

            if case .result(let release, let availability) = updateProvider.state,
               availability == .updateAvailable {
                SettingsCard(title: "Что нового", icon: "sparkles") {
                    VStack(alignment: .leading, spacing: 10) {
                        Text(release.title)
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(NotchPalette.text.opacity(0.88))

                        Text(release.notes)
                            .font(.system(size: 10, weight: .medium))
                            .foregroundStyle(NotchPalette.text.opacity(0.62))
                            .textSelection(.enabled)
                            .lineLimit(14)

                        Text(AppUpdateProvider.homebrewCommand)
                            .font(.system(size: 10, weight: .medium, design: .monospaced))
                            .foregroundStyle(NotchPalette.accent)
                            .textSelection(.enabled)
                            .padding(10)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(
                                .primary.opacity(0.06),
                                in: RoundedRectangle(cornerRadius: 10, style: .continuous)
                            )

                        HStack(spacing: 8) {
                            SettingsActionButton(
                                title: "Скопировать команду",
                                icon: "doc.on.doc",
                                isAccent: true,
                                action: copyHomebrewCommand
                            )
                            SettingsActionButton(
                                title: "Открыть релиз",
                                icon: "arrow.up.right.square",
                                action: { NSWorkspace.shared.open(release.pageURL) }
                            )
                        }
                    }
                }
            }

            SettingsCard(title: "Как обновить", icon: "terminal") {
                Text("NooL App не запускает установку без подтверждения. Команда обновляет Homebrew и только cask `nool-notch`; настройки и Keychain сохраняются.")
                    .settingsHintStyle()
            }
        }
        .task {
            if updateProvider.state == .idle {
                await updateProvider.check()
            }
        }
    }

    @ViewBuilder
    private var updateStatusContent: some View {
        switch updateProvider.state {
        case .idle, .checking:
            HStack(spacing: 8) {
                ProgressView().controlSize(.small).tint(NotchPalette.accent)
                Text("Проверяю последний релиз…")
                    .settingsHintStyle()
            }
            .frame(minHeight: 40)
        case .result(let release, let availability):
            DiagnosticRow(
                title: "Последняя",
                value: release.version.description,
                isHealthy: availability != .updateAvailable,
                showsDivider: false
            )

            HStack(spacing: 8) {
                Image(systemName: availability == .updateAvailable
                    ? "arrow.down.circle.fill" : "checkmark.circle.fill")
                    .foregroundStyle(availability == .updateAvailable
                        ? Color.signalAmber : Color.signalMint)
                Text(updateStatusText(availability))
                    .foregroundStyle(NotchPalette.text.opacity(0.72))
                Spacer(minLength: 8)
                Button("Проверить снова") {
                    Task { await updateProvider.check() }
                }
                .buttonStyle(NotchButtonStyle())
                .foregroundStyle(NotchPalette.accent)
                .frame(minHeight: 40)
            }
            .font(.system(size: 11, weight: .semibold))
        case .failed(let message):
            Text(message)
                .settingsHintStyle()
                .foregroundStyle(Color.signalAmber)
            SettingsActionButton(
                title: "Повторить проверку",
                icon: "arrow.clockwise",
                action: { Task { await updateProvider.check() } }
            )
        }
    }

    private func updateStatusText(_ availability: AppUpdateAvailability) -> String {
        switch availability {
        case .updateAvailable: "Доступно обновление"
        case .upToDate: "Установлена актуальная версия"
        case .developmentBuild: "Сборка новее опубликованного релиза"
        }
    }

    private func copyHomebrewCommand() {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(
            AppUpdateProvider.homebrewCommand,
            forType: .string
        )
    }
}
