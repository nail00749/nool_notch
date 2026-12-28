import Foundation

@MainActor
enum MacCleanerUninstallerConfirmations {
    static func appActionRequest(
        app: MacCleanerAppInfo,
        kind: MacCleanerAppActionKind,
        includeBundle: Bool,
        selectedAssociatedIDs: Set<String>,
        store: MacCleanerStore
    ) -> MacCleanerConfirmRequest {
        let selectedAssoc = app.removableAssociatedFiles.filter { selectedAssociatedIDs.contains($0.id) }
        switch kind {
        case .cleanCachesOnly:
            let caches = app.cacheFiles
            let bytes = app.cacheSizeBytes
            return MacCleanerConfirmRequest(
                title: "Очистить кэш \(app.name)?",
                subtitle: "Настройки и само приложение останутся нетронутыми. После очистки данные обновятся автоматически.",
                iconName: "archivebox",
                confirmButtonTitle: "Очистить \(MacCleanerByteFormatter.string(bytes))",
                isDestructiveStyle: false,
                totalBytes: bytes,
                itemCount: caches.count,
                breakdown: [
                    MacCleanerConfirmBreakdownRow(
                        id: "caches", iconName: "archivebox", title: "Кэши и логи \(app.name)",
                        countLabel: "\(caches.count) шт.", sizeBytes: bytes
                    )
                ],
                onConfirm: { store.cleanApplicationCaches(app) }
            )
        case .resetApp:
            let bytes = selectedAssoc.reduce(0) { $0 &+ $1.sizeBytes }
            return MacCleanerConfirmRequest(
                title: "Сбросить \(app.name)?",
                subtitle: "Само приложение \(app.name).app останется, а выбранные настройки, кэши и данные будут удалены.",
                iconName: "arrow.counterclockwise",
                confirmButtonTitle: "Сбросить (\(MacCleanerByteFormatter.string(bytes)))",
                isDestructiveStyle: true,
                totalBytes: bytes,
                itemCount: selectedAssoc.count,
                breakdown: categoryBreakdown(for: selectedAssoc, includeBundleApp: nil),
                onConfirm: {
                    store.uninstallApplication(app, includeBundle: false, selectedAssociatedIDs: selectedAssociatedIDs)
                }
            )
        case .uninstallSelected:
            let bytes = (includeBundle ? app.bundleSizeBytes : 0) &+ selectedAssoc.reduce(0) { $0 &+ $1.sizeBytes }
            return MacCleanerConfirmRequest(
                title: includeBundle ? "Удалить \(app.name) и остатки?" : "Удалить выбранные файлы \(app.name)?",
                subtitle: "После удаления диск и список приложений будут пересканированы автоматически.",
                iconName: "trash",
                confirmButtonTitle: "Удалить \(MacCleanerByteFormatter.string(bytes))",
                isDestructiveStyle: true,
                totalBytes: bytes,
                itemCount: (includeBundle ? 1 : 0) + selectedAssoc.count,
                breakdown: categoryBreakdown(for: selectedAssoc, includeBundleApp: includeBundle ? app : nil),
                onConfirm: {
                    store.uninstallApplication(app, includeBundle: includeBundle, selectedAssociatedIDs: selectedAssociatedIDs)
                }
            )
        }
    }

    static func batchRequest(
        targets: [MacCleanerAppInfo],
        totalBytes: UInt64,
        store: MacCleanerStore,
        onClearSelection: @escaping @MainActor () -> Void
    ) -> MacCleanerConfirmRequest {
        let rows = targets.prefix(4).map { app in
            MacCleanerConfirmBreakdownRow(
                id: app.id,
                iconName: "app.badge",
                title: app.name,
                countLabel: app.removableAssociatedFiles.isEmpty ? ".app" : "+\(app.removableAssociatedFiles.count) ост.",
                sizeBytes: app.totalSizeBytes
            )
        }
        return MacCleanerConfirmRequest(
            title: "Удалить приложения (\(targets.count) шт.)?",
            subtitle: "Будут удалены пакеты .app и все найденные кэши, настройки и контейнеры. Запущенные приложения пропускаются.",
            iconName: "trash",
            confirmButtonTitle: "Удалить все (\(MacCleanerByteFormatter.string(totalBytes)))",
            isDestructiveStyle: true,
            totalBytes: totalBytes,
            itemCount: targets.count,
            breakdown: rows,
            onConfirm: {
                store.uninstallApplicationsBatch(targets)
                onClearSelection()
            }
        )
    }

    private static func categoryBreakdown(
        for files: [MacCleanerAssociatedFile],
        includeBundleApp: MacCleanerAppInfo?
    ) -> [MacCleanerConfirmBreakdownRow] {
        var rows: [MacCleanerConfirmBreakdownRow] = []
        if let app = includeBundleApp {
            rows.append(MacCleanerConfirmBreakdownRow(
                id: "bundle", iconName: "app.badge", title: "\(app.name).app",
                countLabel: "1 шт.", sizeBytes: app.bundleSizeBytes
            ))
        }
        for category in MacCleanerAssociatedCategory.allCases {
            let group = files.filter { $0.category == category }
            guard !group.isEmpty else { continue }
            rows.append(MacCleanerConfirmBreakdownRow(
                id: category.id,
                iconName: category.iconName,
                title: category.title,
                countLabel: "\(group.count) шт.",
                sizeBytes: group.reduce(0) { $0 &+ $1.sizeBytes }
            ))
        }
        return rows
    }
}
