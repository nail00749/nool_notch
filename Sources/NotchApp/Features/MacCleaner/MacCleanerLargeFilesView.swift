import AppKit
import SwiftUI

struct MacCleanerLargeFilesView: View {
    @ObservedObject var store: MacCleanerStore

    @State private var selectedKind: MacCleanerLargeFileKind = .all
    @State private var searchQuery = ""
    @Environment(\.colorScheme) private var colorScheme

    private var filteredItems: [MacCleanerItem] {
        let base = store.items(for: .largeFiles)
        let query = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        return base.filter { item in
            let matchesKind = selectedKind == .all || item.largeFileKind == selectedKind
            let matchesQuery = query.isEmpty
                || item.title.localizedStandardContains(query)
                || item.subtitle.localizedStandardContains(query)
            return matchesKind && matchesQuery
        }
    }

    private var cardBackground: Color {
        colorScheme == .dark
            ? Color.white.opacity(0.045)
            : Color(nsColor: .controlBackgroundColor)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            filterControlsCard

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    ForEach(MacCleanerLargeFileKind.allCases) { kind in
                        let isSelected = selectedKind == kind
                        Button { selectedKind = kind } label: {
                            Text(kind.title)
                                .font(.system(size: 11.5, weight: isSelected ? .semibold : .medium))
                                .padding(.horizontal, 11)
                                .frame(height: 26)
                                .background(
                                    isSelected ? NotchPalette.accentSurface : NotchPalette.raised,
                                    in: Capsule()
                                )
                                .overlay {
                                    Capsule().strokeBorder(
                                        isSelected ? NotchPalette.accentBorder : NotchPalette.border,
                                        lineWidth: 0.75
                                    )
                                }
                                .foregroundStyle(isSelected ? NotchPalette.accent : NotchPalette.secondary)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }

            if store.lastScanDate == nil {
                ContentUnavailableView(
                    "Крупные файлы ещё не просканированы",
                    systemImage: "doc.zipper",
                    description: Text("Нажмите «Сканировать Mac» для поиска тяжёлых файлов в Загрузках, Документах, Фильмах и на Рабочем столе.")
                )
                .frame(maxWidth: .infinity, minHeight: 240)
            } else if filteredItems.isEmpty {
                ContentUnavailableView(
                    "Файлов по фильтрам не найдено",
                    systemImage: "checkmark.seal",
                    description: Text("Попробуйте снизить минимальный размер или выбрать другой тип файлов.")
                )
                .frame(maxWidth: .infinity, minHeight: 240)
            } else {
                VStack(alignment: .leading, spacing: 0) {
                    HStack {
                        Text("Найдено файлов: \(filteredItems.count)")
                            .font(.system(size: 12, weight: .semibold))
                            .monospacedDigit()
                        Spacer()
                        Text("Не выбираются автоматически — отметьте нужные вручную")
                            .font(.system(size: 10.5))
                            .foregroundStyle(NotchPalette.secondary)
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 10)

                    Divider()

                    ForEach(Array(filteredItems.enumerated()), id: \.element.id) { index, item in
                        if index > 0 { Divider().padding(.leading, 48) }
                        largeFileRow(item)
                    }
                }
                .background(cardBackground, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                .overlay {
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .strokeBorder(NotchPalette.border, lineWidth: 0.75)
                        .allowsHitTesting(false)
                }
            }
        }
    }

    private var filterControlsCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 12) {
                HStack(spacing: 6) {
                    Text("От:")
                        .font(.system(size: 11.5))
                        .foregroundStyle(NotchPalette.secondary)
                    Picker("Минимальный размер", selection: Binding(
                        get: { store.preferences.largeFileMinMB },
                        set: { value in
                            store.preferences.largeFileMinMB = value
                            if store.lastScanDate != nil { store.startFullScan() }
                        }
                    )) {
                        ForEach(MacCleanerLargeFileFilterOptions.minSizeMB, id: \.self) { mb in
                            Text(MacCleanerLargeFileFilterOptions.sizeLabel(mb)).tag(mb)
                        }
                    }
                    .labelsHidden()
                    .frame(width: 96)
                }

                HStack(spacing: 6) {
                    Text("Возраст:")
                        .font(.system(size: 11.5))
                        .foregroundStyle(NotchPalette.secondary)
                    Picker("Возраст файла", selection: Binding(
                        get: { store.preferences.largeFileMinAgeDays },
                        set: { value in
                            store.preferences.largeFileMinAgeDays = value
                            if store.lastScanDate != nil { store.startFullScan() }
                        }
                    )) {
                        ForEach(MacCleanerLargeFileFilterOptions.compactAgeDays, id: \.days) { option in
                            Text(option.label).tag(option.days)
                        }
                    }
                    .labelsHidden()
                    .frame(width: 104)
                }

                Spacer(minLength: 4)

                HStack(spacing: 6) {
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: 11))
                        .foregroundStyle(NotchPalette.muted)
                    TextField("Поиск файла…", text: $searchQuery)
                        .textFieldStyle(.plain)
                        .font(.system(size: 12))
                }
                .padding(.horizontal, 9)
                .frame(width: 180, height: 28)
                .background(NotchPalette.raised, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                .overlay {
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .strokeBorder(NotchPalette.border, lineWidth: 0.75)
                }
            }
        }
        .padding(12)
        .background(cardBackground, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(NotchPalette.border, lineWidth: 0.75)
        }
    }

    private func largeFileRow(_ item: MacCleanerItem) -> some View {
        let isSelected = store.selectedItemIDs.contains(item.id)
        let fileIcon = NSWorkspace.shared.icon(forFile: item.url.path)
        return HStack(spacing: 10) {
            Toggle("", isOn: Binding(
                get: { isSelected },
                set: { _ in store.toggleSelection(item.id) }
            ))
            .toggleStyle(.checkbox)
            .labelsHidden()

            Image(nsImage: fileIcon)
                .resizable()
                .scaledToFit()
                .frame(width: 26, height: 26)

            VStack(alignment: .leading, spacing: 2) {
                Text(item.title)
                    .font(.system(size: 12.5, weight: .medium))
                    .lineLimit(1)
                HStack(spacing: 6) {
                    Text(item.subtitle)
                    if let modifiedAt = item.modifiedAt {
                        Text("·")
                        Text(modifiedAt.formatted(date: .abbreviated, time: .omitted))
                    }
                }
                .font(.system(size: 10.5))
                .foregroundStyle(NotchPalette.secondary)
                .lineLimit(1)
            }

            Spacer(minLength: 8)

            Text(MacCleanerByteFormatter.string(item.sizeBytes))
                .font(.system(size: 12, weight: .bold, design: .monospaced))
                .monospacedDigit()
                .foregroundStyle(isSelected ? NotchPalette.accent : NotchPalette.text)

            Button { store.revealInFinder(item.url) } label: {
                Image(systemName: "folder")
                    .font(.system(size: 11.5))
                    .foregroundStyle(NotchPalette.secondary)
                    .frame(width: 26, height: 26)
            }
            .buttonStyle(.plain)
            .help("Показать в Finder")
            .accessibilityLabel("Показать \(item.title) в Finder")
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
    }
}
