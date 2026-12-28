import Foundation

struct MacCleanerJunkScanOutput: Sendable {
    let items: [MacCleanerItem]
    let skippedPermissionPaths: [String]
}

/// Scans System Junk, Developer Junk, Browser Caches, Messenger Media/Caches, Installers, and Trash.
struct MacCleanerJunkScanner: Sendable {
    let homeDirectory: URL
    let customExclusions: [String]
    let messengerRetention: MacCleanerRetentionPeriod
    let now: Date

    private static let minimumDisplayBytes: UInt64 = 1_024
    private static let installerExtensions: Set<String> = ["dmg", "pkg", "mpkg", "ipsw"]

    init(
        homeDirectory: URL = FileManager.default.homeDirectoryForCurrentUser,
        customExclusions: [String] = [],
        messengerRetention: MacCleanerRetentionPeriod = .days30,
        now: Date = .now
    ) {
        self.homeDirectory = homeDirectory
        self.customExclusions = customExclusions
        self.messengerRetention = messengerRetention
        self.now = now
    }

    func scan(progress: (@Sendable (String) -> Void)? = nil) throws -> MacCleanerJunkScanOutput {
        let fm = FileManager.default
        var items: [MacCleanerItem] = []
        var skippedPermissions: [String] = []
        var claimedPaths: Set<String> = []

        progress?("Проверка кэшей браузеров и мессенджеров…")
        scanTargets(MacCleanerJunkCatalog.browserTargets + MacCleanerJunkCatalog.messengerTargets, fm: fm, items: &items, skipped: &skippedPermissions, claimed: &claimedPaths)
        try scanTelegramPostboxMedia(fm: fm, items: &items, skipped: &skippedPermissions, claimed: &claimedPaths)

        progress?("Проверка кэшей разработчика…")
        scanTargets(MacCleanerJunkCatalog.developerTargets, fm: fm, items: &items, skipped: &skippedPermissions, claimed: &claimedPaths)
        try scanXcodeDerivedAndDeviceSupport(fm: fm, items: &items, skipped: &skippedPermissions, claimed: &claimedPaths)

        progress?("Проверка системного мусора и логов…")
        try scanUserCaches(fm: fm, items: &items, skipped: &skippedPermissions, claimed: &claimedPaths)
        try scanLogs(fm: fm, items: &items, skipped: &skippedPermissions)
        try scanSavedAppStates(fm: fm, items: &items, skipped: &skippedPermissions)
        try scanInstallers(fm: fm, items: &items, skipped: &skippedPermissions)
        try scanTrash(fm: fm, items: &items, skipped: &skippedPermissions)

        items.sort { lhs, rhs in
            if lhs.sizeBytes != rhs.sizeBytes { return lhs.sizeBytes > rhs.sizeBytes }
            return lhs.title.localizedCaseInsensitiveCompare(rhs.title) == .orderedAscending
        }
        return MacCleanerJunkScanOutput(items: items, skippedPermissionPaths: skippedPermissions)
    }

    private func scanTargets(
        _ targets: [MacCleanerStaticTarget],
        fm: FileManager,
        items: inout [MacCleanerItem],
        skipped: inout [String],
        claimed: inout Set<String>
    ) {
        for target in targets {
            let url = homeDirectory.appendingPathComponent(target.relativePath, isDirectory: true)
            let normalized = MacCleanerSafetyPolicy.normalize(url.path)
            claimed.insert(normalized)
            guard fm.fileExists(atPath: url.path) else { continue }
            guard MacCleanerSafetyPolicy.validateDeletion(
                url: url,
                homeDirectory: homeDirectory,
                customExclusions: customExclusions,
                fileManager: fm
            ).isAllowed else { continue }

            if !fm.isReadableFile(atPath: url.path) {
                skipped.append(url.path)
                continue
            }

            let cutoff: Date? = target.appliesMessengerRetention
                ? messengerRetention.cutoffInterval.map { now.addingTimeInterval(-$0) }
                : nil

            guard let measured = try? MacCleanerFileSizer.measure(url: url, olderThan: cutoff, fileManager: fm),
                  measured.bytes >= Self.minimumDisplayBytes,
                  measured.fileCount > 0 else { continue }

            let subtitle = cutoff != nil
                ? "\(target.subtitle) · \(messengerRetention.title.lowercased())"
                : target.subtitle

            items.append(MacCleanerItem(
                category: target.category,
                title: target.title,
                subtitle: subtitle,
                url: url,
                sizeBytes: measured.bytes,
                fileCount: measured.fileCount,
                modifiedAt: measured.latestModificationDate,
                safety: target.safety,
                cleanContentsOnly: target.cleanContentsOnly,
                olderThanDate: cutoff
            ))
        }
    }

