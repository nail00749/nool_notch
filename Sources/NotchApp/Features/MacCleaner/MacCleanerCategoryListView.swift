import SwiftUI

/// Reusable grouped list for System Junk, Developer Junk, and Messengers & Browsers.
struct MacCleanerCategoryListView: View {
    @ObservedObject var store: MacCleanerStore
    let section: MacCleanerSection

    @State private var searchQuery = ""
    @State private var collapsedCategories: Set<MacCleanerCategory> = []
    @Environment(\.colorScheme) private var colorScheme

    private var sectionItems: [MacCleanerItem] {
        let base = store.items(for: section)
        let query = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return base }
        return base.filter {
            $0.title.localizedStandardContains(query)
                || $0.subtitle.localizedStandardContains(query)
                || $0.category.title.localizedStandardContains(query)
        }
    }

    private var groupedCategories: [(category: MacCleanerCategory, items: [MacCleanerItem])] {
        MacCleanerCategory.allCases
            .filter { $0.section == section }
            .compactMap { category in
                let matching = sectionItems.filter { $0.category == category }
                return matching.isEmpty ? nil : (category, matching)
            }
    }

    private var cardBackground: Color {
        colorScheme == .dark
            ? Color.white.opacity(0.045)
            : Color(nsColor: .controlBackgroundColor)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            toolbar

            if section == .messengersAndBrowsers {
                messengerRetentionBar
            }

            if store.lastScanDate == nil {
                ContentUnavailableView(
                    "Сканирование ещё не запускалось",
                    systemImage: section.iconName,
                    description: Text("Нажмите «Сканировать Mac», чтобы найти кэши и временные файлы.")
                )
                .frame(maxWidth: .infinity, minHeight: 260)
            } else if groupedCategories.isEmpty {
                ContentUnavailableView(
                    searchQuery.isEmpty ? "Ничего лишнего не найдено" : "Нет совпадений",
                    systemImage: searchQuery.isEmpty ? "checkmark.seal" : "magnifyingglass",
                    description: Text(searchQuery.isEmpty
                        ? "В этом разделе нет объектов, занимающих заметное место."
                        : "Попробуйте изменить поисковый запрос.")
                )
                .frame(maxWidth: .infinity, minHeight: 260)
            } else {
                ForEach(groupedCategories, id: \.category.id) { group in
                    categoryGroupCard(group.category, items: group.items)
                }
            }
        }
    }

    private var toolbar: some View {
        HStack(spacing: 10) {
            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 11))
                    .foregroundStyle(NotchPalette.muted)
                TextField("Фильтр по названию…", text: $searchQuery)
                    .textFieldStyle(.plain)
                    .font(.system(size: 12))
                if !searchQuery.isEmpty {
                    Button { searchQuery = "" } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.system(size: 11))
                            .foregroundStyle(NotchPalette.muted)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 10)
            .frame(height: 30)
            .background(NotchPalette.raised, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .strokeBorder(NotchPalette.border, lineWidth: 0.75)
                    .allowsHitTesting(false)
            }

            Button("Безопасные") { store.selectSafeItems(in: section) }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .disabled(store.items(for: section).isEmpty)

            Button("Все") { store.selectAll(in: section) }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .disabled(store.items(for: section).isEmpty)

            Button("Снять") { store.deselectAll(in: section) }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .disabled(store.selectedBytes(for: section) == 0)
        }
    }

    private var messengerRetentionBar: some View {
        HStack(spacing: 10) {
            Image(systemName: "clock")
                .font(.system(size: 12))
                .foregroundStyle(NotchPalette.accent)
            Text("Хранение медиа мессенджеров:")
                .font(.system(size: 11.5, weight: .medium))
                .foregroundStyle(NotchPalette.secondary)
            Picker("Срок хранения медиа", selection: Binding(
                get: { store.preferences.messengerRetention },
                set: { newValue in
                    store.preferences.messengerRetention = newValue
                    if store.lastScanDate != nil { store.startFullScan() }
                }
            )) {
                ForEach(MacCleanerRetentionPeriod.allCases) { period in
                    Text(period.title).tag(period)
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .frame(maxWidth: 360)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
        .background(cardBackground, in: RoundedRectangle(cornerRadius: 11, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 11, style: .continuous)
                .strokeBorder(NotchPalette.border, lineWidth: 0.75)
        }
    }

    private func categoryGroupCard(_ category: MacCleanerCategory, items: [MacCleanerItem]) -> some View {
        let total = items.reduce(0) { $0 &+ $1.sizeBytes }
        let selectedInGroup = items
            .filter { store.selectedItemIDs.contains($0.id) }
            .reduce(0) { $0 &+ $1.sizeBytes }
        let hasSelected = selectedInGroup > 0
        let isCollapsed = collapsedCategories.contains(category)

        return VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 8) {
                Toggle("", isOn: Binding(
                    get: { hasSelected },
                    set: { _ in store.toggleCategorySelection(category) }
                ))
                .toggleStyle(.checkbox)
                .labelsHidden()
                .help(hasSelected ? "Снять всю группу «\(category.title)»" : "Выбрать всю группу «\(category.title)»")
                .accessibilityLabel(hasSelected ? "Снять группу \(category.title)" : "Выбрать группу \(category.title)")

                Button {
                    if isCollapsed { collapsedCategories.remove(category) }
                    else { collapsedCategories.insert(category) }
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: isCollapsed ? "chevron.right" : "chevron.down")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(NotchPalette.muted)
                            .frame(width: 12)

                        Image(systemName: category.iconName)
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(hasSelected ? NotchPalette.accent : NotchPalette.secondary)

                        Text(category.title)
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(NotchPalette.text)

                        Text("\(items.count)")
                            .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
                            .foregroundStyle(NotchPalette.secondary)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(NotchPalette.raised, in: Capsule())

                        Spacer()

                        if hasSelected && selectedInGroup < total {
                            Text("\(MacCleanerByteFormatter.string(selectedInGroup)) / \(MacCleanerByteFormatter.string(total))")
                                .font(.system(size: 11.5, weight: .semibold, design: .monospaced))
                                .monospacedDigit()
                                .foregroundStyle(NotchPalette.accent)
                        } else {
                            Text(MacCleanerByteFormatter.string(total))
                                .font(.system(size: 12, weight: .bold, design: .monospaced))
                                .monospacedDigit()
                                .foregroundStyle(hasSelected ? NotchPalette.accent : NotchPalette.secondary)
                        }
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 11)

            if !isCollapsed {
                Divider()

                ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                    if index > 0 { Divider().padding(.leading, 40) }
                    itemRow(item)
                }
            }
        }
        .background(cardBackground, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(hasSelected ? NotchPalette.accentBorder : NotchPalette.border, lineWidth: 0.75)
                .allowsHitTesting(false)
        }
    }

    private func itemRow(_ item: MacCleanerItem) -> some View {
        let isSelected = store.selectedItemIDs.contains(item.id)
        return HStack(spacing: 10) {
            Toggle("", isOn: Binding(
                get: { isSelected },
                set: { _ in store.toggleSelection(item.id) }
            ))
            .toggleStyle(.checkbox)
            .labelsHidden()

            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(item.title)
                        .font(.system(size: 12.5, weight: .medium))
                        .lineLimit(1)
                    if item.safety == .review {
                        Text("Проверить")
                            .font(.system(size: 9.5, weight: .semibold))
                            .foregroundStyle(Color.signalAmber)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 1.5)
                            .background(Color.signalAmber.opacity(0.14), in: Capsule())
                    }
                }
                Text(item.subtitle)
                    .font(.system(size: 10.5))
                    .foregroundStyle(NotchPalette.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }

            Spacer(minLength: 8)

            Text(MacCleanerByteFormatter.string(item.sizeBytes))
                .font(.system(size: 12, weight: .semibold, design: .monospaced))
                .monospacedDigit()
                .foregroundStyle(isSelected ? NotchPalette.accent : NotchPalette.text)

            Button { store.revealInFinder(item.url) } label: {
                Image(systemName: "folder")
                    .font(.system(size: 11.5))
                    .foregroundStyle(NotchPalette.secondary)
                    .frame(width: 26, height: 26)
            }
            .buttonStyle(.plain)
            .help("Показать в Finder: \(item.url.path)")
            .accessibilityLabel("Показать \(item.title) в Finder")
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .contentShape(Rectangle())
    }
}
