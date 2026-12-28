import SwiftUI

/// CleanMyMac-style grouped view of orphaned leftovers from already-uninstalled applications.
struct MacCleanerOrphanGroupsView: View {
    @ObservedObject var store: MacCleanerStore
    @State private var searchQuery = ""
    @State private var expandedGroupIDs: Set<String> = []
    @Environment(\.colorScheme) private var colorScheme

    private var filteredGroups: [MacCleanerOrphanGroup] {
        let query = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return store.orphanGroups }
        return store.orphanGroups.filter { group in
            group.title.localizedStandardContains(query)
                || group.items.contains {
                    $0.subtitle.localizedStandardContains(query)
                        || $0.url.path.localizedStandardContains(query)
                }
        }
    }

    private var cardBackground: Color {
        colorScheme == .dark
            ? Color.white.opacity(0.045)
            : Color(nsColor: .controlBackgroundColor)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                HStack(spacing: 6) {
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: 11))
                        .foregroundStyle(NotchPalette.muted)
                    TextField("Поиск по bundle ID или папке…", text: $searchQuery)
                        .textFieldStyle(.plain)
                        .font(.system(size: 12))
                }
                .padding(.horizontal, 10)
                .frame(height: 28)
                .background(NotchPalette.raised, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                .overlay {
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .strokeBorder(NotchPalette.border, lineWidth: 0.75)
                }

                Button("Выбрать все") { store.selectAll(in: .uninstaller) }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .disabled(store.orphanGroups.isEmpty)

                Button("Снять") { store.deselectAll(in: .uninstaller) }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .disabled(store.selectedBytes(for: .uninstaller) == 0)

                Button { store.scanApplicationsOnly() } label: {
                    Image(systemName: "arrow.clockwise")
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .disabled(store.isScanning || store.isScanningApps || store.isCleaning)
                .help("Повторить поиск хвостов")
            }

            if store.isScanningApps && store.orphanGroups.isEmpty {
                VStack(spacing: 10) {
                    ProgressView()
                    Text("Поиск остатков удалённых программ…")
                        .font(.system(size: 12.5, weight: .medium))
                        .foregroundStyle(NotchPalette.secondary)
                }
                .frame(maxWidth: .infinity, minHeight: 220)
            } else if filteredGroups.isEmpty {
                ContentUnavailableView(
                    searchQuery.isEmpty ? "Хвостов удалённых программ не найдено" : "Ничего не найдено",
                    systemImage: searchQuery.isEmpty ? "checkmark.seal" : "magnifyingglass",
                    description: Text(searchQuery.isEmpty
                        ? "Все папки в Application Support, Containers, Group Containers и Preferences соответствуют установленным приложениям."
                        : "Попробуйте другой запрос.")
                )
                .frame(maxWidth: .infinity, minHeight: 220)
            } else {
                ForEach(filteredGroups) { group in
                    orphanGroupCard(group)
                }
            }
        }
    }

    private func orphanGroupCard(_ group: MacCleanerOrphanGroup) -> some View {
        let itemIDs = Set(group.items.map(\.id))
        let allSelected = !itemIDs.isEmpty && itemIDs.isSubset(of: store.selectedItemIDs)
        let isExpanded = expandedGroupIDs.contains(group.id) || group.items.count == 1

        return VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 10) {
                Toggle("", isOn: Binding(
                    get: { allSelected },
                    set: { checked in
                        if checked { store.selectedItemIDs.formUnion(itemIDs) }
                        else { store.selectedItemIDs.subtract(itemIDs) }
                    }
                ))
                .toggleStyle(.checkbox)
                .labelsHidden()

                Button {
                    if expandedGroupIDs.contains(group.id) { expandedGroupIDs.remove(group.id) }
                    else { expandedGroupIDs.insert(group.id) }
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: isExpanded ? "chevron.down" : "chevron.right")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(NotchPalette.muted)
                            .frame(width: 12)

                        Image(systemName: "folder.badge.minus")
                            .font(.system(size: 13))
                            .foregroundStyle(Color.signalAmber)

                        VStack(alignment: .leading, spacing: 1) {
                            Text(group.title)
                                .font(.system(size: 12.5, weight: .semibold))
                                .foregroundStyle(NotchPalette.text)
                                .lineLimit(1)
                            Text("Остатки удалённого приложения · \(group.items.count) шт.")
                                .font(.system(size: 10.5))
                                .foregroundStyle(NotchPalette.secondary)
                        }
                        Spacer()
                        Text(MacCleanerByteFormatter.string(group.totalSizeBytes))
                            .font(.system(size: 12, weight: .bold, design: .monospaced))
                            .monospacedDigit()
                            .foregroundStyle(allSelected ? NotchPalette.accent : NotchPalette.text)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)

            if isExpanded {
                Divider()
                ForEach(Array(group.items.enumerated()), id: \.element.id) { index, item in
                    if index > 0 { Divider().padding(.leading, 42) }
                    orphanFileRow(item)
                }
            }
        }
        .background(cardBackground, in: RoundedRectangle(cornerRadius: 13, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 13, style: .continuous)
                .strokeBorder(allSelected ? NotchPalette.accentBorder : NotchPalette.border, lineWidth: 0.75)
                .allowsHitTesting(false)
        }
    }

    private func orphanFileRow(_ item: MacCleanerItem) -> some View {
        let isSelected = store.selectedItemIDs.contains(item.id)
        return HStack(spacing: 10) {
            Toggle("", isOn: Binding(
                get: { isSelected },
                set: { _ in store.toggleSelection(item.id) }
            ))
            .toggleStyle(.checkbox)
            .labelsHidden()

            VStack(alignment: .leading, spacing: 1) {
                Text(item.url.lastPathComponent)
                    .font(.system(size: 11.5, weight: .medium))
                    .lineLimit(1)
                Text(item.subtitle)
                    .font(.system(size: 10))
                    .foregroundStyle(NotchPalette.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
            Spacer(minLength: 8)
            Text(MacCleanerByteFormatter.string(item.sizeBytes))
                .font(.system(size: 11.5, weight: .semibold, design: .monospaced))
                .monospacedDigit()
                .foregroundStyle(isSelected ? NotchPalette.accent : NotchPalette.secondary)

            Button { store.revealInFinder(item.url) } label: {
                Image(systemName: "folder")
                    .font(.system(size: 11))
                    .foregroundStyle(NotchPalette.secondary)
                    .frame(width: 24, height: 24)
            }
            .buttonStyle(.plain)
            .help("Показать в Finder: \(item.url.path)")
        }
        .padding(.leading, 30)
        .padding(.trailing, 14)
        .padding(.vertical, 7)
    }
}