    private func scanTelegramPostboxMedia(
        fm: FileManager,
        items: inout [MacCleanerItem],
        skipped: inout [String],
        claimed: inout Set<String>
    ) throws {
        let groupRoot = homeDirectory
            .appendingPathComponent("Library/Group Containers/6N38VWS5BX.ru.keepcoder.Telegram", isDirectory: true)
        guard fm.fileExists(atPath: groupRoot.path) else { return }
        let cutoff = messengerRetention.cutoffInterval.map { now.addingTimeInterval(-$0) }

        for channel in ["stable", "appstore", "beta"] {
            let channelDir = groupRoot.appendingPathComponent(channel, isDirectory: true)
            guard let accounts = contentsOrRecordPermission(of: channelDir, fm: fm, skipped: &skipped) else { continue }
            for account in accounts where account.lastPathComponent.hasPrefix("account-") {
                for leaf in ["postbox/media", "postbox/cache"] {
                    try Task.checkCancellation()
                    let mediaURL = account.appendingPathComponent(leaf, isDirectory: true)
                    claimed.insert(MacCleanerSafetyPolicy.normalize(mediaURL.path))
                    guard fm.fileExists(atPath: mediaURL.path) else { continue }
                    guard MacCleanerSafetyPolicy.validateDeletion(
                        url: mediaURL,
                        homeDirectory: homeDirectory,
                        customExclusions: customExclusions,
                        fileManager: fm
                    ).isAllowed else { continue }

                    let measured = try MacCleanerFileSizer.measure(url: mediaURL, olderThan: cutoff, fileManager: fm)
                    guard measured.bytes >= Self.minimumDisplayBytes, measured.fileCount > 0 else { continue }
                    let label = leaf.hasSuffix("media") ? "Telegram — кэш медиа" : "Telegram — системный кэш"
                    let detail = cutoff != nil
                        ? "Кэш вложений (\(channel)) · \(messengerRetention.title.lowercased())"
                        : "Кэш вложений (\(channel))"
                    items.append(MacCleanerItem(
                        category: .messengerMedia,
                        title: label,
                        subtitle: detail,
                        url: mediaURL,
                        sizeBytes: measured.bytes,
                        fileCount: measured.fileCount,
                        modifiedAt: measured.latestModificationDate,
                        safety: .safe,
                        cleanContentsOnly: true,
                        olderThanDate: cutoff
                    ))
                }
            }
        }
    }

    private func scanXcodeDerivedAndDeviceSupport(
        fm: FileManager,
        items: inout [MacCleanerItem],
        skipped: inout [String],
        claimed: inout Set<String>
    ) throws {
        let groupedDirs: [(relative: String, label: String, safety: MacCleanerSafetyLevel)] = [
            ("Library/Developer/Xcode/DerivedData", "Xcode DerivedData", .safe),
            ("Library/Developer/Xcode/iOS DeviceSupport", "iOS DeviceSupport", .safe),
            ("Library/Developer/Xcode/watchOS DeviceSupport", "watchOS DeviceSupport", .safe),
            ("Library/Developer/Xcode/visionOS DeviceSupport", "visionOS DeviceSupport", .safe),
            ("Library/Developer/Xcode/Archives", "Xcode Archives", .review),
        ]
        for group in groupedDirs {
            try Task.checkCancellation()
            let root = homeDirectory.appendingPathComponent(group.relative, isDirectory: true)
            claimed.insert(MacCleanerSafetyPolicy.normalize(root.path))
            guard fm.fileExists(atPath: root.path) else { continue }
            guard let children = contentsOrRecordPermission(of: root, fm: fm, skipped: &skipped) else { continue }
            for child in children where !child.lastPathComponent.hasPrefix(".") {
                try Task.checkCancellation()
                guard MacCleanerSafetyPolicy.validateDeletion(
                    url: child, homeDirectory: homeDirectory, customExclusions: customExclusions, fileManager: fm
                ).isAllowed else { continue }
                let measured = try MacCleanerFileSizer.measure(url: child, fileManager: fm)
                guard measured.bytes >= Self.minimumDisplayBytes else { continue }
                items.append(MacCleanerItem(
                    category: .developerXcode,
                    title: "\(group.label): \(child.lastPathComponent)",
                    subtitle: group.relative,
                    url: child,
                    sizeBytes: measured.bytes,
                    fileCount: max(1, measured.fileCount),
                    modifiedAt: measured.latestModificationDate,
                    safety: group.safety
                ))
            }
        }
    }

