import Foundation

struct MacCleanerExecutionTarget: Sendable {
    let title: String
    let url: URL
    let expectedBytes: UInt64
    let cleanContentsOnly: Bool
    let olderThanDate: Date?
    let forcePermanentForRetentionCache: Bool
    let allowApplicationsBundle: Bool
    let isTrashContainer: Bool

    init(item: MacCleanerItem) {
        self.title = item.title
        self.url = item.url
        self.expectedBytes = item.sizeBytes
        self.cleanContentsOnly = item.cleanContentsOnly
        self.olderThanDate = item.olderThanDate
        // Safe cache folders with retention (e.g. Telegram postbox/media) can contain thousands of
        // hashed files; removing them directly avoids flooding Trash with thousands of tiny items.
        self.forcePermanentForRetentionCache = item.safety == .safe && item.olderThanDate != nil
        self.allowApplicationsBundle = false
        self.isTrashContainer = item.category == .trash
    }

    init(
        title: String,
        url: URL,
        expectedBytes: UInt64,
        cleanContentsOnly: Bool = false,
        olderThanDate: Date? = nil,
        forcePermanentForRetentionCache: Bool = false,
        allowApplicationsBundle: Bool = false,
        isTrashContainer: Bool = false
    ) {
        self.title = title
        self.url = url
        self.expectedBytes = expectedBytes
        self.cleanContentsOnly = cleanContentsOnly
        self.olderThanDate = olderThanDate
        self.forcePermanentForRetentionCache = forcePermanentForRetentionCache
        self.allowApplicationsBundle = allowApplicationsBundle
        self.isTrashContainer = isTrashContainer
    }
}

/// Validates and executes file cleanup operations off the MainActor.
struct MacCleanerExecutor: Sendable {
    typealias DeleteAction = @Sendable (URL, MacCleanerDeletionMode) throws -> Void

    let homeDirectory: URL
    let customExclusions: [String]
    let deleteAction: DeleteAction

    init(
        homeDirectory: URL = FileManager.default.homeDirectoryForCurrentUser,
        customExclusions: [String] = [],
        deleteAction: DeleteAction? = nil
    ) {
        self.homeDirectory = homeDirectory
        self.customExclusions = customExclusions
        self.deleteAction = deleteAction ?? Self.defaultDeleteAction
    }

    func execute(
        targets: [MacCleanerExecutionTarget],
        mode: MacCleanerDeletionMode,
        progress: (@Sendable (Int, Int, String, UInt64) -> Void)? = nil
    ) -> MacCleanerCleanReport {
        let fm = FileManager.default
        var freedBytes: UInt64 = 0
        var cleanedCount = 0
        var failures: [MacCleanerFailure] = []

        for (index, target) in targets.enumerated() {
            progress?(index + 1, targets.count, target.title, freedBytes)

            if target.isTrashContainer {
                let trashOutcome = cleanTrashContents(at: target.url, fm: fm)
                freedBytes &+= trashOutcome.freedBytes
                if trashOutcome.deletedAny { cleanedCount += 1 }
                failures.append(contentsOf: trashOutcome.failures)
                progress?(index + 1, targets.count, target.title, freedBytes)
                continue
            }

            let decision = MacCleanerSafetyPolicy.validateDeletion(
                url: target.url,
                homeDirectory: homeDirectory,
                customExclusions: customExclusions,
                allowApplicationsBundle: target.allowApplicationsBundle,
                fileManager: fm
            )
            guard decision.isAllowed else {
                if case .blocked(let reason) = decision {
                    failures.append(MacCleanerFailure(title: target.title, path: target.url.path, reason: reason))
                }
                continue
            }

            guard fm.fileExists(atPath: target.url.path) else { continue }

            if target.cleanContentsOnly {
                let outcome = cleanDirectoryContents(target: target, mode: mode, fm: fm)
                freedBytes &+= outcome.freedBytes
                if outcome.deletedAny { cleanedCount += 1 }
                failures.append(contentsOf: outcome.failures)
            } else {
                let actualBytes = (try? MacCleanerFileSizer.measure(url: target.url, fileManager: fm).bytes)
                    ?? target.expectedBytes
                do {
                    try deleteAction(target.url, mode)
                    freedBytes &+= actualBytes
                    cleanedCount += 1
                } catch {
                    failures.append(MacCleanerFailure(
                        title: target.title,
                        path: target.url.path,
                        reason: friendlyErrorMessage(error)
                    ))
                }
            }
            progress?(index + 1, targets.count, target.title, freedBytes)
        }

        return MacCleanerCleanReport(
            freedBytes: freedBytes,
            cleanedItemsCount: cleanedCount,
            deletionMode: mode,
            failures: failures,
            completedAt: .now
        )
    }

