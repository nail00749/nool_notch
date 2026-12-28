import AppKit
import Foundation

extension MacCleanerStore {
    func toggleSelection(_ itemID: String) {
        if selectedItemIDs.contains(itemID) {
            selectedItemIDs.remove(itemID)
        } else {
            selectedItemIDs.insert(itemID)
        }
    }

    func selectSafeItems(in section: MacCleanerSection? = nil) {
        let scope = section.map { items(for: $0) } ?? items
        for item in scope {
            if item.safety == .safe {
                selectedItemIDs.insert(item.id)
            } else {
                selectedItemIDs.remove(item.id)
            }
        }
    }

    func selectAll(in section: MacCleanerSection) {
        for item in items(for: section) {
            selectedItemIDs.insert(item.id)
        }
    }

    func deselectAll(in section: MacCleanerSection? = nil) {
        if let section {
            let ids = Set(items(for: section).map(\.id))
            selectedItemIDs.subtract(ids)
        } else {
            selectedItemIDs.removeAll()
        }
    }

    func items(inCategory category: MacCleanerCategory) -> [MacCleanerItem] {
        items.filter { $0.category == category }
    }

    func selectedBytes(inCategory category: MacCleanerCategory) -> UInt64 {
        items(inCategory: category)
            .filter { selectedItemIDs.contains($0.id) }
            .reduce(0) { $0 &+ $1.sizeBytes }
    }

    func toggleSectionSelection(_ section: MacCleanerSection) {
        let sectionItems = items(for: section)
        guard !sectionItems.isEmpty else { return }
        let ids = Set(sectionItems.map(\.id))
        if !selectedItemIDs.isDisjoint(with: ids) {
            selectedItemIDs.subtract(ids)
        } else {
            let safeIDs = Set(sectionItems.filter { $0.safety == .safe }.map(\.id))
            selectedItemIDs.formUnion(safeIDs.isEmpty ? ids : safeIDs)
        }
    }

    func toggleCategorySelection(_ category: MacCleanerCategory) {
        let categoryItems = items(inCategory: category)
        guard !categoryItems.isEmpty else { return }
        let ids = Set(categoryItems.map(\.id))
        if !selectedItemIDs.isDisjoint(with: ids) {
            selectedItemIDs.subtract(ids)
        } else {
            selectedItemIDs.formUnion(ids)
        }
    }

    /// Scans only applications and orphaned leftovers without running a full disk scan.
    func scanApplicationsOnly(preserveCleanReport: Bool = false) {
        guard !isCleaning, !isScanning, !isStopped else { return }
        appsScanTask?.cancel()
        scanGeneration += 1
        let generation = scanGeneration
        isScanningApps = true
        if !preserveCleanReport {
            isPostCleanRescanning = false
        }

        let home = homeDirectory
        let sysLib = systemLibraryDirectory
        let exclusions = preferences.customExclusions
        let userAppDirs = userApplicationsDirectories
        let lookupDirs = installedLookupDirectories
        let runningIDs = Set(NSWorkspace.shared.runningApplications.compactMap(\.bundleIdentifier))
        let diskProvider = diskOverviewProvider

        appsScanTask = Task.detached(priority: .userInitiated) { [weak self] in
            let store = self
            let scanner = MacCleanerAppScanner(
                homeDirectory: home,
                systemLibraryDirectory: sysLib,
                userApplicationsDirectories: userAppDirs,
                installedLookupDirectories: lookupDirs,
                customExclusions: exclusions,
                runningBundleIdentifiers: runningIDs
            )
            do {
                let output = try scanner.scan()
                try Task.checkCancellation()
                let updatedDisk = diskProvider()
                await MainActor.run {
                    guard let store, store.scanGeneration == generation, !store.isStopped else { return }
                    store.apps = output.apps
                    store.orphanGroups = output.orphanGroups
                    store.items.removeAll { $0.category == .appLeftovers }
                    store.items.append(contentsOf: output.leftovers)
                    store.diskOverview = updatedDisk
                    store.hasScannedApps = true
                    store.isScanningApps = false
                    store.isPostCleanRescanning = false
                }
            } catch {
                await MainActor.run {
                    guard let store, store.scanGeneration == generation else { return }
                    store.isScanningApps = false
                    store.isPostCleanRescanning = false
                }
            }
        }
    }

