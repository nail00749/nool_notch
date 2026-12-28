import Foundation
import XCTest
@testable import NotchApp

final class MacCleanerExecutorAndStoreTests: XCTestCase {
    private var root: URL!
    private var fakeHome: URL!
    private var fakeAppsDir: URL!
    private var historyURL: URL!
    private var defaultsSuite: String!
    private var defaults: UserDefaults!

    override func setUpWithError() throws {
        root = FileManager.default.temporaryDirectory
            .appendingPathComponent("MacCleanerExecTests-\(UUID().uuidString)", isDirectory: true)
        fakeHome = root.appendingPathComponent("Home", isDirectory: true)
        fakeAppsDir = fakeHome.appendingPathComponent("Applications", isDirectory: true)
        historyURL = root.appendingPathComponent("history.json")
        try FileManager.default.createDirectory(at: fakeAppsDir, withIntermediateDirectories: true)
        defaultsSuite = "MacCleanerTests.\(UUID().uuidString)"
        defaults = try XCTUnwrap(UserDefaults(suiteName: defaultsSuite))
    }

    override func tearDownWithError() throws {
        if let defaultsSuite {
            defaults?.removePersistentDomain(forName: defaultsSuite)
        }
        if let root {
            try? FileManager.default.removeItem(at: root)
        }
    }

    func testExecutorRespectsRetentionCutoffAndPreservesContainerFolder() throws {
        let now = Date()
        let oldDate = now.addingTimeInterval(-45 * 86_400)
        let freshDate = now.addingTimeInterval(-1 * 86_400)

        let mediaDir = fakeHome.appendingPathComponent("Downloads/Telegram Desktop", isDirectory: true)
        let oldFile = mediaDir.appendingPathComponent("old-video.mp4")
        let freshFile = mediaDir.appendingPathComponent("fresh-photo.jpg")
        try FileManager.default.createDirectory(at: mediaDir, withIntermediateDirectories: true)
        try Data(repeating: 1, count: 8_192).write(to: oldFile)
        try Data(repeating: 2, count: 8_192).write(to: freshFile)
        try FileManager.default.setAttributes([.modificationDate: oldDate], ofItemAtPath: oldFile.path)
        try FileManager.default.setAttributes([.modificationDate: freshDate], ofItemAtPath: freshFile.path)

        let executor = MacCleanerExecutor(
            homeDirectory: fakeHome,
            deleteAction: { url, _ in try FileManager.default.removeItem(at: url) }
        )

        let target = MacCleanerExecutionTarget(
            title: "Telegram Desktop",
            url: mediaDir,
            expectedBytes: 8_192,
            cleanContentsOnly: true,
            olderThanDate: now.addingTimeInterval(-30 * 86_400)
        )
        let report = executor.execute(targets: [target], mode: .moveToTrash)

        XCTAssertEqual(report.cleanedItemsCount, 1)
        XCTAssertTrue(report.failures.isEmpty)
        XCTAssertTrue(FileManager.default.fileExists(atPath: mediaDir.path), "Container directory must remain")
        XCTAssertFalse(FileManager.default.fileExists(atPath: oldFile.path), "Old file must be deleted")
        XCTAssertTrue(FileManager.default.fileExists(atPath: freshFile.path), "Recent file must be preserved")
    }

    func testExecutorBlocksProtectedPathWithoutCallingDeleteAction() {
        final class RecordedURLs: @unchecked Sendable {
            var values: [URL] = []
        }
        let recorded = RecordedURLs()
        let executor = MacCleanerExecutor(
            homeDirectory: fakeHome,
            deleteAction: { url, _ in recorded.values.append(url) }
        )
        let sshTarget = MacCleanerExecutionTarget(
            title: "SSH Keys",
            url: fakeHome.appendingPathComponent(".ssh/id_rsa"),
            expectedBytes: 4_096
        )
        let report = executor.execute(targets: [sshTarget], mode: .permanent)

        XCTAssertEqual(report.cleanedItemsCount, 0)
        XCTAssertEqual(report.failures.count, 1)
        XCTAssertTrue(recorded.values.isEmpty)
    }

