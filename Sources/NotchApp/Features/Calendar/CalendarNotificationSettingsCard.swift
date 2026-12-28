import AppKit
import EventKit
import SwiftUI
import UserNotifications

struct CalendarNotificationSettingsCard: View {
    @ObservedObject var settings: CalendarNotificationSettings
    @State private var authorizationStatus: UNAuthorizationStatus = .notDetermined

    private var isAuthorized: Bool {
        switch authorizationStatus {
        case .authorized, .provisional, .ephemeral: true
        default: false
        }
    }

    var body: some View {
        SettingsCard(title: "Уведомления о событиях", icon: "bell.badge") {
            VStack(alignment: .leading, spacing: 10) {
                Toggle("Отправлять системные уведомления о встречах", isOn: $settings.notificationsEnabled)
                    .font(.system(size: 12, weight: .medium))
                    .tint(NotchPalette.accent)

                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 8) {
                        Text("Напоминания по умолчанию")
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(NotchPalette.secondary)

                        Spacer(minLength: 8)

                        Text(CalendarReminderLeadMinutes.summary(for: settings.defaultLeadTimings))
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(NotchPalette.text)
                            .lineLimit(1)
                    }

                    CalendarDefaultLeadTimingsSelector(
                        selectedTimings: settings.defaultLeadTimings
                    ) { timing in
                        settings.toggleDefaultLeadTiming(timing)
                    }
                }

                if settings.notificationsEnabled && !isAuthorized {
                    HStack(spacing: 8) {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .font(.system(size: 11))
                            .foregroundStyle(Color.signalAmber)
                        Text(authorizationStatus == .denied
                             ? "Уведомления запрещены в Системных настройках macOS."
                             : "Нужно разрешение macOS для показа баннеров.")
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(Color.signalAmber)
                        Spacer(minLength: 4)
                    }

                    SettingsActionButton(
                        title: authorizationStatus == .denied
                            ? "Открыть настройки уведомлений"
                            : "Разрешить уведомления",
                        icon: "bell"
                    ) {
                        Task { await requestOrOpenNotificationSettings() }
                    }
                }

                Text("Можно выбрать сразу несколько таймингов (например, за 15 мин и в момент начала). Для каждого ICS-календаря и системного календаря ниже можно задать свой набор напоминаний или выключить их. Самое раннее выбранное время также используется для таймера в чёлке.")
                    .settingsHintStyle()
            }
        }
        .task {
            await refreshAuthorizationStatus()
        }
    }

    private func refreshAuthorizationStatus() async {
        guard Bundle.main.bundleURL.pathExtension == "app" else { return }
        let status = await UNUserNotificationCenter.current().notificationSettings().authorizationStatus
        authorizationStatus = status
    }

    private func requestOrOpenNotificationSettings() async {
        if authorizationStatus == .denied {
            if let url = URL(string: "x-apple.systempreferences:com.apple.Notifications-Settings.extension") {
                NSWorkspace.shared.open(url)
            }
            return
        }
        guard Bundle.main.bundleURL.pathExtension == "app" else { return }
        _ = try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound])
        await refreshAuthorizationStatus()
    }
}

struct SystemCalendarsNotificationCard: View {
    @ObservedObject var settings: CalendarNotificationSettings
    let hasSystemCalendarAccess: Bool
    @State private var systemCalendars: [SystemCalendarItem] = []

    private struct SystemCalendarItem: Identifiable {
        let id: String
        let title: String
        let color: Color
    }

    var body: some View {
        SettingsCard(title: "Системный календарь macOS", icon: "apple.logo") {
            VStack(alignment: .leading, spacing: 10) {
                DiagnosticRow(
                    title: "Доступ к macOS Calendar",
                    value: hasSystemCalendarAccess ? "Подключён" : "Нет доступа",
                    isHealthy: hasSystemCalendarAccess,
                    showsDivider: !systemCalendars.isEmpty
                )

                if !systemCalendars.isEmpty {
                    VStack(spacing: 8) {
                        ForEach(systemCalendars) { item in
                            HStack(spacing: 8) {
                                Circle()
                                    .fill(item.color)
                                    .frame(width: 8, height: 8)

                                Text(item.title)
                                    .font(.system(size: 12, weight: .medium))
                                    .foregroundStyle(NotchPalette.text)
                                    .lineLimit(1)

                                Spacer(minLength: 8)

                                CalendarLeadTimingsPicker(
                                    selection: settings.preference(for: item.id),
                                    defaultTimings: settings.defaultLeadTimings,
                                    onSelectPreference: { preference in
                                        settings.setPreference(preference, for: item.id)
                                    },
                                    onToggleCustomTiming: { timing in
                                        settings.toggleCustomTiming(timing, for: item.id)
                                    }
                                )
                            }
                        }
                    }
                }

                Text("ICS-календари работают вместе с системным календарём macOS или полностью автономно, даже если доступ к macOS Calendar не выдан.")
                    .settingsHintStyle()
            }
        }
        .onAppear {
            loadSystemCalendars()
        }
    }

    private func loadSystemCalendars() {
        guard hasSystemCalendarAccess else {
            systemCalendars = []
            return
        }
        let store = EKEventStore()
        systemCalendars = store.calendars(for: .event)
            .sorted { $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending }
            .map { calendar in
                let color = calendar.cgColor.map { Color(cgColor: $0) } ?? NotchPalette.accent
                return SystemCalendarItem(
                    id: "ek:\(calendar.calendarIdentifier)",
                    title: calendar.title,
                    color: color
                )
            }
    }
}
