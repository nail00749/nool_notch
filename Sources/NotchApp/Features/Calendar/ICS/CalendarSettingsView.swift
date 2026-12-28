import AppKit
import EventKit
import SwiftUI
import UniformTypeIdentifiers

struct CalendarSettingsView: View {
    @ObservedObject var store: ICSCalendarStore
    @ObservedObject var notificationSettings: CalendarNotificationSettings = .shared
    let onRefreshCalendar: () -> Void

    @State private var urlInput = ""
    @State private var nameInput = ""
    @State private var isAdding = false
    @State private var feedbackMessage: String?
    @State private var feedbackIsError = false

    private var hasSystemCalendarAccess: Bool {
        EKEventStore.authorizationStatus(for: .event) == .fullAccess
    }

    private var hasSubscriptions: Bool {
        store.sources.contains(where: \.isSubscription)
    }

    var body: some View {
        VStack(spacing: 12) {
            addSourceCard
            CalendarNotificationSettingsCard(settings: notificationSettings)
            if !store.sources.isEmpty {
                connectedSourcesCard
            }
            SystemCalendarsNotificationCard(
                settings: notificationSettings,
                hasSystemCalendarAccess: hasSystemCalendarAccess
            )
        }
    }

    private var addSourceCard: some View {
        SettingsCard(title: "Подключить ICS-календарь", icon: "calendar.badge.plus") {
            VStack(alignment: .leading, spacing: 10) {
                Text("Поддерживаются подписки по ссылке (Яндекс Календарь, Google, iCloud, webcal://) и локальные файлы .ics.")
                    .settingsHintStyle()

                VStack(alignment: .leading, spacing: 6) {
                    Text("Ссылка на ICS")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(.secondary)
                    TextField("https://calendar.yandex.ru/export/ics.xml?...", text: $urlInput)
                        .textFieldStyle(.roundedBorder)
                        .font(.system(size: 12))

                    Text("Название (необязательно)")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(.secondary)
                    TextField("Например: Яндекс Работа", text: $nameInput)
                        .textFieldStyle(.roundedBorder)
                        .font(.system(size: 12))
                }

                HStack(spacing: 8) {
                    SettingsActionButton(
                        title: isAdding ? "Загружаю…" : "Добавить по ссылке",
                        icon: "link.badge.plus",
                        isAccent: true
                    ) {
                        Task { await addSubscription() }
                    }
                    .disabled(isAdding || urlInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)

                    SettingsActionButton(
                        title: "Импортировать .ics",
                        icon: "doc.badge.plus"
                    ) {
                        pickAndImportFile()
                    }
                    .disabled(isAdding)
                }

                if let feedbackMessage {
                    Text(feedbackMessage)
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(feedbackIsError ? Color.signalAmber : Color.signalMint)
                        .fixedSize(horizontal: false, vertical: true)
                }

                Text("В Яндекс Календаре: Настройки календаря → Экспорт → скопируйте ссылку формата iCal (.ics). Подписки обновляются автоматически раз в 15 минут и по кнопке обновления.")
                    .settingsHintStyle()
            }
        }
    }

    private var connectedSourcesCard: some View {
        SettingsCard(title: "Подключённые ICS-календари", icon: "calendar") {
            VStack(alignment: .leading, spacing: 10) {
                ForEach(store.sources) { source in
                    let calendarID = "ics:\(source.id.uuidString)"
                    ICSCalendarSourceRow(
                        source: source,
                        isRefreshing: store.refreshingSourceIDs.contains(source.id),
                        notificationPreference: notificationSettings.preference(for: calendarID),
                        defaultLeadTimings: notificationSettings.defaultLeadTimings,
                        onToggle: { enabled in
                            store.setEnabled(enabled, for: source.id)
                            onRefreshCalendar()
                        },
                        onSelectNotification: { preference in
                            notificationSettings.setPreference(preference, for: calendarID)
                        },
                        onToggleCustomTiming: { timing in
                            notificationSettings.toggleCustomTiming(timing, for: calendarID)
                        },
                        onRefresh: {
                            Task {
                                await store.refreshSource(id: source.id)
                                onRefreshCalendar()
                            }
                        },
                        onRemove: {
                            notificationSettings.removeOverride(for: calendarID)
                            store.remove(id: source.id)
                            onRefreshCalendar()
                        }
                    )

                    if source.id != store.sources.last?.id {
                        Divider().overlay(NotchPalette.text.opacity(0.06))
                    }
                }

                if hasSubscriptions {
                    SettingsActionButton(
                        title: store.isRefreshingAny ? "Обновляю…" : "Обновить все подписки",
                        icon: "arrow.clockwise"
                    ) {
                        Task {
                            await store.refreshSubscriptionsIfNeeded(force: true)
                            onRefreshCalendar()
                        }
                    }
                    .disabled(store.isRefreshingAny)
                }
            }
        }
    }

