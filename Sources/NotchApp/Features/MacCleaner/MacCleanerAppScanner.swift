import Foundation

struct MacCleanerAppScanOutput: Sendable {
    let apps: [MacCleanerAppInfo]
    let leftovers: [MacCleanerItem]
    let orphanGroups: [MacCleanerOrphanGroup]
}

/// Discovers installed applications (including 1-level vendor subfolders), maps all related
/// caches/preferences/containers via `MacCleanerAppRelatedFinder`, and groups orphaned leftovers.
struct MacCleanerAppScanner: Sendable {
    let homeDirectory: URL
    let systemLibraryDirectory: URL
    let userApplicationsDirectories: [URL]
    let installedLookupDirectories: [URL]
    let customExclusions: [String]
    let runningBundleIdentifiers: Set<String>

    private static let minimumLeftoverBytes: UInt64 = 4_096

    private static let orphanSearchLocations: [(relativePath: String, kindLabel: String)] = [
        ("Library/Application Support", "Application Support"),
        ("Library/Containers", "Контейнер"),
        ("Library/Group Containers", "Group Container"),
        ("Library/Application Scripts", "Скрипты"),
        ("Library/Preferences", "Настройки"),
        ("Library/HTTPStorages", "HTTP-хранилище"),
        ("Library/WebKit", "WebKit"),
        ("Library/LaunchAgents", "LaunchAgent"),
    ]

    init(
        homeDirectory: URL = FileManager.default.homeDirectoryForCurrentUser,
        systemLibraryDirectory: URL = URL(fileURLWithPath: "/Library", isDirectory: true),
        userApplicationsDirectories: [URL]? = nil,
        installedLookupDirectories: [URL]? = nil,
        customExclusions: [String] = [],
        runningBundleIdentifiers: Set<String> = []
    ) {
        self.homeDirectory = homeDirectory
        self.systemLibraryDirectory = systemLibraryDirectory
        let userApps = userApplicationsDirectories ?? [
            URL(fileURLWithPath: "/Applications", isDirectory: true),
            homeDirectory.appendingPathComponent("Applications", isDirectory: true),
        ]
        self.userApplicationsDirectories = userApps
        self.installedLookupDirectories = installedLookupDirectories ?? (userApps + [
            URL(fileURLWithPath: "/Applications/Utilities", isDirectory: true),
            URL(fileURLWithPath: "/System/Applications", isDirectory: true),
            URL(fileURLWithPath: "/System/Applications/Utilities", isDirectory: true),
            URL(fileURLWithPath: "/System/Library/CoreServices", isDirectory: true),
        ])
        self.customExclusions = customExclusions
        self.runningBundleIdentifiers = Set(runningBundleIdentifiers.map { $0.lowercased() })
    }

    func scan(progress: (@Sendable (String) -> Void)? = nil) throws -> MacCleanerAppScanOutput {
        let fm = FileManager.default
        progress?("Поиск установленных приложений и их остатков…")

        let allInstalledBundleIDs = collectInstalledBundleIDs(fm: fm)
        let relatedFinder = MacCleanerAppRelatedFinder(
            homeDirectory: homeDirectory,
            systemLibraryDirectory: systemLibraryDirectory,
            customExclusions: customExclusions
        )

        var apps: [MacCleanerAppInfo] = []
        var seenBundlePaths: Set<String> = []

        for directory in userApplicationsDirectories {
            for appURL in discoverAppBundles(in: directory, maxDepth: 2, fm: fm) {
                try Task.checkCancellation()
                let normalized = MacCleanerSafetyPolicy.normalize(appURL.path)
                guard seenBundlePaths.insert(normalized).inserted else { continue }
                guard let info = try inspectApp(
                    at: appURL,
                    relatedFinder: relatedFinder,
                    installedBundleIDs: allInstalledBundleIDs,
                    fm: fm
                ) else { continue }
                apps.append(info)
            }
        }

        apps.sort { lhs, rhs in
            if lhs.totalSizeBytes != rhs.totalSizeBytes { return lhs.totalSizeBytes > rhs.totalSizeBytes }
            return lhs.name.localizedCaseInsensitiveCompare(rhs.name) == .orderedAscending
        }

        progress?("Поиск хвостов удалённых приложений…")
        let leftovers = try findOrphanedLeftovers(installedBundleIDs: allInstalledBundleIDs, fm: fm)
        let orphanGroups = Self.groupOrphans(leftovers)

        return MacCleanerAppScanOutput(apps: apps, leftovers: leftovers, orphanGroups: orphanGroups)
    }