    /// Inspects any `.app` bundle (dragged into the window or chosen manually) and merges it into `apps`.
    func inspectExternalApp(at url: URL) async -> MacCleanerAppInfo? {
        let home = homeDirectory
        let sysLib = systemLibraryDirectory
        let exclusions = preferences.customExclusions
        let userAppDirs = userApplicationsDirectories
        let lookupDirs = installedLookupDirectories

        let inspected = await Task.detached(priority: .userInitiated) {
            let scanner = MacCleanerAppScanner(
                homeDirectory: home,
                systemLibraryDirectory: sysLib,
                userApplicationsDirectories: userAppDirs,
                installedLookupDirectories: lookupDirs,
                customExclusions: exclusions
            )
            return try? scanner.inspectSingleApp(at: url)
        }.value

        guard let inspected else { return nil }
        if let index = apps.firstIndex(where: { $0.id == inspected.id }) {
            apps[index] = inspected
        } else {
            apps.insert(inspected, at: 0)
        }
        hasScannedApps = true
        return inspected
    }

    /// Runs a live keyword sweep inside `~/Library` to uncover non-standard remnants for an app.
    func searchExtraRelatedFiles(for app: MacCleanerAppInfo, query: String) async -> [MacCleanerAssociatedFile] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.count >= 3 else { return [] }
        let home = homeDirectory
        let sysLib = systemLibraryDirectory
        let exclusions = preferences.customExclusions
        let existingPaths = Set(app.associatedFiles.map(\.id))

        let matches = await Task.detached(priority: .userInitiated) {
            let finder = MacCleanerAppRelatedFinder(
                homeDirectory: home,
                systemLibraryDirectory: sysLib,
                customExclusions: exclusions
            )
            return (try? finder.searchExtraMatches(query: trimmed, excludingPaths: existingPaths)) ?? []
        }.value