    private func scanUserCaches(
        fm: FileManager,
        items: inout [MacCleanerItem],
        skipped: inout [String],
        claimed: inout Set<String>
    ) throws {
        let root = homeDirectory.appendingPathComponent("Library/Caches", isDirectory: true)
        guard let children = contentsOrRecordPermission(of: root, fm: fm, skipped: &skipped) else { return }
        for child in children {
            try Task.checkCancellation()
            let name = child.lastPathComponent
            guard !name.hasPrefix("."), !MacCleanerSafetyPolicy.isProtectedCacheName(name) else { continue }
            let normalized = MacCleanerSafetyPolicy.normalize(child.path)
            if claimed.contains(normalized) || claimed.contains(where: { $0.hasPrefix(normalized + "/") }) {
                continue
            }
            guard MacCleanerSafetyPolicy.validateDeletion(
                url: child, homeDirectory: homeDirectory, customExclusions: customExclusions, fileManager: fm
            ).isAllowed else { continue }
            let measured = try MacCleanerFileSizer.measure(url: child, fileManager: fm)
            guard measured.bytes >= Self.minimumDisplayBytes else { continue }
            items.append(MacCleanerItem(
                category: .userCaches,
                title: name,
                subtitle: "Library/Caches/\(name)",
                url: child,
                sizeBytes: measured.bytes,
                fileCount: max(1, measured.fileCount),
                modifiedAt: measured.latestModificationDate,
                safety: .safe
            ))
        }
    }

    private func scanLogs(fm: FileManager, items: inout [MacCleanerItem], skipped: inout [String]) throws {
        let root = homeDirectory.appendingPathComponent("Library/Logs", isDirectory: true)
        guard let children = contentsOrRecordPermission(of: root, fm: fm, skipped: &skipped) else { return }
        for child in children where !child.lastPathComponent.hasPrefix(".") {
            try Task.checkCancellation()
            guard MacCleanerSafetyPolicy.validateDeletion(
                url: child, homeDirectory: homeDirectory, customExclusions: customExclusions, fileManager: fm
            ).isAllowed else { continue }
            let measured = try MacCleanerFileSizer.measure(url: child, fileManager: fm)
            guard measured.bytes >= Self.minimumDisplayBytes else { continue }
            items.append(MacCleanerItem(
                category: .systemLogs,
                title: child.lastPathComponent,
                subtitle: "Library/Logs/\(child.lastPathComponent)",
                url: child,
                sizeBytes: measured.bytes,
                fileCount: max(1, measured.fileCount),
                modifiedAt: measured.latestModificationDate,
                safety: .safe
            ))
        }
    }