    private func cleanDirectoryContents(
        target: MacCleanerExecutionTarget,
        mode: MacCleanerDeletionMode,
        fm: FileManager
    ) -> (freedBytes: UInt64, deletedAny: Bool, failures: [MacCleanerFailure]) {
        if let cutoff = target.olderThanDate {
            let effectiveMode: MacCleanerDeletionMode = target.forcePermanentForRetentionCache ? .permanent : mode
            return cleanFilesOlderThan(cutoff, inside: target.url, title: target.title, mode: effectiveMode, fm: fm)
        }

        guard let children = try? fm.contentsOfDirectory(
            at: target.url,
            includingPropertiesForKeys: [.isSymbolicLinkKey],
            options: []
        ) else {
            return (0, false, [MacCleanerFailure(
                title: target.title,
                path: target.url.path,
                reason: "Нет доступа к содержимому папки."
            )])
        }

        var freed: UInt64 = 0
        var deletedAny = false
        var failures: [MacCleanerFailure] = []

        for child in children where child.lastPathComponent != ".DS_Store" {
            let decision = MacCleanerSafetyPolicy.validateDeletion(
                url: child,
                homeDirectory: homeDirectory,
                customExclusions: customExclusions,
                fileManager: fm
            )
            guard decision.isAllowed else { continue }
            let bytes = (try? MacCleanerFileSizer.measure(url: child, fileManager: fm).bytes) ?? 0
            do {
                try deleteAction(child, mode)
                freed &+= bytes
                deletedAny = true
            } catch {
                failures.append(MacCleanerFailure(
                    title: "\(target.title) / \(child.lastPathComponent)",
                    path: child.path,
                    reason: friendlyErrorMessage(error)
                ))
            }
        }
        return (freed, deletedAny, failures)
    }

    private func cleanFilesOlderThan(
        _ cutoff: Date,
        inside directory: URL,
        title: String,
        mode: MacCleanerDeletionMode,
        fm: FileManager
    ) -> (freedBytes: UInt64, deletedAny: Bool, failures: [MacCleanerFailure]) {
        guard let matched = try? MacCleanerFileSizer.collectRegularFiles(
            in: directory,
            olderThan: cutoff,
            fileManager: fm
        ) else {
            return (0, false, [])
        }

        var freed: UInt64 = 0
        var deletedAny = false
        var failures: [MacCleanerFailure] = []
        for entry in matched {
            guard MacCleanerSafetyPolicy.validateDeletion(
                url: entry.url,
                homeDirectory: homeDirectory,
                customExclusions: customExclusions,
                fileManager: fm
            ).isAllowed else { continue }
            do {
                try deleteAction(entry.url, mode)
                freed &+= entry.bytes
                deletedAny = true
            } catch {
                failures.append(MacCleanerFailure(
                    title: "\(title) / \(entry.url.lastPathComponent)",
                    path: entry.url.path,
                    reason: friendlyErrorMessage(error)
                ))
            }
        }
        return (freed, deletedAny, failures)
    }

    private func cleanTrashContents(
        at trashURL: URL,
        fm: FileManager
    ) -> (freedBytes: UInt64, deletedAny: Bool, failures: [MacCleanerFailure]) {
        guard let children = try? fm.contentsOfDirectory(
            at: trashURL,
            includingPropertiesForKeys: [.isSymbolicLinkKey],
            options: [.skipsHiddenFiles]
        ) else {
            return (0, false, [MacCleanerFailure(
                title: "Корзина",
                path: trashURL.path,
                reason: "Для очистки Корзины нужен «Полный доступ к диску» в Системных настройках."
            )])
        }

        var freed: UInt64 = 0
        var deletedAny = false
        var failures: [MacCleanerFailure] = []
        for child in children {
            // Removing a symlink inside ~/.Trash deletes only the link itself, never its target.
            let decision = MacCleanerSafetyPolicy.validateDeletion(
                url: child,
                homeDirectory: homeDirectory,
                customExclusions: customExclusions,
                allowSymlinkLeaf: true,
                fileManager: fm
            )
            guard decision.isAllowed else { continue }
            let bytes = (try? MacCleanerFileSizer.measure(url: child, fileManager: fm).bytes) ?? 0
            do {
                // Items already inside ~/.Trash must be permanently removed to empty Trash.
                try deleteAction(child, .permanent)
                freed &+= bytes
                deletedAny = true
            } catch {
                failures.append(MacCleanerFailure(
                    title: "Корзина / \(child.lastPathComponent)",
                    path: child.path,
                    reason: friendlyErrorMessage(error)
                ))
            }
        }
        return (freed, deletedAny, failures)
    }

    private func friendlyErrorMessage(_ error: Error) -> String {
        let nsError = error as NSError
        if nsError.domain == NSCocoaErrorDomain,
           nsError.code == NSFileWriteNoPermissionError || nsError.code == NSFileReadNoPermissionError {
            return "Недостаточно прав доступа (проверьте «Полный доступ к диску»)."
        }
        if nsError.domain == NSPOSIXErrorDomain,
           nsError.code == Int(EACCES) || nsError.code == Int(EPERM) {
            return "Операция запрещена системой (нет прав доступа)."
        }
        return error.localizedDescription
    }

    static let defaultDeleteAction: DeleteAction = { url, mode in
        let fm = FileManager.default
        switch mode {
        case .moveToTrash:
            try fm.trashItem(at: url, resultingItemURL: nil)
        case .permanent:
            try fm.removeItem(at: url)
        }
    }
}
