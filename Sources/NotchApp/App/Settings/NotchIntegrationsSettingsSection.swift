import SwiftUI

struct NotchIntegrationsSettingsSection: View {
    @ObservedObject var codeReviewIntegrations: CodeReviewIntegrationStore
    let onRefreshCodeReview: () -> Void

    @AppStorage(UserDefaultsAppPreferences.cliHooksEnabledKey)
    private var cliHooksEnabled = false
    @State private var cliHooksMessage: String?

    init(
        codeReviewIntegrations: CodeReviewIntegrationStore,
        onRefreshCodeReview: @escaping () -> Void
    ) {
        self.codeReviewIntegrations = codeReviewIntegrations
        self.onRefreshCodeReview = onRefreshCodeReview
    }

    var body: some View {
        VStack(spacing: 12) {
            SettingsCard(title: "CLI agents", icon: "terminal") {
                VStack(alignment: .leading, spacing: 10) {
                    Toggle(
                        "Разрешить approval из NooL App",
                        isOn: Binding(
                            get: { cliHooksEnabled },
                            set: configureCLIHooks
                        )
                    )
                    .tint(NotchPalette.accent)

                    Text("Выключено по умолчанию. После включения NooL App добавит только свои hook-записи Codex CLI и Claude Code; выключение удалит их, сохранив чужие настройки.")
                        .settingsHintStyle()

                    if let cliHooksMessage {
                        Text(cliHooksMessage)
                            .settingsHintStyle()
                            .foregroundStyle(cliHooksEnabled ? Color.signalMint : Color.signalAmber)
                    }
                }
                .font(.system(size: 12, weight: .medium))
            }

            SettingsCard(title: "PR/CI", icon: "arrow.triangle.branch") {
                VStack(alignment: .leading, spacing: 10) {
                    Text("NooL App определяет GitHub или GitLab по remote репозитория активной или недавней AI-сессии.")
                        .settingsHintStyle()

                    ForEach(codeReviewIntegrations.statuses) { status in
                        CodeReviewIntegrationRow(
                            status: status,
                            onSetup: { host in
                                codeReviewIntegrations.beginSetup(for: status, host: host)
                            }
                        )

                        if status.id != codeReviewIntegrations.statuses.last?.id {
                            Divider().overlay(NotchPalette.text.opacity(0.06))
                        }
                    }

                    if codeReviewIntegrations.statuses.isEmpty {
                        ProgressView()
                            .controlSize(.small)
                            .tint(NotchPalette.accent)
                            .frame(maxWidth: .infinity, minHeight: 48)
                    }

                    if let message = codeReviewIntegrations.message {
                        Text(message)
                            .settingsHintStyle()
                            .foregroundStyle(Color.signalAmber)
                    }

                    SettingsActionButton(
                        title: codeReviewIntegrations.isRefreshing ? "Проверяю…" : "Проверить снова",
                        icon: "arrow.clockwise",
                        action: onRefreshCodeReview
                    )
                    .disabled(codeReviewIntegrations.isRefreshing)
                }
            }

            SettingsCard(title: "Безопасность", icon: "lock.shield") {
                Text("Авторизацией и хранением credentials управляют gh и glab через macOS Keychain. NooL App не запрашивает, не копирует и не логирует токены.")
                    .settingsHintStyle()
            }
        }
    }

    private func configureCLIHooks(_ isEnabled: Bool) {
        let previous = cliHooksEnabled
        do {
            if isEnabled {
                try CodexCLIHookInstaller.install()
                cliHooksMessage = "CLI hooks подключены"
            } else {
                try CodexCLIHookInstaller.uninstall()
                cliHooksMessage = "CLI hooks отключены"
            }
            cliHooksEnabled = isEnabled
        } catch {
            cliHooksEnabled = previous
            cliHooksMessage = isEnabled
                ? "Не удалось подключить CLI hooks"
                : "Не удалось отключить CLI hooks"
        }
    }
}