    private func scanSavedAppStates(fm: FileManager, items: inout [MacCleanerItem], skipped: inout [String]) throws {
        let root = homeDirectory.appendingPathComponent("Library/Saved Application State", isDirectory: true)
        guard let children = contentsOrRecordPermission(of: root, fm: fm, skipped: &skipped) else { return }
        for child in children where child.pathExtension == "savedState" {
            try Task.checkCancellation()
            guard MacCleanerSafetyPolicy.validateDeletion(
                url: child, homeDirectory: homeDirectory, customExclusions: customExclusions, fileManager: fm
            ).isAllowed else { continue }
            let measured = try MacCleanerFileSizer.measure(url: child, fileManager: fm)
            guard measured.bytes >= Self.minimumDisplayBytes else { continue }
            let displayName = child.deletingPathExtension().lastPathComponent
            items.append(MacCleanerItem(
                category: .savedAppStates,
                title: displayName,
                subtitle: "Сохранённое состояние окна",
                url: child,
                sizeBytes: measured.bytes,
                fileCount: max(1, measured.fileCount),
                modifiedAt: measured.latestModificationDate,
                safety: .safe
            ))
        }
    }

    private func scanInstallers(fm: FileManager, items: inout [MacCleanerItem], skipped: inout [String]) throws {
        let downloads = homeDirectory.appendingPathComponent("Downloads", isDirectory: true)
        guard let children = contentsOrRecordPermission(of: downloads, fm: fm, skipped: &skipped) else { return }
        for child in children {
            try Task.checkCancellation()
            guard Self.installerExtensions.contains(child.pathExtension.lowercased()) else { continue }
            guard MacCleanerSafetyPolicy.validateDeletion(
                url: child, homeDirectory: homeDirectory, customExclusions: customExclusions, fileManager: fm
            ).isAllowed else { continue }
            let measured = try MacCleanerFileSizer.measure(url: child, fileManager: fm)
            guard measured.bytes >= Self.minimumDisplayBytes else { continue }
            items.append(MacCleanerItem(
                category: .installers,
                title: child.lastPathComponent,
                subtitle: "Загрузки · установщик (.\(child.pathExtension.lowercased()))",
                url: child,
                sizeBytes: measured.bytes,
                fileCount: 1,
                modifiedAt: measured.latestModificationDate,
                safety: .review
            ))
        }
    }

    private func scanTrash(fm: FileManager, items: inout [MacCleanerItem], skipped: inout [String]) throws {
        let trashURL = homeDirectory.appendingPathComponent(".Trash", isDirectory: true)
        guard fm.fileExists(atPath: trashURL.path) else { return }
        guard let children = contentsOrRecordPermission(of: trashURL, fm: fm, skipped: &skipped) else { return }
        let visible = children.filter { !$0.lastPathComponent.hasPrefix(".") }
        guard !visible.isEmpty else { return }
        var totalBytes: UInt64 = 0
        var fileCount = 0
        var latestDate: Date?
        for child in visible {
            try Task.checkCancellation()
            let measured = try MacCleanerFileSizer.measure(url: child, fileManager: fm)
            totalBytes &+= measured.bytes
            fileCount += max(1, measured.fileCount)
            if let mod = measured.latestModificationDate, latestDate == nil || mod > latestDate! {
                latestDate = mod
            }
        }
        items.append(MacCleanerItem(
            category: .trash,
            title: "Корзина (\(visible.count) объектов)",
            subtitle: "~/.Trash · очищается безвозвратно",
            url: trashURL,
            sizeBytes: totalBytes,
            fileCount: fileCount,
            modifiedAt: latestDate,
            safety: .review,
            cleanContentsOnly: true
        ))
    }

    private func contentsOrRecordPermission(
        of directory: URL,
        fm: FileManager,
        skipped: inout [String]
    ) -> [URL]? {
        guard fm.fileExists(atPath: directory.path) else { return nil }
        do {
            return try fm.contentsOfDirectory(
                at: directory,
                includingPropertiesForKeys: [.isDirectoryKey, .isSymbolicLinkKey, .contentModificationDateKey],
                options: [.skipsHiddenFiles]
            )
        } catch let error as NSError where error.domain == NSCocoaErrorDomain && error.code == NSFileReadNoPermissionError {
            skipped.append(directory.path)
            return nil
        } catch let error as NSError where error.domain == NSPOSIXErrorDomain && error.code == Int(EACCES) {
            skipped.append(directory.path)
            return nil
        } catch let error as NSError where error.domain == NSPOSIXErrorDomain && error.code == Int(EPERM) {
            skipped.append(directory.path)
            return nil
        } catch {
            return nil
        }
    }
}
