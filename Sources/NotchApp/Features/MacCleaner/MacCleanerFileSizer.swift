import Foundation

struct MacCleanerMeasuredSize: Equatable, Sendable {
    let bytes: UInt64
    let fileCount: Int
    let latestModificationDate: Date?
}

struct MacCleanerMatchedFile: Sendable {
    let url: URL
    let bytes: UInt64
    let modifiedAt: Date?
}

/// Fast, cancellable, symlink-safe disk measurement and file enumeration utilities.
enum MacCleanerFileSizer {
    private static let sizeKeys: Set<URLResourceKey> = [
        .isRegularFileKey,
        .isSymbolicLinkKey,
        .isDirectoryKey,
        .totalFileAllocatedSizeKey,
        .fileAllocatedSizeKey,
        .fileSizeKey,
        .contentModificationDateKey,
    ]

    static func diskOverview(at url: URL = URL(fileURLWithPath: "/")) -> MacCleanerDiskOverview? {
        let keys: Set<URLResourceKey> = [
            .volumeTotalCapacityKey,
            .volumeAvailableCapacityKey,
            .volumeAvailableCapacityForImportantUsageKey,
        ]
        guard let values = try? url.resourceValues(forKeys: keys),
              let total = values.volumeTotalCapacity, total > 0 else {
            return nil
        }
        let available = UInt64(max(0, values.volumeAvailableCapacity ?? 0))
        let important = UInt64(max(0, values.volumeAvailableCapacityForImportantUsage ?? Int64(available)))
        return MacCleanerDiskOverview(
            totalBytes: UInt64(total),
            availableBytes: available,
            importantAvailableBytes: important
        )
    }

    static func measure(
        url: URL,
        olderThan cutoffDate: Date? = nil,
        fileManager: FileManager = .default
    ) throws -> MacCleanerMeasuredSize {
        try Task.checkCancellation()
        guard let rootValues = try? url.resourceValues(forKeys: sizeKeys) else {
            return MacCleanerMeasuredSize(bytes: 0, fileCount: 0, latestModificationDate: nil)
        }
        if rootValues.isSymbolicLink == true {
            return MacCleanerMeasuredSize(bytes: 0, fileCount: 0, latestModificationDate: nil)
        }

        if rootValues.isDirectory != true {
            let modified = rootValues.contentModificationDate
            if let cutoffDate {
                guard let modified, modified <= cutoffDate else {
                    return MacCleanerMeasuredSize(bytes: 0, fileCount: 0, latestModificationDate: nil)
                }
            }
            return MacCleanerMeasuredSize(
                bytes: allocatedSize(from: rootValues),
                fileCount: 1,
                latestModificationDate: modified
            )
        }

        let matched = try collectRegularFiles(in: url, olderThan: cutoffDate, fileManager: fileManager)
        var totalBytes: UInt64 = 0
        var latestMod = cutoffDate == nil ? rootValues.contentModificationDate : nil
        for file in matched {
            totalBytes &+= file.bytes
            if let modDate = file.modifiedAt {
                if let current = latestMod {
                    if modDate > current { latestMod = modDate }
                } else {
                    latestMod = modDate
                }
            }
        }
        return MacCleanerMeasuredSize(bytes: totalBytes, fileCount: matched.count, latestModificationDate: latestMod)
    }

    /// Single source of truth for enumerating non-symlink regular files with optional age cutoff.
    /// Files with unknown modification date are skipped when `olderThan` is active.
    static func collectRegularFiles(
        in directory: URL,
        olderThan cutoffDate: Date? = nil,
        fileManager: FileManager = .default
    ) throws -> [MacCleanerMatchedFile] {
        try Task.checkCancellation()
        guard let enumerator = fileManager.enumerator(
            at: directory,
            includingPropertiesForKeys: Array(sizeKeys),
            options: [],
            errorHandler: { _, _ in true }
        ) else {
            return []
        }

        var files: [MacCleanerMatchedFile] = []
        var step = 0

        for case let childURL as URL in enumerator {
            step += 1
            if step % 256 == 0 {
                try Task.checkCancellation()
            }
            guard let values = try? childURL.resourceValues(forKeys: sizeKeys) else { continue }
            if values.isSymbolicLink == true {
                if values.isDirectory == true {
                    enumerator.skipDescendants()
                }
                continue
            }
            guard values.isRegularFile == true else { continue }
            let modDate = values.contentModificationDate
            if let cutoffDate {
                guard let modDate, modDate <= cutoffDate else { continue }
            }
            files.append(MacCleanerMatchedFile(
                url: childURL,
                bytes: allocatedSize(from: values),
                modifiedAt: modDate
            ))
        }

        return files
    }

    static func allocatedSize(from values: URLResourceValues) -> UInt64 {
        if let totalAllocated = values.totalFileAllocatedSize, totalAllocated > 0 {
            return UInt64(totalAllocated)
        }
        if let allocated = values.fileAllocatedSize, allocated > 0 {
            return UInt64(allocated)
        }
        if let logical = values.fileSize, logical > 0 {
            return UInt64(logical)
        }
        return 0
    }
}