    private func addSubscription() async {
        isAdding = true
        feedbackMessage = nil
        defer { isAdding = false }

        do {
            let source = try await store.addSubscription(
                urlString: urlInput,
                customName: nameInput
            )
            urlInput = ""
            nameInput = ""
            feedbackIsError = false
            feedbackMessage = "Календарь «\(source.name)» добавлен (событий: \(source.cachedEventCount))."
            onRefreshCalendar()
        } catch {
            feedbackIsError = true
            feedbackMessage = error.localizedDescription
        }
    }

    private func pickAndImportFile() {
        let panel = NSOpenPanel()
        panel.title = "Выберите файл календаря (.ics)"
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        var types: [UTType] = []
        if let icsType = UTType(filenameExtension: "ics") {
            types.append(icsType)
        }
        panel.allowedContentTypes = types.isEmpty ? [.data] : types

        guard panel.runModal() == .OK, let url = panel.url else { return }

        Task {
            isAdding = true
            feedbackMessage = nil
            defer { isAdding = false }
            do {
                let source = try await store.importFile(from: url, customName: nameInput)
                nameInput = ""
                feedbackIsError = false
                feedbackMessage = "Файл «\(source.name)» импортирован (событий: \(source.cachedEventCount))."
                onRefreshCalendar()
            } catch {
                feedbackIsError = true
                feedbackMessage = error.localizedDescription
            }
        }
    }
}

private struct ICSCalendarSourceRow: View {
    let source: ICSCalendarSource
    let isRefreshing: Bool
    let notificationPreference: CalendarNotificationPreference
    let defaultLeadTimings: [CalendarReminderLeadMinutes]
    let onToggle: (Bool) -> Void
    let onSelectNotification: (CalendarNotificationPreference) -> Void
    let onToggleCustomTiming: (CalendarReminderLeadMinutes) -> Void
    let onRefresh: () -> Void
    let onRemove: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 10) {
                Toggle("", isOn: Binding(get: { source.isEnabled }, set: { onToggle($0) }))
                    .labelsHidden()
                    .toggleStyle(.switch)
                    .controlSize(.small)
                    .tint(NotchPalette.accent)

                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        Text(source.name)
                            .font(.system(size: 12.5, weight: .semibold))
                            .foregroundStyle(NotchPalette.text)
                            .lineLimit(1)

                        Text(source.isSubscription ? "URL" : "ICS")
                            .font(.system(size: 9, weight: .bold, design: .monospaced))
                            .foregroundStyle(NotchPalette.accent)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(NotchPalette.accentSurface, in: Capsule())
                    }

                    Text(subtitleText)
                        .font(.system(size: 10.5, weight: .medium))
                        .foregroundStyle(NotchPalette.secondary)
                        .lineLimit(1)
                }

                Spacer(minLength: 6)

                CalendarLeadTimingsPicker(
                    selection: notificationPreference,
                    defaultTimings: defaultLeadTimings,
                    onSelectPreference: onSelectNotification,
                    onToggleCustomTiming: onToggleCustomTiming
                )

                if source.isSubscription {
                    Button(action: onRefresh) {
                        if isRefreshing {
                            ProgressView()
                                .controlSize(.mini)
                                .frame(width: 26, height: 26)
                        } else {
                            Image(systemName: "arrow.clockwise")
                                .font(.system(size: 11, weight: .semibold))
                                .frame(width: 26, height: 26)
                        }
                    }
                    .buttonStyle(NotchButtonStyle())
                    .disabled(isRefreshing)
                    .accessibilityLabel("Обновить \(source.name)")
                }

                Button(action: onRemove) {
                    Image(systemName: "trash")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(Color.signalCoral)
                        .frame(width: 26, height: 26)
                }
                .buttonStyle(NotchButtonStyle())
                .accessibilityLabel("Удалить \(source.name)")
            }

            if let error = source.lastError {
                Text(error)
                    .font(.system(size: 10.5, weight: .medium))
                    .foregroundStyle(Color.signalAmber)
                    .padding(.leading, 38)
            }
        }
        .padding(.vertical, 2)
    }

    private var subtitleText: String {
        var parts = [source.displayLocation, "\(source.cachedEventCount) соб."]
        if let syncedAt = source.lastSyncedAt {
            parts.append(syncedAt.formatted(date: .omitted, time: .shortened))
        }
        return parts.joined(separator: " · ")
    }
}