    @MainActor
    func testStoreScanPreselectsOnlySafeItemsAndPersistsCleanupHistory() async throws {
        let safeCache = fakeHome.appendingPathComponent("Library/Caches/com.example.Safe/blob.bin")
        try FileManager.default.createDirectory(at: safeCache.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(repeating: 0x33, count: 16_384).write(to: safeCache)

        let installer = fakeHome.appendingPathComponent("Downloads/BigApp.dmg")
        try FileManager.default.createDirectory(at: installer.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(repeating: 0x44, count: 32_768).write(to: installer)

        let prefs = MacCleanerPreferences(defaults: defaults)
        prefs.largeFileMinMB = 500

        let store = MacCleanerStore(
            preferences: prefs,
            homeDirectory: fakeHome,
            userApplicationsDirectories: [fakeAppsDir],
            installedLookupDirectories: [fakeAppsDir],
            historyURL: historyURL,
            deleteAction: { url, _ in try FileManager.default.removeItem(at: url) },
            diskOverviewProvider: { MacCleanerDiskOverview(totalBytes: 500_000_000_000, availableBytes: 200_000_000_000, importantAvailableBytes: 210_000_000_000) }
        )

        store.startFullScan()
        await store.waitForOperations()

        XCTAssertNotNil(store.lastScanDate)
        let safeItem = try XCTUnwrap(store.items.first { $0.title == "com.example.Safe" })
        let reviewItem = try XCTUnwrap(store.items.first { $0.title == "BigApp.dmg" })
        XCTAssertTrue(store.selectedItemIDs.contains(safeItem.id))
        XCTAssertFalse(store.selectedItemIDs.contains(reviewItem.id), "Review items must not be auto-selected")

        store.cleanSelectedItems(mode: .permanent)
        await store.waitForOperations()

        XCTAssertFalse(FileManager.default.fileExists(atPath: safeCache.path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: installer.path))
        XCTAssertEqual(store.lastCleanReport?.cleanedItemsCount, 1)
        XCTAssertEqual(store.history.count, 1)

        // History persistence is tracked by waitForOperations() — no sleep needed.
        let reloaded = MacCleanerHistoryPersistence.load(from: historyURL)
        XCTAssertEqual(reloaded.count, 1)
        XCTAssertEqual(reloaded.first?.itemCount, 1)
    }

    @MainActor
    func testStoreUninstallResetAndFullRemoval() async throws {
        let appURL = fakeAppsDir.appendingPathComponent("TestUtility.app", isDirectory: true)
        let contents = appURL.appendingPathComponent("Contents", isDirectory: true)
        let macOS = contents.appendingPathComponent("MacOS", isDirectory: true)
        try FileManager.default.createDirectory(at: macOS, withIntermediateDirectories: true)
        let plist = try PropertyListSerialization.data(
            fromPropertyList: [
                "CFBundleName": "TestUtility",
                "CFBundleIdentifier": "com.test.Utility",
                "CFBundleShortVersionString": "1.0",
            ],
            format: .xml,
            options: 0
        )
        try plist.write(to: contents.appendingPathComponent("Info.plist"))
        try Data(repeating: 0x11, count: 8_192).write(to: macOS.appendingPathComponent("TestUtility"))

        let supportFile = fakeHome.appendingPathComponent("Library/Application Support/TestUtility/config.json")
        try FileManager.default.createDirectory(at: supportFile.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(repeating: 0x22, count: 4_096).write(to: supportFile)

        let store = MacCleanerStore(
            preferences: MacCleanerPreferences(defaults: defaults),
            homeDirectory: fakeHome,
            userApplicationsDirectories: [fakeAppsDir],
            installedLookupDirectories: [fakeAppsDir],
            historyURL: historyURL,
            deleteAction: { url, _ in try FileManager.default.removeItem(at: url) }
        )

        store.startFullScan()
        await store.waitForOperations()
        let app = try XCTUnwrap(store.apps.first { $0.name == "TestUtility" })
        let associatedIDs = Set(app.associatedFiles.map(\.id))
        XCTAssertEqual(associatedIDs.count, 1)

        // Reset app data only (keep .app bundle).
        store.uninstallApplication(app, includeBundle: false, selectedAssociatedIDs: associatedIDs, mode: .permanent)
        await store.waitForOperations()

        XCTAssertTrue(FileManager.default.fileExists(atPath: appURL.path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: supportFile.path))
        XCTAssertEqual(store.apps.first?.associatedFiles.count, 0)

        // Now uninstall the bundle completely.
        let updatedApp = try XCTUnwrap(store.apps.first)
        store.uninstallApplication(updatedApp, includeBundle: true, selectedAssociatedIDs: [], mode: .permanent)
        await store.waitForOperations()

        XCTAssertFalse(FileManager.default.fileExists(atPath: appURL.path))
        XCTAssertTrue(store.apps.isEmpty)
    }

    @MainActor
    func testStoreCleanApplicationCachesPreservesBundleAndPreferences() async throws {
        let appURL = fakeAppsDir.appendingPathComponent("CacheHeavy.app", isDirectory: true)
        let contents = appURL.appendingPathComponent("Contents", isDirectory: true)
        let macOS = contents.appendingPathComponent("MacOS", isDirectory: true)
        try FileManager.default.createDirectory(at: macOS, withIntermediateDirectories: true)
        let plist = try PropertyListSerialization.data(
            fromPropertyList: [
                "CFBundleName": "CacheHeavy",
                "CFBundleIdentifier": "com.test.CacheHeavy",
            ],
            format: .xml,
            options: 0
        )
        try plist.write(to: contents.appendingPathComponent("Info.plist"))
        try Data(repeating: 0x01, count: 4_096).write(to: macOS.appendingPathComponent("CacheHeavy"))

        let cacheFile = fakeHome.appendingPathComponent("Library/Caches/com.test.CacheHeavy/blob.bin")
        let prefFile = fakeHome.appendingPathComponent("Library/Preferences/com.test.CacheHeavy.plist")
        try FileManager.default.createDirectory(at: cacheFile.deletingLastPathComponent(), withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: prefFile.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(repeating: 0x02, count: 8_192).write(to: cacheFile)
        try Data(repeating: 0x03, count: 1_024).write(to: prefFile)

        let store = MacCleanerStore(
            preferences: MacCleanerPreferences(defaults: defaults),
            homeDirectory: fakeHome,
            systemLibraryDirectory: root.appendingPathComponent("EmptySysLib"),
            userApplicationsDirectories: [fakeAppsDir],
            installedLookupDirectories: [fakeAppsDir],
            historyURL: historyURL,
            deleteAction: { url, _ in try FileManager.default.removeItem(at: url) }
        )

        store.scanApplicationsOnly()
        await store.waitForOperations()

        let app = try XCTUnwrap(store.apps.first { $0.name == "CacheHeavy" })
        XCTAssertEqual(app.cacheFiles.count, 1)

        store.cleanApplicationCaches(app, mode: .permanent)
        await store.waitForOperations()

        XCTAssertFalse(FileManager.default.fileExists(atPath: cacheFile.path), "Cache should be deleted")
        XCTAssertTrue(FileManager.default.fileExists(atPath: prefFile.path), "Preferences must remain intact")
        XCTAssertTrue(FileManager.default.fileExists(atPath: appURL.path), "App bundle must remain intact")
    }

    @MainActor
    func testToggleSectionAndCategorySelection() async throws {
        let cache = fakeHome.appendingPathComponent("Library/Caches/com.example.App/blob.bin")
        let log = fakeHome.appendingPathComponent("Library/Logs/example.log")
        try FileManager.default.createDirectory(at: cache.deletingLastPathComponent(), withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: log.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(repeating: 0x10, count: 4_096).write(to: cache)
        try Data(repeating: 0x20, count: 4_096).write(to: log)

        let store = MacCleanerStore(
            preferences: MacCleanerPreferences(defaults: defaults),
            homeDirectory: fakeHome,
            systemLibraryDirectory: root.appendingPathComponent("EmptySysLib"),
            userApplicationsDirectories: [fakeAppsDir],
            installedLookupDirectories: [fakeAppsDir],
            historyURL: historyURL
        )

        store.startFullScan()
        await store.waitForOperations()

        XCTAssertGreaterThan(store.selectedBytes(inCategory: .userCaches), 0)
        XCTAssertGreaterThan(store.selectedBytes(inCategory: .systemLogs), 0)

        // Toggle off just User Caches while keeping System Logs selected.
        store.toggleCategorySelection(.userCaches)
        XCTAssertEqual(store.selectedBytes(inCategory: .userCaches), 0)
        XCTAssertGreaterThan(store.selectedBytes(inCategory: .systemLogs), 0)

        // Toggle off the entire System Junk section.
        store.toggleSectionSelection(.systemJunk)
        XCTAssertEqual(store.selectedBytes(for: .systemJunk), 0)

        // Toggle the section back on — safe items return.
        store.toggleSectionSelection(.systemJunk)
        XCTAssertGreaterThan(store.selectedBytes(inCategory: .userCaches), 0)
        XCTAssertGreaterThan(store.selectedBytes(inCategory: .systemLogs), 0)
    }

    @MainActor
    func testCleanupTriggersAutomaticRescanAndRefreshesDiskOverview() async throws {
        final class DiskCounter: @unchecked Sendable {
            var reads = 0
        }
        let counter = DiskCounter()

        let safeCache = fakeHome.appendingPathComponent("Library/Caches/com.example.RescanTest/data.bin")
        try FileManager.default.createDirectory(at: safeCache.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(repeating: 0x77, count: 16_384).write(to: safeCache)

        let store = MacCleanerStore(
            preferences: MacCleanerPreferences(defaults: defaults),
            homeDirectory: fakeHome,
            systemLibraryDirectory: root.appendingPathComponent("EmptySysLib"),
            userApplicationsDirectories: [fakeAppsDir],
            installedLookupDirectories: [fakeAppsDir],
            historyURL: historyURL,
            deleteAction: { url, _ in try FileManager.default.removeItem(at: url) },
            diskOverviewProvider: {
                counter.reads += 1
                let extraFree = UInt64(counter.reads) * 1_000_000_000
                return MacCleanerDiskOverview(
                    totalBytes: 500_000_000_000,
                    availableBytes: 100_000_000_000 + extraFree,
                    importantAvailableBytes: 110_000_000_000 + extraFree
                )
            }
        )

        store.startFullScan()
        await store.waitForOperations()
        let beforeCleanDate = try XCTUnwrap(store.lastScanDate)
        let beforeAvailable = try XCTUnwrap(store.diskOverview?.availableBytes)

        store.cleanSelectedItems(mode: .permanent)
        await store.waitForOperations()

        XCTAssertFalse(store.isCleaning)
        XCTAssertFalse(store.isPostCleanRescanning)
        XCTAssertNotNil(store.lastCleanReport, "Auto-rescan must preserve the cleanup summary banner")
        XCTAssertGreaterThan(try XCTUnwrap(store.diskOverview?.availableBytes), beforeAvailable, "Disk overview must refresh after cleanup + rescan")
        XCTAssertGreaterThanOrEqual(try XCTUnwrap(store.lastScanDate), beforeCleanDate)
        XCTAssertFalse(store.items.contains { $0.title == "com.example.RescanTest" })
    }

    func testExecutorTrashCleaningUsesPermanentModeDeletesSymlinkLeafAndSkipsHidden() throws {
        final class RecordedModes: @unchecked Sendable {
            var calls: [(path: String, mode: MacCleanerDeletionMode)] = []
        }
        let recorded = RecordedModes()

        let trashDir = fakeHome.appendingPathComponent(".Trash", isDirectory: true)
        let documentsDir = fakeHome.appendingPathComponent("Documents", isDirectory: true)
        try FileManager.default.createDirectory(at: trashDir, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: documentsDir, withIntermediateDirectories: true)

        let realDoc = documentsDir.appendingPathComponent("keep.txt")
        try Data("important".utf8).write(to: realDoc)

        let trashedFile = trashDir.appendingPathComponent("junk.bin")
        let hiddenFile = trashDir.appendingPathComponent(".DS_Store")
        let trashedSymlink = trashDir.appendingPathComponent("link-to-doc")
        try Data(repeating: 0x09, count: 4_096).write(to: trashedFile)
        try Data(repeating: 0x01, count: 128).write(to: hiddenFile)
        try FileManager.default.createSymbolicLink(at: trashedSymlink, withDestinationURL: realDoc)

        let executor = MacCleanerExecutor(
            homeDirectory: fakeHome,
            deleteAction: { url, mode in
                recorded.calls.append((url.path, mode))
                try FileManager.default.removeItem(at: url)
            }
        )
        let target = MacCleanerExecutionTarget(
            title: "Корзина",
            url: trashDir,
            expectedBytes: 4_096,
            cleanContentsOnly: true,
            isTrashContainer: true
        )
        let report = executor.execute(targets: [target], mode: .moveToTrash)

        XCTAssertEqual(report.cleanedItemsCount, 1)
        XCTAssertTrue(report.failures.isEmpty)
        XCTAssertTrue(recorded.calls.allSatisfy { $0.mode == .permanent })
        XCTAssertFalse(FileManager.default.fileExists(atPath: trashedFile.path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: trashedSymlink.path), "Symlink in Trash should be removed")
        XCTAssertTrue(FileManager.default.fileExists(atPath: realDoc.path), "Symlink target outside Trash must stay untouched")
        XCTAssertTrue(FileManager.default.fileExists(atPath: hiddenFile.path), "Hidden files in Trash must be skipped")
    }

    @MainActor
    func testStoreBlocksRunningAppUninstallAndSuppressesRescanAfterStop() async throws {
        let appURL = fakeAppsDir.appendingPathComponent("ActiveApp.app", isDirectory: true)
        let contents = appURL.appendingPathComponent("Contents", isDirectory: true)
        let macOS = contents.appendingPathComponent("MacOS", isDirectory: true)
        try FileManager.default.createDirectory(at: macOS, withIntermediateDirectories: true)
        let plist = try PropertyListSerialization.data(
            fromPropertyList: ["CFBundleName": "ActiveApp", "CFBundleIdentifier": "com.test.ActiveApp"],
            format: .xml, options: 0
        )
        try plist.write(to: contents.appendingPathComponent("Info.plist"))
        try Data(repeating: 0x11, count: 4_096).write(to: macOS.appendingPathComponent("ActiveApp"))

        let runningStore = MacCleanerStore(
            preferences: MacCleanerPreferences(defaults: defaults),
            homeDirectory: fakeHome,
            systemLibraryDirectory: root.appendingPathComponent("EmptySysLib"),
            userApplicationsDirectories: [fakeAppsDir],
            installedLookupDirectories: [fakeAppsDir],
            historyURL: historyURL,
            deleteAction: { url, _ in try FileManager.default.removeItem(at: url) },
            runningAppCheck: { _ in true }
        )
        runningStore.scanApplicationsOnly()
        await runningStore.waitForOperations()
        let activeApp = try XCTUnwrap(runningStore.apps.first)

        runningStore.uninstallApplication(activeApp, includeBundle: true, selectedAssociatedIDs: [], mode: .permanent)
        await runningStore.waitForOperations()
        XCTAssertTrue(FileManager.default.fileExists(atPath: appURL.path), "Running app must never be deleted")
        XCTAssertEqual(runningStore.lastCleanReport?.failures.count, 1)

        // Verify stop() prevents post-clean automatic rescan and preserves manual unchecked safe selections otherwise.
        let cacheA = fakeHome.appendingPathComponent("Library/Caches/com.example.KeepUnchecked/a.bin")
        let cacheB = fakeHome.appendingPathComponent("Library/Caches/com.example.CleanMe/b.bin")
        try FileManager.default.createDirectory(at: cacheA.deletingLastPathComponent(), withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: cacheB.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(repeating: 0xAA, count: 8_192).write(to: cacheA)
        try Data(repeating: 0xBB, count: 8_192).write(to: cacheB)

        let store = MacCleanerStore(
            preferences: MacCleanerPreferences(defaults: defaults),
            homeDirectory: fakeHome,
            systemLibraryDirectory: root.appendingPathComponent("EmptySysLib"),
            userApplicationsDirectories: [fakeAppsDir],
            installedLookupDirectories: [fakeAppsDir],
            historyURL: historyURL,
            deleteAction: { url, _ in try FileManager.default.removeItem(at: url) }
        )
        store.startFullScan()
        await store.waitForOperations()

        let keepItem = try XCTUnwrap(store.items.first { $0.title == "com.example.KeepUnchecked" })
        store.toggleSelection(keepItem.id)
        XCTAssertFalse(store.selectedItemIDs.contains(keepItem.id))

        store.cleanSelectedItems(mode: .permanent)
        await store.waitForOperations()
        XCTAssertFalse(store.selectedItemIDs.contains(keepItem.id), "Manually unchecked safe item must stay unchecked after post-clean rescan")

        // Now trigger cleanup and call stop() immediately — post-clean rescan must NOT start.
        let cacheC = fakeHome.appendingPathComponent("Library/Caches/com.example.StopTest/c.bin")
        try FileManager.default.createDirectory(at: cacheC.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(repeating: 0xCC, count: 8_192).write(to: cacheC)
        store.startFullScan()
        await store.waitForOperations()
        let stopItem = try XCTUnwrap(store.items.first { $0.title == "com.example.StopTest" })
        store.selectedItemIDs = [stopItem.id]

        store.cleanSelectedItems(mode: .permanent)
        store.stop()
        await store.waitForOperations()
        XCTAssertNil(store.scanTask, "stop() must prevent post-clean rescan from starting")
        XCTAssertFalse(store.isScanning)
        XCTAssertFalse(store.isPostCleanRescanning)
    }
}
