import SwiftUI

struct NotchMusicSettingsSection: View {
    @ObservedObject var model: NotchViewModel

    var body: some View {
        SettingsCard(title: "Диагностика", icon: "waveform") {
            VStack(spacing: 0) {
                DiagnosticRow(
                    title: "Состояние",
                    value: healthText,
                    isHealthy: musicHealth == .active
                )
                DiagnosticRow(
                    title: "Подпись",
                    value: signingText,
                    isHealthy: hasStableSigning
                )
                DiagnosticRow(
                    title: "Источник",
                    value: model.nowPlayingDiagnostics.source.displayName,
                    isHealthy: model.nowPlayingDiagnostics.source != .unavailable
                )
                DiagnosticRow(
                    title: "Приложение",
                    value: model.nowPlayingDiagnostics.applicationName ?? "Не определено"
                )
                DiagnosticRow(
                    title: "Доступ",
                    value: accessText,
                    isHealthy: model.nowPlayingDiagnostics.requiresAccessibilityAccess == false
                )
                DiagnosticRow(
                    title: "Обновлено",
                    value: lastUpdateText,
                    showsDivider: false
                )

                HStack(spacing: 8) {
                    SettingsActionButton(
                        title: "Обновить",
                        icon: "arrow.clockwise",
                        action: model.refreshNowPlaying
                    )
                    SettingsActionButton(
                        title: "Системные настройки",
                        icon: "gearshape",
                        isAccent: model.nowPlayingDiagnostics.requiresAccessibilityAccess,
                        action: model.openAccessibilitySettings
                    )
                }
                .padding(.top, 12)
            }
        }
    }

    private var musicHealth: NowPlayingHealth {
        model.nowPlayingDiagnostics.health(at: Date())
    }

    private var healthText: String {
        switch musicHealth {
        case .active:
            "Работает"
        case .playerNotFound:
            "Плеер не найден"
        case .accessibilityRequired:
            "Нужно разрешение Accessibility"
        case .stale:
            "Данные устарели"
        }
    }

    private var hasStableSigning: Bool {
        Bundle.main.object(forInfoDictionaryKey: "NotchAppSigningMode") as? String == "stable"
    }

    private var signingText: String {
        hasStableSigning ? "Стабильная" : "Ad-hoc — доступ может сброситься"
    }

    private var accessText: String {
        if model.nowPlayingDiagnostics.requiresAccessibilityAccess {
            return "Нужно разрешение"
        }
        return model.nowPlayingDiagnostics.source == .accessibility ? "Разрешён" : "Не требуется"
    }

    private var lastUpdateText: String {
        guard let date = model.nowPlayingDiagnostics.lastSuccessfulUpdate else {
            return "Нет данных"
        }
        return date.formatted(date: .omitted, time: .standard)
    }
}

private extension NowPlayingSource {
    var displayName: String {
        switch self {
        case .unavailable: "Нет данных"
        case .mediaRemote: "MediaRemote"
        case .accessibility: "Универсальный доступ"
        }
    }
}