    /// Inspects any single `.app` bundle (used by drag-and-drop or manual app picker).
    func inspectSingleApp(at appURL: URL) throws -> MacCleanerAppInfo? {
        let fm = FileManager.default
        let allInstalledBundleIDs = collectInstalledBundleIDs(fm: fm)
        let relatedFinder = MacCleanerAppRelatedFinder(
            homeDirectory: homeDirectory,
            systemLibraryDirectory: systemLibraryDirectory,
            customExclusions: customExclusions
        )
        return try inspectApp(
            at: appURL,
            relatedFinder: relatedFinder,
            installedBundleIDs: allInstalledBundleIDs,
            fm: fm
        )
    }

    private func inspectApp(
        at appURL: URL,
        relatedFinder: MacCleanerAppRelatedFinder,
        installedBundleIDs: Set<String>,
        fm: FileManager
    ) throws -> MacCleanerAppInfo? {
        guard appURL.pathExtension.lowercased() == "app" else { return nil }
        guard MacCleanerSafetyPolicy.validateDeletion(
            url: appURL,
            homeDirectory: homeDirectory,
            customExclusions: customExclusions,
            allowApplicationsBundle: true,
            fileManager: fm
        ).isAllowed else { return nil }

        let identity = readIdentity(at: appURL, fm: fm)
        if let bundleID = identity.bundleID, MacCleanerSafetyPolicy.isProtectedBundleID(bundleID) {
            return nil
        }

        let bundleSize = (try? MacCleanerFileSizer.measure(url: appURL, fileManager: fm).bytes) ?? 0
        let associated = try relatedFinder.findRelatedFiles(
            for: identity,
            installedBundleIDs: installedBundleIDs,
            fm: fm
        )
        let lastUsed = (try? appURL.resourceValues(forKeys: [.contentAccessDateKey, .contentModificationDateKey]))
            .flatMap { $0.contentAccessDate ?? $0.contentModificationDate }

        return MacCleanerAppInfo(
            id: MacCleanerSafetyPolicy.normalize(appURL.path),
            name: identity.displayName,
            bundleIdentifier: identity.bundleID,
            version: identity.version,
            bundleURL: appURL,
            bundleSizeBytes: bundleSize,
            associatedFiles: associated,
            lastUsedAt: lastUsed,
            isAppStore: identity.isAppStore
        )
    }

