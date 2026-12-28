import SwiftUI

struct MacCleanerOverviewView: View {
    @ObservedObject var store: MacCleanerStore
    let onOpenSection: (MacCleanerSection) -> Void

    @Environment(\.colorScheme) private var colorScheme

    private var cardBackground: Color {
        colorScheme == .dark
            ? Color.white.opacity(0.045)
            : Color(nsColor: .controlBackgroundColor)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            MacCleanerDiskOverviewCard(
                disk: store.diskOverview,
                selectedBytes: store.selectedTotalBytes,
                cardBackground: cardBackground
            )

            if let report = store.lastCleanReport {
                cleanReportBanner(report)
            }

            if !store.skippedPermissionPaths.isEmpty || (!store.hasFullDiskAccess && store.lastScanDate != nil) {
                fullDiskAccessBanner
            }

            if store.isScanning {
                scanningCard
            } else if store.lastScanDate == nil {
                initialScanHero
            } else {
                categorySummaryGrid
            }

            if !store.history.isEmpty {
                recentHistoryCard
            }
        }
    }

    private var initialScanHero: some View {
        VStack(spacing: 14) {
            Image(systemName: "bubbles.and.sparkles")
                .font(.system(size: 38, weight: .light))
                .foregroundStyle(NotchPalette.accent)
                .frame(width: 70, height: 70)
                .background(NotchPalette.accentSurface, in: Circle())
                .overlay {
                    Circle().strokeBorder(NotchPalette.accentBorder, lineWidth: 1)
                }

            VStack(spacing: 5) {
                Text("Умное сканирование Mac")
                    .font(.system(size: 17, weight: .semibold))
                Text("Найдёт системные кэши, логи, мусор Xcode и пакетных менеджеров, загрузки мессенджеров, крупные файлы и хвосты удалённых программ. Ничего не удаляется без подтверждения.")
                    .font(.system(size: 12))
                    .foregroundStyle(NotchPalette.secondary)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: 480)
            }

            Button { store.startFullScan() } label: {
                Label("Сканировать Mac", systemImage: "magnifyingglass")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Color.black.opacity(0.88))
                    .padding(.horizontal, 22)
                    .frame(height: 36)
                    .background(NotchPalette.accent, in: Capsule())
            }
            .buttonStyle(NotchButtonStyle())
            .padding(.top, 4)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 32)
        .padding(.horizontal, 20)
        .background(cardBackground, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(NotchPalette.border, lineWidth: 0.75)
                .allowsHitTesting(false)
        }
    }

    private var scanningCard: some View {
        VStack(spacing: 14) {
            ProgressView(value: store.scanProgress)
                .progressViewStyle(.linear)
                .tint(NotchPalette.accent)
                .frame(maxWidth: 380)

            HStack(spacing: 8) {
                ProgressView().controlSize(.small)
                Text(store.scanStatusText.isEmpty ? "Сканирование…" : store.scanStatusText)
                    .font(.system(size: 12.5, weight: .medium))
                    .foregroundStyle(NotchPalette.text)
            }

            Button("Остановить", action: store.cancelScan)
                .buttonStyle(.bordered)
                .controlSize(.small)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 36)
        .padding(.horizontal, 24)
        .background(cardBackground, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(NotchPalette.border, lineWidth: 0.75)
                .allowsHitTesting(false)
        }
    }

    private var categorySummaryGrid: some View {
        let sections: [MacCleanerSection] = [
            .systemJunk,
            .developerJunk,
            .messengersAndBrowsers,
            .largeFiles,
            .uninstaller,
        ]
        return VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Text("Результаты сканирования")
                    .font(.system(size: 13.5, weight: .semibold))
                Spacer()
                if let scannedAt = store.lastScanDate {
                    Text("Обновлено \(scannedAt.formatted(date: .omitted, time: .shortened))")
                        .font(.system(size: 11))
                        .foregroundStyle(NotchPalette.secondary)
                }
                Button("Безопасные") { store.selectSafeItems() }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .disabled(store.items.isEmpty)
                Button("Снять всё") { store.deselectAll() }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .disabled(store.selectedItemIDs.isEmpty)
            }

            LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)], spacing: 12) {
                ForEach(sections) { section in
                    sectionCard(section)
                }
            }
        }
    }

    private func sectionCard(_ section: MacCleanerSection) -> some View {
        let sectionItems = store.items(for: section)
        let foundBytes = store.totalBytes(for: section)
        let selectedBytes = store.selectedBytes(for: section)
        let hasSelected = selectedBytes > 0
        let count = section == .uninstaller ? store.apps.count : sectionItems.count
        let subtitle: String = {
            if section == .uninstaller {
                let leftoversCount = sectionItems.count
                return leftoversCount > 0
                    ? "\(count) прил. · \(leftoversCount) хвостов"
                    : "\(count) установленных приложений"
            }
            return count == 0 ? "Чисто" : "\(count) объектов"
        }()

        return VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                if !sectionItems.isEmpty {
                    Toggle("", isOn: Binding(
                        get: { hasSelected },
                        set: { _ in store.toggleSectionSelection(section) }
                    ))
                    .toggleStyle(.checkbox)
                    .labelsHidden()
                    .help(hasSelected ? "Снять весь раздел «\(section.title)»" : "Выбрать раздел «\(section.title)»")
                    .accessibilityLabel(hasSelected ? "Снять раздел \(section.title)" : "Выбрать раздел \(section.title)")
                }

                Button { onOpenSection(section) } label: {
                    HStack(spacing: 10) {
                        Image(systemName: section.iconName)
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(hasSelected ? NotchPalette.accent : NotchPalette.secondary)
                            .frame(width: 32, height: 32)
                            .background(
                                hasSelected ? NotchPalette.accentSurface : NotchPalette.raised,
                                in: RoundedRectangle(cornerRadius: 9, style: .continuous)
                            )

                        VStack(alignment: .leading, spacing: 2) {
                            Text(section.title)
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundStyle(NotchPalette.text)
                            Text(subtitle)
                                .font(.system(size: 11))
                                .foregroundStyle(NotchPalette.secondary)
                        }
                        Spacer(minLength: 4)
                        Image(systemName: "chevron.right")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(NotchPalette.muted)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }

            Button { onOpenSection(section) } label: {
                HStack(alignment: .firstTextBaseline) {
                    Text(foundBytes > 0 ? MacCleanerByteFormatter.string(foundBytes) : "0 Б")
                        .font(.system(size: 18, weight: .bold, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(foundBytes > 0 ? NotchPalette.text : NotchPalette.muted)
                    Spacer()
                    if hasSelected {
                        Text("Выбрано \(MacCleanerByteFormatter.string(selectedBytes))")
                            .font(.system(size: 10.5, weight: .semibold))
                            .monospacedDigit()
                            .foregroundStyle(NotchPalette.accent)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 3)
                            .background(NotchPalette.accentSurface, in: Capsule())
                    } else if !sectionItems.isEmpty {
                        Text("Пропущено")
                            .font(.system(size: 10.5, weight: .medium))
                            .foregroundStyle(NotchPalette.muted)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 3)
                            .background(NotchPalette.raised, in: Capsule())
                    }
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(cardBackground, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(hasSelected ? NotchPalette.accentBorder : NotchPalette.border, lineWidth: 0.75)
                .allowsHitTesting(false)
        }
    }

    private func cleanReportBanner(_ report: MacCleanerCleanReport) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                Image(systemName: report.failures.isEmpty ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                    .foregroundStyle(report.failures.isEmpty ? Color.signalMint : Color.signalAmber)
                Text("Освобождено \(MacCleanerByteFormatter.string(report.freedBytes)) · объектов: \(report.cleanedItemsCount)")
                    .font(.system(size: 12.5, weight: .semibold))
                    .monospacedDigit()
                Spacer()
                Text(report.deletionMode == .moveToTrash ? "Перемещено в Корзину" : "Удалено навсегда")
                    .font(.system(size: 11))
                    .foregroundStyle(NotchPalette.secondary)
                Button { store.lastCleanReport = nil } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(NotchPalette.secondary)
                        .frame(width: 20, height: 20)
                }
                .buttonStyle(.plain)
                .help("Скрыть отчёт")
            }
            if !report.failures.isEmpty {
                Text("Пропущено из-за прав или блокировки: \(report.failures.count). Первая причина: \(report.failures[0].reason)")
                    .font(.system(size: 11))
                    .foregroundStyle(NotchPalette.secondary)
            }
        }
        .padding(12)
        .background(
            (report.failures.isEmpty ? Color.signalMint : Color.signalAmber).opacity(0.10),
            in: RoundedRectangle(cornerRadius: 12, style: .continuous)
        )
        .overlay {
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder((report.failures.isEmpty ? Color.signalMint : Color.signalAmber).opacity(0.32), lineWidth: 0.75)
        }
    }

    private var fullDiskAccessBanner: some View {
        HStack(alignment: .center, spacing: 10) {
            Image(systemName: "lock.shield")
                .font(.system(size: 15))
                .foregroundStyle(Color.signalAmber)
            VStack(alignment: .leading, spacing: 2) {
                Text("Некоторые папки защищены macOS (например, Корзина или кэш Safari)")
                    .font(.system(size: 12, weight: .semibold))
                Text("Выдайте NooL App «Полный доступ к диску» в Системных настройках для более глубокой очистки.")
                    .font(.system(size: 11))
                    .foregroundStyle(NotchPalette.secondary)
            }
            Spacer(minLength: 8)
            Button("Открыть настройки…", action: store.openFullDiskAccessSettings)
                .buttonStyle(.bordered)
                .controlSize(.small)
        }
        .padding(12)
        .background(cardBackground, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(Color.signalAmber.opacity(0.35), lineWidth: 0.75)
        }
    }

    private var recentHistoryCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Label("Последние очистки", systemImage: "clock.arrow.circlepath")
                    .font(.system(size: 12.5, weight: .semibold))
                Spacer()
                Text("Всего: \(MacCleanerByteFormatter.string(store.totalFreedAllTimeBytes))")
                    .font(.system(size: 11, weight: .semibold))
                    .monospacedDigit()
                    .foregroundStyle(NotchPalette.accent)
            }

            ForEach(Array(store.history.prefix(4))) { entry in
                HStack(spacing: 8) {
                    Text(entry.date.formatted(date: .abbreviated, time: .shortened))
                        .foregroundStyle(NotchPalette.secondary)
                        .frame(width: 126, alignment: .leading)
                    Text(entry.summary)
                        .lineLimit(1)
                    Spacer()
                    Text("\(entry.itemCount) шт.")
                        .foregroundStyle(NotchPalette.secondary)
                    Text(MacCleanerByteFormatter.string(entry.freedBytes))
                        .fontWeight(.semibold)
                        .foregroundStyle(NotchPalette.accent)
                }
                .font(.system(size: 11))
                .monospacedDigit()
            }
        }
        .padding(14)
        .background(cardBackground, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(NotchPalette.border, lineWidth: 0.75)
        }
    }
}
