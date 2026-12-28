import AppKit
import SwiftUI

struct MacCleanerSettingsView: View {
    @ObservedObject var store: MacCleanerStore
    @ObservedObject var preferences: MacCleanerPreferences
    let openCleaner: () -> Void

    init(store: MacCleanerStore = .shared, openCleaner: @escaping () -> Void) {
        self.store = store
        self.preferences = store.preferences
        self.openCleaner = openCleaner
    }

    var body: some View {
        VStack(spacing: 12) {
            SettingsCard(title: "Очистка Mac", icon: "bubbles.and.sparkles") {
                VStack(alignment: .leading, spacing: 10) {
                    Text("Находит и безопасно очищает кэши приложений, логи, мусор Xcode и пакетных менеджеров, загрузки мессенджеров, крупные файлы и хвосты удалённых программ.")
                        .settingsHintStyle()

                    HStack(spacing: 10) {
                        SettingsActionButton(title: "Открыть Очистку Mac", icon: "bubbles.and.sparkles", isAccent: true) {
                            openCleaner()
                        }
                        if store.totalFreedAllTimeBytes > 0 {
                            Text("Очищено всего: \(MacCleanerByteFormatter.string(store.totalFreedAllTimeBytes))")
                                .font(.system(size: 11.5, weight: .semibold))
                                .monospacedDigit()
                                .foregroundStyle(NotchPalette.accent)
                                .fixedSize()
                        }
                    }
                }
            }

            SettingsCard(title: "Способ удаления и фильтры", icon: "slider.horizontal.3") {
                VStack(alignment: .leading, spacing: 12) {
                    Picker("Удаление файлов", selection: $preferences.deletionMode) {
                        ForEach(MacCleanerDeletionMode.allCases) { mode in
                            Text(mode.title).tag(mode)
                        }
                    }
                    .pickerStyle(.segmented)

                    Text(preferences.deletionMode.description)
                        .settingsHintStyle()

                    Divider()

                    Picker("Хранение медиа мессенджеров", selection: $preferences.messengerRetention) {
                        ForEach(MacCleanerRetentionPeriod.allCases) { period in
                            Text(period.title).tag(period)
                        }
                    }

                    HStack(spacing: 12) {
                        Picker("Крупные файлы от", selection: $preferences.largeFileMinMB) {
                            ForEach(MacCleanerLargeFileFilterOptions.minSizeMB, id: \.self) { mb in
                                Text(MacCleanerLargeFileFilterOptions.sizeLabel(mb)).tag(mb)
                            }
                        }

                        Picker("Возраст файлов", selection: $preferences.largeFileMinAgeDays) {
                            ForEach(MacCleanerLargeFileFilterOptions.fullAgeDays, id: \.days) { option in
                                Text(option.label).tag(option.days)
                            }
                        }
                    }
                }
            }

            SettingsCard(title: "Исключения", icon: "shield.lefthalf.filled") {
                VStack(alignment: .leading, spacing: 10) {
                    Text("Указанные папки и файлы полностью пропускаются при сканировании и защищены от удаления.")
                        .settingsHintStyle()

                    if preferences.customExclusions.isEmpty {
                        Text("Список исключений пуст.")
                            .font(.system(size: 11.5))
                            .foregroundStyle(NotchPalette.secondary)
                    } else {
                        ForEach(preferences.customExclusions, id: \.self) { path in
                            HStack(spacing: 8) {
                                Image(systemName: "folder.badge.questionmark")
                                    .foregroundStyle(NotchPalette.secondary)
                                Text(path)
                                    .font(.system(size: 11.5))
                                    .lineLimit(1)
                                    .truncationMode(.middle)
                                Spacer()
                                Button {
                                    preferences.removeExclusion(path)
                                } label: {
                                    Image(systemName: "xmark.circle.fill")
                                        .foregroundStyle(NotchPalette.secondary)
                                }
                                .buttonStyle(.plain)
                                .accessibilityLabel("Удалить исключение \(path)")
                            }
                        }
                    }

                    Button("Добавить папку или файл…", action: addExclusionPanel)
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                }
            }

            SettingsCard(title: "Доступ и история", icon: "lock.shield") {
                VStack(alignment: .leading, spacing: 10) {
                    DiagnosticRow(
                        title: "Полный доступ к диску",
                        value: store.hasFullDiskAccess ? "Разрешено" : "Не разрешено",
                        isHealthy: store.hasFullDiskAccess,
                        showsDivider: !store.history.isEmpty
                    )

                    HStack(spacing: 10) {
                        Button("Системные настройки…", action: store.openFullDiskAccessSettings)
                            .buttonStyle(.bordered)
                            .controlSize(.small)

                        if !store.history.isEmpty {
                            Spacer()
                            Button("Очистить историю (\(store.history.count))", role: .destructive) {
                                store.clearHistory()
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                        }
                    }
                }
            }
        }
        .font(.system(size: 12))
        .onAppear { store.refreshEnvironmentStatus() }
    }

    private func addExclusionPanel() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = true
        panel.allowsMultipleSelection = true
        panel.prompt = "Добавить в исключения"
        if panel.runModal() == .OK {
            for url in panel.urls {
                preferences.addExclusion(url.path)
            }
        }
    }
}