    private func discoverAppBundles(in directory: URL, maxDepth: Int, fm: FileManager) -> [URL] {
        guard maxDepth > 0,
              let entries = try? fm.contentsOfDirectory(
                at: directory,
                includingPropertiesForKeys: [.isDirectoryKey, .isSymbolicLinkKey],
                options: [.skipsHiddenFiles]
              ) else { return [] }

        var found: [URL] = []
        for entry in entries {
            let values = try? entry.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey])
            guard values?.isSymbolicLink != true, values?.isDirectory == true else { continue }
            if entry.pathExtension.lowercased() == "app" {
                found.append(entry)
            } else if maxDepth > 1, entry.lastPathComponent != "Utilities" {
                found.append(contentsOf: discoverAppBundles(in: entry, maxDepth: maxDepth - 1, fm: fm))
            }
        }
        return found
    }

    private func collectInstalledBundleIDs(fm: FileManager) -> Set<String> {
        var ids = runningBundleIdentifiers
        for dir in installedLookupDirectories {
            for entry in discoverAppBundles(in: dir, maxDepth: 2, fm: fm) {
                if let bundleID = readIdentity(at: entry, fm: fm).bundleID {
                    ids.insert(bundleID.lowercased())
                }
            }
        }
        return ids
    }

    private func readIdentity(at appURL: URL, fm: FileManager) -> MacCleanerAppIdentity {
        let infoURL = appURL.appendingPathComponent("Contents/Info.plist")
        let receiptURL = appURL.appendingPathComponent("Contents/_MASReceipt/receipt")
        let bundleFileName = appURL.deletingPathExtension().lastPathComponent
        let isAppStore = fm.fileExists(atPath: receiptURL.path)

        guard let data = try? Data(contentsOf: infoURL),
              let plist = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any] else {
            return MacCleanerAppIdentity(
                displayName: bundleFileName,
                bundleFileName: bundleFileName,
                bundleID: nil,
                executableName: nil,
                version: nil,
                isAppStore: isAppStore
            )
        }
        let displayName = (plist["CFBundleDisplayName"] as? String)
            ?? (plist["CFBundleName"] as? String)
            ?? bundleFileName
        let bundleID = plist["CFBundleIdentifier"] as? String
        let executable = plist["CFBundleExecutable"] as? String
        let version = (plist["CFBundleShortVersionString"] as? String) ?? (plist["CFBundleVersion"] as? String)
        return MacCleanerAppIdentity(
            displayName: displayName.isEmpty ? bundleFileName : displayName,
            bundleFileName: bundleFileName,
            bundleID: bundleID,
            executableName: executable,
            version: version,
            isAppStore: isAppStore
        )
    }

    private func findOrphanedLeftovers(
        installedBundleIDs: Set<String>,
        fm: FileManager
    ) throws -> [MacCleanerItem] {
        var items: [MacCleanerItem] = []

        for location in Self.orphanSearchLocations {
            let root = homeDirectory.appendingPathComponent(location.relativePath, isDirectory: true)
            guard let entries = try? fm.contentsOfDirectory(
                at: root,
                includingPropertiesForKeys: [.isDirectoryKey, .isSymbolicLinkKey],
                options: [.skipsHiddenFiles]
            ) else { continue }

            for entry in entries {
                try Task.checkCancellation()
                guard let candidateID = extractReverseDNSBundleID(from: entry.lastPathComponent) else { continue }
                if MacCleanerSafetyPolicy.isProtectedBundleID(candidateID) { continue }
                if matchesInstalledBundleID(candidateID, installed: installedBundleIDs) { continue }

                guard MacCleanerSafetyPolicy.validateDeletion(
                    url: entry,
                    homeDirectory: homeDirectory,
                    customExclusions: customExclusions,
                    fileManager: fm
                ).isAllowed else { continue }

                let measured = try MacCleanerFileSizer.measure(url: entry, fileManager: fm)
                guard measured.bytes >= Self.minimumLeftoverBytes else { continue }

                items.append(MacCleanerItem(
                    category: .appLeftovers,
                    title: candidateID,
                    subtitle: "\(location.kindLabel) · \(entry.lastPathComponent)",
                    url: entry,
                    sizeBytes: measured.bytes,
                    fileCount: max(1, measured.fileCount),
                    modifiedAt: measured.latestModificationDate,
                    safety: .review
                ))
            }
        }

        return items.sorted { $0.sizeBytes > $1.sizeBytes }
    }

    static func groupOrphans(_ items: [MacCleanerItem]) -> [MacCleanerOrphanGroup] {
        let grouped = Dictionary(grouping: items) { $0.title.lowercased() }
        return grouped.map { key, groupItems in
            let title = groupItems.first?.title ?? key
            let sorted = groupItems.sorted { $0.sizeBytes > $1.sizeBytes }
            return MacCleanerOrphanGroup(id: key, title: title, items: sorted)
        }.sorted { $0.totalSizeBytes > $1.totalSizeBytes }
    }

    /// Extracts reverse-DNS identifiers including Group Container forms like `TEAMID.com.vendor.App`
    /// and `group.com.vendor.App`.
    private func extractReverseDNSBundleID(from filename: String) -> String? {
        var base = filename
        if base.lowercased().hasSuffix(".plist") {
            base = String(base.dropLast(".plist".count))
        }
        let allowedTLDs: Set<String> = ["com", "org", "net", "io", "app", "dev", "me", "co", "ru", "de", "uk", "ai"]
        var segments = base.split(separator: ".").map(String.init)
        guard segments.count >= 3 else { return nil }
        if segments[0].lowercased() == "group", segments.count >= 4 {
            segments.removeFirst()
        } else if !allowedTLDs.contains(segments[0].lowercased()),
                  segments.count >= 4,
                  segments[0].count == 10,
                  allowedTLDs.contains(segments[1].lowercased()) {
            // Apple Team ID prefix on Group Containers, e.g. 6N38VWS5BX.ru.keepcoder.Telegram
            segments.removeFirst()
        }
        guard segments.count >= 3, allowedTLDs.contains(segments[0].lowercased()) else { return nil }
        guard segments.allSatisfy({ !$0.isEmpty && !$0.contains(" ") }) else { return nil }
        return segments.joined(separator: ".")
    }

    private func matchesInstalledBundleID(_ candidate: String, installed: Set<String>) -> Bool {
        let lower = candidate.lowercased()
        if installed.contains(lower) { return true }
        return installed.contains { installedID in
            lower.hasPrefix(installedID + ".") || installedID.hasPrefix(lower + ".")
        }
    }
}
