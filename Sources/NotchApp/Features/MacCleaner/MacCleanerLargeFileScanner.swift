import Foundation

/// Scans user folders for large and/or old files without entering packages, VCS directories, or symlinks.
struct MacCleanerLargeFileScanner: Sendable {
    let homeDirectory: URL
    let minBytes: UInt64
    let minAgeDays: Int
    let customExclusions: [String]
    let maxResults: Int
    let now: Date

    private static let defaultRoots = ["Downloads", "Desktop", "Documents", "Movies", "Music", "Pictures"]
    private static let skippedDirectoryNames: Set<String> = [
        ".git",
        ".hg",
        ".svn",
        "node_modules",
        ".build",
        "DerivedData",
        "Pods",
        ".venv",
        "venv",
    ]
    private static let resourceKeys: Set<URLResourceKey> = [
        .isRegularFileKey,
        .isDirectoryKey,
        .isPackageKey,
        .isSymbolicLinkKey,
        .totalFileAllocatedSizeKey,
        .fileAllocatedSizeKey,
        .fileSizeKey,
        .contentModificationDateKey,
        .contentAccessDateKey,
    ]

    init(
        homeDirectory: URL = FileManager.default.homeDirectoryForCurrentUser,
        minBytes: UInt64 = 100_000_000,
        minAgeDays: Int = 0,
        customExclusions: [String] = [],
        maxResults: Int = 250,
        now: Date = .now
    ) {
        self.homeDirectory = homeDirectory
        self.minBytes = minBytes
        self.minAgeDays = max(0, minAgeDays)
        self.customExclusions = customExclusions
        self.maxResults = maxResults
        self.now = now
    }

    func scan(progress: (@Sendable (String) -> Void)? = nil) throws -> [MacCleanerItem] {
        let fm = FileManager.default
        let ageCutoff: Date? = minAgeDays > 0 ? now.addingTimeInterval(-TimeInterval(minAgeDays) * 86_400) : nil
        var results: [MacCleanerItem] = []

        for folderName in Self.defaultRoots {
            try Task.checkCancellation()
            let root = homeDirectory.appendingPathComponent(folderName, isDirectory: true)
            guard fm.fileExists(atPath: root.path),
                  !MacCleanerSafetyPolicy.isExcluded(url: root, customExclusions: customExclusions) else {
                continue
            }
            progress?("Поиск крупных файлов в \(folderName)…")
            try scanRoot(root, rootLabel: folderName, ageCutoff: ageCutoff, fm: fm, results: &results)
        }

        results.sort { lhs, rhs in
            if lhs.sizeBytes != rhs.sizeBytes { return lhs.sizeBytes > rhs.sizeBytes }
            return lhs.title.localizedCaseInsensitiveCompare(rhs.title) == .orderedAscending
        }
        if results.count > maxResults {
            return Array(results.prefix(maxResults))
        }
        return results
    }

    private func scanRoot(
        _ root: URL,
        rootLabel: String,
        ageCutoff: Date?,
        fm: FileManager,
        results: inout [MacCleanerItem]
    ) throws {
        guard let enumerator = fm.enumerator(
            at: root,
            includingPropertiesForKeys: Array(Self.resourceKeys),
            options: [.skipsHiddenFiles, .skipsPackageDescendants],
            errorHandler: { _, _ in true }
        ) else {
            return
        }

        var step = 0
        for case let url as URL in enumerator {
            step += 1
            if step % 256 == 0 {
                try Task.checkCancellation()
            }
            guard let values = try? url.resourceValues(forKeys: Self.resourceKeys) else { continue }
            if values.isSymbolicLink == true {
                if values.isDirectory == true { enumerator.skipDescendants() }
                continue
            }
            if values.isDirectory == true {
                let name = url.lastPathComponent
                if values.isPackage == true
                    || Self.skippedDirectoryNames.contains(name)
                    || MacCleanerSafetyPolicy.isExcluded(url: url, customExclusions: customExclusions) {
                    enumerator.skipDescendants()
                }
                continue
            }
            guard values.isRegularFile == true else { continue }
            let size = MacCleanerFileSizer.allocatedSize(from: values)
            guard size >= minBytes else { continue }

            let lastTouched = values.contentModificationDate ?? values.contentAccessDate
            if let ageCutoff, let lastTouched, lastTouched > ageCutoff {
                continue
            }

            guard MacCleanerSafetyPolicy.validateDeletion(
                url: url,
                homeDirectory: homeDirectory,
                customExclusions: customExclusions,
                fileManager: fm
            ).isAllowed else { continue }

            let kind = MacCleanerLargeFileKind.classify(extension: url.pathExtension)
            let parentName = url.deletingLastPathComponent().lastPathComponent
            let subtitle = parentName == rootLabel ? rootLabel : "\(rootLabel)/…/\(parentName)"

            results.append(MacCleanerItem(
                category: .largeFiles,
                title: url.lastPathComponent,
                subtitle: subtitle,
                url: url,
                sizeBytes: size,
                fileCount: 1,
                modifiedAt: lastTouched,
                safety: .review,
                largeFileKind: kind
            ))
        }
    }
}
