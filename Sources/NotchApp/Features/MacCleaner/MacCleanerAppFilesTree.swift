import SwiftUI

/// Collapsible category tree showing an application bundle and all discovered related files.
struct MacCleanerAppFilesTree: View {
    let app: MacCleanerAppInfo
    @Binding var includeBundle: Bool
    @Binding var selectedAssociatedIDs: Set<String>
    let revealInFinder: (URL) -> Void

    @State private var collapsedCategories: Set<MacCleanerAssociatedCategory> = []

    private var groupedAssociated: [(category: MacCleanerAssociatedCategory, files: [MacCleanerAssociatedFile])] {
        MacCleanerAssociatedCategory.allCases.compactMap { category in
            let matches = app.associatedFiles.filter { $0.category == category }
            return matches.isEmpty ? nil : (category, matches)
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            bundleRow

            if groupedAssociated.isEmpty {
                Divider()
                Text("Связанных файлов в ~/Library автоматически не обнаружено. Можно воспользоваться доп. поиском ниже.")
                    .font(.system(size: 11))
                    .foregroundStyle(NotchPalette.secondary)
                    .padding(12)
            } else {
                ForEach(groupedAssociated, id: \.category.id) { group in
                    Divider()
                    categorySection(group.category, files: group.files)
                }
            }
        }
        .background(NotchPalette.raised, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(NotchPalette.border, lineWidth: 0.75)
                .allowsHitTesting(false)
        }
    }

    private var bundleRow: some View {
        HStack(spacing: 10) {
            Toggle("", isOn: $includeBundle)
                .toggleStyle(.checkbox)
                .labelsHidden()
            Image(systemName: "app.badge")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(NotchPalette.accent)
            VStack(alignment: .leading, spacing: 1) {
                Text("\(app.name).app")
                    .font(.system(size: 12, weight: .semibold))
                Text(app.bundleURL.path)
                    .font(.system(size: 10))
                    .foregroundStyle(NotchPalette.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
            Spacer()
            Text(MacCleanerByteFormatter.string(app.bundleSizeBytes))
                .font(.system(size: 12, weight: .bold, design: .monospaced))
                .monospacedDigit()
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
    }

    private func categorySection(
        _ category: MacCleanerAssociatedCategory,
        files: [MacCleanerAssociatedFile]
    ) -> some View {
        let removableIDs = Set(files.filter { !$0.isSystemProtected }.map(\.id))
        let allSelected = !removableIDs.isEmpty && removableIDs.isSubset(of: selectedAssociatedIDs)
        let isCollapsed = collapsedCategories.contains(category)
        let groupBytes = files.reduce(0) { $0 &+ $1.sizeBytes }

        return VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 8) {
                if !removableIDs.isEmpty {
                    Toggle("", isOn: Binding(
                        get: { allSelected },
                        set: { checked in
                            if checked { selectedAssociatedIDs.formUnion(removableIDs) }
                            else { selectedAssociatedIDs.subtract(removableIDs) }
                        }
                    ))
                    .toggleStyle(.checkbox)
                    .labelsHidden()
                } else {
                    Image(systemName: "lock.fill")
                        .font(.system(size: 10))
                        .foregroundStyle(NotchPalette.muted)
                        .frame(width: 14)
                }

                Button {
                    if isCollapsed { collapsedCategories.remove(category) }
                    else { collapsedCategories.insert(category) }
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: isCollapsed ? "chevron.right" : "chevron.down")
                            .font(.system(size: 9.5, weight: .semibold))
                            .foregroundStyle(NotchPalette.muted)
                            .frame(width: 10)
                        Image(systemName: category.iconName)
                            .font(.system(size: 11.5))
                            .foregroundStyle(category == .systemShared ? Color.signalAmber : NotchPalette.accent)
                        Text(category.title)
                            .font(.system(size: 11.5, weight: .semibold))
                            .foregroundStyle(NotchPalette.text)
                        Text("(\(files.count))")
                            .font(.system(size: 10.5))
                            .foregroundStyle(NotchPalette.secondary)
                        Spacer()
                        Text(MacCleanerByteFormatter.string(groupBytes))
                            .font(.system(size: 11.5, weight: .bold, design: .monospaced))
                            .monospacedDigit()
                            .foregroundStyle(NotchPalette.text)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .background(NotchPalette.raisedHover.opacity(0.45))

            if !isCollapsed {
                ForEach(files) { file in
                    Divider().padding(.leading, 34)
                    associatedFileRow(file)
                }
            }
        }
    }

    private func associatedFileRow(_ file: MacCleanerAssociatedFile) -> some View {
        let isSelected = selectedAssociatedIDs.contains(file.id)
        return HStack(spacing: 9) {
            if file.isSystemProtected {
                Image(systemName: "lock.shield")
                    .font(.system(size: 11))
                    .foregroundStyle(Color.signalAmber)
                    .frame(width: 16)
                    .help("Системный файл в /Library защищён — откройте в Finder для ручного удаления")
            } else {
                Toggle("", isOn: Binding(
                    get: { isSelected },
                    set: { enabled in
                        if enabled { selectedAssociatedIDs.insert(file.id) }
                        else { selectedAssociatedIDs.remove(file.id) }
                    }
                ))
                .toggleStyle(.checkbox)
                .labelsHidden()
            }

            VStack(alignment: .leading, spacing: 1) {
                HStack(spacing: 5) {
                    Text(file.url.lastPathComponent)
                        .font(.system(size: 11.5, weight: .medium))
                        .lineLimit(1)
                    if file.isExtraMatch {
                        Text("Доп. поиск")
                            .font(.system(size: 9, weight: .semibold))
                            .foregroundStyle(Color.signalCyan)
                            .padding(.horizontal, 5)
                            .padding(.vertical, 1)
                            .background(Color.signalCyan.opacity(0.14), in: Capsule())
                    }
                }
                Text(file.relativePath)
                    .font(.system(size: 10))
                    .foregroundStyle(NotchPalette.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }

            Spacer(minLength: 6)

            Text(MacCleanerByteFormatter.string(file.sizeBytes))
                .font(.system(size: 11, weight: .semibold, design: .monospaced))
                .monospacedDigit()
                .foregroundStyle(isSelected ? NotchPalette.accent : NotchPalette.secondary)

            Button { revealInFinder(file.url) } label: {
                Image(systemName: "folder")
                    .font(.system(size: 11))
                    .foregroundStyle(NotchPalette.secondary)
                    .frame(width: 22, height: 22)
            }
            .buttonStyle(.plain)
            .help("Показать в Finder")
        }
        .padding(.leading, 26)
        .padding(.trailing, 12)
        .padding(.vertical, 6)
    }
}