        guard !matches.isEmpty, let index = apps.firstIndex(where: { $0.id == app.id }) else {
            return matches
        }
        let existing = apps[index]
        apps[index] = MacCleanerAppInfo(
            id: existing.id,
            name: existing.name,
            bundleIdentifier: existing.bundleIdentifier,
            version: existing.version,
            bundleURL: existing.bundleURL,
            bundleSizeBytes: existing.bundleSizeBytes,
            associatedFiles: existing.associatedFiles + matches,
            lastUsedAt: existing.lastUsedAt,
            isAppStore: existing.isAppStore
        )
        return matches
    }

    func cleanSelectedItems(mode overrideMode: MacCleanerDeletionMode? = nil) {
        let targets = selectedItems.map(MacCleanerExecutionTarget.init(item:))
        guard !targets.isEmpty, !isCleaning else { return }
        let selectedIDs = Set(selectedItems.map(\.id))
        let mode = overrideMode ?? preferences.deletionMode
        executeCleanup(
            targets: targets,
            mode: mode,
            summary: "Очистка выбранных объектов",
            onComplete: { [weak self] report in
                guard let self else { return }
                let failedPaths = Set(report.failures.map(\.path))
                self.items.removeAll { item in
                    selectedIDs.contains(item.id) && !failedPaths.contains(item.url.path)
                }
                self.selectedItemIDs.subtract(selectedIDs)
                self.orphanGroups = MacCleanerAppScanner.groupOrphans(
                    self.items.filter { $0.category == .appLeftovers }
                )
            }
        )
    }

    func cleanApplicationCaches(
        _ app: MacCleanerAppInfo,
        mode overrideMode: MacCleanerDeletionMode? = nil
    ) {
        let cacheIDs = Set(app.cacheFiles.map(\.id))
        guard !cacheIDs.isEmpty else { return }
        uninstallApplication(
            app,
            includeBundle: false,
            selectedAssociatedIDs: cacheIDs,
            summaryOverride: "Очистка кэша \(app.name)",
            mode: overrideMode
        )
    }

    func uninstallApplication(
        _ app: MacCleanerAppInfo,
        includeBundle: Bool,
        selectedAssociatedIDs: Set<String>,
        summaryOverride: String? = nil,
        mode overrideMode: MacCleanerDeletionMode? = nil
    ) {
        guard !isCleaning else { return }
        let mode = overrideMode ?? preferences.deletionMode
        guard !isApplicationRunning(app) else {
            lastCleanReport = MacCleanerCleanReport(
                freedBytes: 0,
                cleanedItemsCount: 0,
                deletionMode: mode,
                failures: [MacCleanerFailure(
                    title: app.name,
                    path: app.bundleURL.path,
                    reason: "Приложение сейчас запущено. Сначала завершите его."
                )],
                completedAt: .now
            )
            return
        }

        var targets: [MacCleanerExecutionTarget] = []
        if includeBundle {
            targets.append(MacCleanerExecutionTarget(
                title: app.name,
                url: app.bundleURL,
                expectedBytes: app.bundleSizeBytes,
                allowApplicationsBundle: true
            ))
        }
        for file in app.removableAssociatedFiles where selectedAssociatedIDs.contains(file.id) {
            targets.append(MacCleanerExecutionTarget(
                title: "\(app.name) · \(file.kindLabel)",
                url: file.url,
                expectedBytes: file.sizeBytes
            ))
        }
        guard !targets.isEmpty else { return }
        let summary = summaryOverride ?? (includeBundle ? "Удаление \(app.name)" : "Сброс данных \(app.name)")

        executeCleanup(targets: targets, mode: mode, summary: summary) { [weak self] report in
            guard let self else { return }
            let failedPaths = Set(report.failures.map(\.path))
            if includeBundle, !failedPaths.contains(app.bundleURL.path) {
                self.apps.removeAll { $0.id == app.id }
            } else if let idx = self.apps.firstIndex(where: { $0.id == app.id }) {
                let remaining = self.apps[idx].associatedFiles.filter { file in
                    file.isSystemProtected || !selectedAssociatedIDs.contains(file.id) || failedPaths.contains(file.url.path)
                }
                self.apps[idx] = MacCleanerAppInfo(
                    id: app.id,
                    name: app.name,
                    bundleIdentifier: app.bundleIdentifier,
                    version: app.version,
                    bundleURL: app.bundleURL,
                    bundleSizeBytes: app.bundleSizeBytes,
                    associatedFiles: remaining,
                    lastUsedAt: app.lastUsedAt,
                    isAppStore: app.isAppStore
                )
            }
        }
    }

    func uninstallApplicationsBatch(
        _ targetApps: [MacCleanerAppInfo],
        mode overrideMode: MacCleanerDeletionMode? = nil
    ) {
        guard !isCleaning, !targetApps.isEmpty else { return }
        let stoppableApps = targetApps.filter { !isApplicationRunning($0) }
        guard !stoppableApps.isEmpty else { return }

        var targets: [MacCleanerExecutionTarget] = []
        for app in stoppableApps {
            targets.append(MacCleanerExecutionTarget(
                title: app.name,
                url: app.bundleURL,
                expectedBytes: app.bundleSizeBytes,
                allowApplicationsBundle: true
            ))
            for file in app.removableAssociatedFiles where !file.isExtraMatch {
                targets.append(MacCleanerExecutionTarget(
                    title: "\(app.name) · \(file.kindLabel)",
                    url: file.url,
                    expectedBytes: file.sizeBytes
                ))
            }
        }
        let mode = overrideMode ?? preferences.deletionMode
        let removedIDs = Set(stoppableApps.map(\.id))

        executeCleanup(
            targets: targets,
            mode: mode,
            summary: "Удаление приложений (\(stoppableApps.count) шт.)"
        ) { [weak self] report in
            guard let self else { return }
            let failedPaths = Set(report.failures.map(\.path))
            self.apps.removeAll { app in
                removedIDs.contains(app.id) && !failedPaths.contains(app.bundleURL.path)
            }
        }
    }

    func isApplicationRunning(_ app: MacCleanerAppInfo) -> Bool {
        _ = runningAppsVersion
        return runningAppCheck(app)
    }

    func quitApplication(_ app: MacCleanerAppInfo) {
        let running: [NSRunningApplication]
        if let bundleID = app.bundleIdentifier, !bundleID.isEmpty {
            running = NSRunningApplication.runningApplications(withBundleIdentifier: bundleID)
        } else {
            running = NSWorkspace.shared.runningApplications.filter { $0.bundleURL == app.bundleURL }
        }
        for instance in running {
            _ = instance.terminate()
        }
        runningAppsVersion &+= 1
    }

    func clearHistory() {
        history = []
        persistHistorySnapshot([])
    }

    func revealInFinder(_ url: URL) {
        NSWorkspace.shared.activateFileViewerSelecting([url])
    }

    func openFullDiskAccessSettings() {
        if let url = SystemPermission.fullDiskAccess.settingsURL {
            NSWorkspace.shared.open(url)
        }
    }
}
