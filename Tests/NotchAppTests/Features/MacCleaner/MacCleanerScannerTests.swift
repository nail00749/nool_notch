import Foundation
import XCTest
@testable import NotchApp

final class MacCleanerScannerTests: XCTestCase {
    private var fakeHome: URL!
    private var fakeAppsDir: URL!

    override func setUpWithError() throws {
        let base = FileManager.default.temporaryDirectory
            .appendingPathComponent("MacCleanerScannerTests-\(UUID().uuidString)", isDirectory: true)
        fakeHome = base.appendingPathComponent("Home", isDirectory: true)
        fakeAppsDir = fakeHome.appendingPathComponent("Applications", isDirectory: true)
        try FileManager.default.createDirectory(at: fakeHome, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: fakeAppsDir, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        if let root = fakeHome?.deletingLastPathComponent() {
            try? FileManager.default.removeItem(at: root)
        }
    }

    func testJunkScannerFindsCachesDevToolsBrowsersAndAppliesMessengerRetention() throws {
        let now = Date()
        let oldDate = now.addingTimeInterval(-60 * 86_400)
        let recentDate = now.addingTimeInterval(-2 * 86_400)

        try writeFile("Library/Caches/com.example.Widget/data.bin", bytes: 8_192)
        try writeFile("Library/Caches/com.apple.bird/protected.bin", bytes: 8_192)
        try writeFile("Library/Logs/app.log", bytes: 4_096)
        try writeFile("Library/Saved Application State/com.example.Widget.savedState/window.data", bytes: 4_096)
        try writeFile("Library/Developer/Xcode/DerivedData/Demo-xyz/build.o", bytes: 16_384)
        try writeFile("Library/Caches/Homebrew/bottle.tar.gz", bytes: 12_288)
        try writeFile("Library/Caches/Google/Chrome/Default/cache_0", bytes: 10_240)
        try writeFile("Downloads/SetupTool.dmg", bytes: 20_480)
        try writeFile(
            "Library/Group Containers/6N38VWS5BX.ru.keepcoder.Telegram/stable/account-42/postbox/media/old.jpg",
            bytes: 10_240,
            modifiedAt: oldDate
        )
        try writeFile(
            "Library/Group Containers/6N38VWS5BX.ru.keepcoder.Telegram/stable/account-42/postbox/media/fresh.jpg",
            bytes: 32_768,
            modifiedAt: recentDate
        )

        let scanner = MacCleanerJunkScanner(
            homeDirectory: fakeHome,
            messengerRetention: .days30,
            now: now
        )
        let output = try scanner.scan()

        XCTAssertTrue(output.items.contains { $0.category == .userCaches && $0.title == "com.example.Widget" })
        XCTAssertFalse(output.items.contains { $0.title == "com.apple.bird" }, "Protected Apple caches must be skipped")
        XCTAssertTrue(output.items.contains { $0.category == .systemLogs && $0.title == "app.log" })
        XCTAssertTrue(output.items.contains { $0.category == .savedAppStates && $0.title == "com.example.Widget" })
        XCTAssertTrue(output.items.contains { $0.category == .developerXcode && $0.title.contains("Demo-xyz") })
        XCTAssertTrue(output.items.contains { $0.category == .developerPackages && $0.title == "Homebrew Cache" })
        XCTAssertTrue(output.items.contains { $0.category == .browserCaches && $0.title == "Google Chrome — кэш" })
        XCTAssertTrue(output.items.contains { $0.category == .installers && $0.title == "SetupTool.dmg" && $0.safety == .review })

        let telegramItem = try XCTUnwrap(output.items.first { $0.category == .messengerMedia && $0.title.contains("Telegram") })
        XCTAssertEqual(telegramItem.fileCount, 1, "Only media older than 30 days should be counted")
        XCTAssertNotNil(telegramItem.olderThanDate)
    }

    func testLargeFileScannerAppliesSizeAgeTypeAndSkipsVcsAndPackages() throws {
        let now = Date()
        let oldDate = now.addingTimeInterval(-120 * 86_400)
        let recentDate = now.addingTimeInterval(-5 * 86_400)

        try writeFile("Downloads/OldMovie.mp4", bytes: 40_000, modifiedAt: oldDate)
        try writeFile("Downloads/RecentBackup.zip", bytes: 40_000, modifiedAt: recentDate)
        try writeFile("Downloads/Tiny.txt", bytes: 2_000, modifiedAt: oldDate)
        try writeFile("Documents/repo/.git/objects/pack.bin", bytes: 80_000, modifiedAt: oldDate)
        try writeFile("Downloads/Ignored.app/Contents/MacOS/binary", bytes: 80_000, modifiedAt: oldDate)

        let scanner = MacCleanerLargeFileScanner(
            homeDirectory: fakeHome,
            minBytes: 16_000,
            minAgeDays: 30,
            now: now
        )
        let items = try scanner.scan()

        XCTAssertEqual(items.map(\.title), ["OldMovie.mp4"])
        XCTAssertEqual(items.first?.largeFileKind, .video)
        XCTAssertEqual(items.first?.safety, .review)
    }

    func testAppScannerFindsInstalledAppAssociatedFilesAndOrphanedLeftovers() throws {
        let fakeSysLib = fakeHome.deletingLastPathComponent().appendingPathComponent("SystemLibrary", isDirectory: true)
        try FileManager.default.createDirectory(at: fakeSysLib, withIntermediateDirectories: true)

        try createFakeApp(named: "PixelEditor", bundleID: "com.pixel.Editor", version: "2.1.0", binaryBytes: 16_384)
        try writeFile("Library/Application Support/PixelEditor/presets.db", bytes: 8_192)
        try writeFile("Library/Caches/com.pixel.Editor/thumbs.cache", bytes: 4_096)
        try writeFile("Library/Preferences/com.pixel.Editor.plist", bytes: 2_048)
        try writeFile("Library/Preferences/ByHost/com.pixel.Editor.ABC123.plist", bytes: 1_024)
        try writeFile("Library/Group Containers/ABCD123456.com.pixel.Editor/shared.db", bytes: 6_144)
        try writeFile("Library/LaunchAgents/com.pixel.Editor.updater.plist", bytes: 512)
        try writeFile("Library/Logs/DiagnosticReports/PixelEditor-2026-01-01.ips", bytes: 2_048)

        let sysHelper = fakeSysLib.appendingPathComponent("LaunchDaemons/com.pixel.Editor.daemon.plist")
        try FileManager.default.createDirectory(at: sysHelper.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(repeating: 0x10, count: 512).write(to: sysHelper)

        // Helper belonging to installed app should NOT be flagged as orphan.
        try writeFile("Library/Application Support/com.pixel.Editor.Helper/state.bin", bytes: 8_192)
        // Leftovers from uninstalled third-party app SHOULD be grouped into one orphan group.
        try writeFile("Library/Application Support/com.ghost.RemovedTool/orphan.bin", bytes: 12_288)
        try writeFile("Library/Group Containers/99ZZYYXX11.com.ghost.RemovedTool/data.bin", bytes: 8_192)
        // Apple folder should NEVER be flagged.
        try writeFile("Library/Application Support/com.apple.InternalTool/data.bin", bytes: 12_288)

        let scanner = MacCleanerAppScanner(
            homeDirectory: fakeHome,
            systemLibraryDirectory: fakeSysLib,
            userApplicationsDirectories: [fakeAppsDir],
            installedLookupDirectories: [fakeAppsDir]
        )
        let output = try scanner.scan()

        XCTAssertEqual(output.apps.count, 1)
        let app = try XCTUnwrap(output.apps.first)
        XCTAssertEqual(app.name, "PixelEditor")
        XCTAssertEqual(app.bundleIdentifier, "com.pixel.Editor")
        XCTAssertEqual(app.version, "2.1.0")
        XCTAssertTrue(app.associatedFiles.contains { $0.category == .caches && $0.url.lastPathComponent == "com.pixel.Editor" })
        XCTAssertTrue(app.associatedFiles.contains { $0.category == .preferences && $0.url.lastPathComponent == "com.pixel.Editor.ABC123.plist" })
        XCTAssertTrue(app.associatedFiles.contains { $0.category == .appData && $0.url.lastPathComponent == "ABCD123456.com.pixel.Editor" })
        XCTAssertTrue(app.associatedFiles.contains { $0.category == .backgroundItems && $0.url.lastPathComponent == "com.pixel.Editor.updater.plist" })
        XCTAssertTrue(app.associatedFiles.contains { $0.category == .logsAndState && $0.url.lastPathComponent == "PixelEditor-2026-01-01.ips" })
        XCTAssertTrue(app.associatedFiles.contains { $0.category == .systemShared && $0.isSystemProtected })

        XCTAssertEqual(output.orphanGroups.count, 1)
        XCTAssertEqual(output.orphanGroups.first?.title, "com.ghost.RemovedTool")
        XCTAssertEqual(output.orphanGroups.first?.items.count, 2)
    }

    func testRelatedFinderResolvesVendorSubfoldersAndExtraKeywordSearch() throws {
        try writeFile("Library/Application Support/Google/Chrome/Default/History", bytes: 8_192)
        try writeFile("Library/Application Support/Google/Drive/sync.db", bytes: 8_192)
        try writeFile("Library/Application Support/CustomVendorCache/extra.bin", bytes: 4_096)

        let identity = MacCleanerAppIdentity(
            displayName: "Google Chrome",
            bundleFileName: "Google Chrome",
            bundleID: "com.google.Chrome",
            executableName: "Google Chrome",
            version: "130.0",
            isAppStore: false
        )
        let finder = MacCleanerAppRelatedFinder(
            homeDirectory: fakeHome,
            systemLibraryDirectory: fakeHome.appendingPathComponent("NoSysLib")
        )
        let related = try finder.findRelatedFiles(for: identity)
        XCTAssertTrue(related.contains { $0.url.path.hasSuffix("Google/Chrome") })
        XCTAssertFalse(related.contains { $0.url.path.hasSuffix("Google/Drive") }, "Unrelated sibling vendor app must not match")

        let extra = try finder.searchExtraMatches(
            query: "customvendor",
            excludingPaths: Set(related.map(\.id))
        )
        XCTAssertEqual(extra.count, 1)
        XCTAssertTrue(extra.first?.isExtraMatch == true)

        // Searching by a vendor container name ("google") must return children, NEVER the whole Google folder.
        let googleExtra = try finder.searchExtraMatches(query: "google", excludingPaths: [])
        XCTAssertFalse(googleExtra.contains { $0.url.lastPathComponent.lowercased() == "google" })
        XCTAssertTrue(googleExtra.contains { $0.url.path.hasSuffix("Google/Chrome") })
        XCTAssertTrue(googleExtra.contains { $0.url.path.hasSuffix("Google/Drive") })
    }

    func testRelatedFinderDoesNotClaimSiblingAppWithSharedBundleIDPrefix() throws {
        try createFakeApp(named: "IdeaUltimate", bundleID: "com.jetbrains.intellij", version: "2026.1", binaryBytes: 8_192)
        try createFakeApp(named: "IdeaCommunity", bundleID: "com.jetbrains.intellij.ce", version: "2026.1", binaryBytes: 8_192)
        try writeFile("Library/Preferences/com.jetbrains.intellij.plist", bytes: 1_024)
        try writeFile("Library/Preferences/com.jetbrains.intellij.ce.plist", bytes: 1_024)
        try writeFile("Library/Saved Application State/com.jetbrains.intellij.ce.savedState/data", bytes: 2_048)
        try writeFile("Library/Caches/com.jetbrains.intellij.ce/cache.bin", bytes: 4_096)

        let scanner = MacCleanerAppScanner(
            homeDirectory: fakeHome,
            systemLibraryDirectory: fakeHome.appendingPathComponent("NoSysLib"),
            userApplicationsDirectories: [fakeAppsDir],
            installedLookupDirectories: [fakeAppsDir]
        )
        let output = try scanner.scan()
        let ultimate = try XCTUnwrap(output.apps.first { $0.bundleIdentifier == "com.jetbrains.intellij" })
        let community = try XCTUnwrap(output.apps.first { $0.bundleIdentifier == "com.jetbrains.intellij.ce" })

        XCTAssertTrue(ultimate.associatedFiles.contains { $0.url.lastPathComponent == "com.jetbrains.intellij.plist" })
        XCTAssertFalse(
            ultimate.associatedFiles.contains { $0.url.lastPathComponent.contains(".ce") },
            "Shorter bundle ID must not claim files owned by installed sibling com.jetbrains.intellij.ce"
        )
        XCTAssertTrue(community.associatedFiles.contains { $0.url.lastPathComponent == "com.jetbrains.intellij.ce.plist" })
        XCTAssertTrue(community.associatedFiles.contains { $0.url.lastPathComponent == "com.jetbrains.intellij.ce" })
    }

    private func writeFile(_ relativePath: String, bytes: Int, modifiedAt: Date? = nil) throws {
        let url = fakeHome.appendingPathComponent(relativePath)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(repeating: 0x5A, count: bytes).write(to: url)
        if let modifiedAt {
            try FileManager.default.setAttributes([.modificationDate: modifiedAt], ofItemAtPath: url.path)
        }
    }

    private func createFakeApp(named name: String, bundleID: String, version: String, binaryBytes: Int) throws {
        let appURL = fakeAppsDir.appendingPathComponent("\(name).app", isDirectory: true)
        let contents = appURL.appendingPathComponent("Contents", isDirectory: true)
        let macOS = contents.appendingPathComponent("MacOS", isDirectory: true)
        try FileManager.default.createDirectory(at: macOS, withIntermediateDirectories: true)
        let info: [String: Any] = [
            "CFBundleName": name,
            "CFBundleIdentifier": bundleID,
            "CFBundleShortVersionString": version,
        ]
        let plistData = try PropertyListSerialization.data(fromPropertyList: info, format: .xml, options: 0)
        try plistData.write(to: contents.appendingPathComponent("Info.plist"))
        try Data(repeating: 0x42, count: binaryBytes).write(to: macOS.appendingPathComponent(name))
    }
}
