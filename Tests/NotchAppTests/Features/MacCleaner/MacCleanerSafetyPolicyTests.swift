import Foundation
import XCTest
@testable import NotchApp

final class MacCleanerSafetyPolicyTests: XCTestCase {
    private var tempRoot: URL!

    override func setUpWithError() throws {
        tempRoot = FileManager.default.temporaryDirectory
            .appendingPathComponent("MacCleanerSafetyTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempRoot, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        if let tempRoot {
            try? FileManager.default.removeItem(at: tempRoot)
        }
    }

    func testBlocksSystemAndUserRootPaths() {
        let blockedPaths = [
            "/",
            "/System/Library/Caches",
            "/usr/local/bin",
            "/Library/Caches",
            "/Applications",
            tempRoot.path,
            tempRoot.appendingPathComponent("Desktop").path,
            tempRoot.appendingPathComponent("Documents").path,
            tempRoot.appendingPathComponent("Downloads").path,
            tempRoot.appendingPathComponent("Library").path,
            tempRoot.appendingPathComponent("Library/Caches").path,
            tempRoot.appendingPathComponent("Library/Keychains/login.keychain-db").path,
            tempRoot.appendingPathComponent("Library/Mail/V10").path,
            tempRoot.appendingPathComponent("Library/Application Support/MobileSync/Backup").path,
            tempRoot.appendingPathComponent("Library/Application Support/NooL App/history.json").path,
            tempRoot.appendingPathComponent("Library/Caches/com.nailuyltyev.NotchApp").path,
            tempRoot.appendingPathComponent("Library/Preferences/com.nailuyltyev.NotchApp.plist").path,
            tempRoot.appendingPathComponent("Library/Saved Application State/com.nailuyltyev.NotchApp.savedState").path,
            tempRoot.appendingPathComponent(".ssh/id_ed25519").path,
            tempRoot.appendingPathComponent(".aws/credentials").path,
            tempRoot.appendingPathComponent(".kube/config").path,
        ]

        for path in blockedPaths {
            let decision = MacCleanerSafetyPolicy.validateDeletion(
                url: URL(fileURLWithPath: path),
                homeDirectory: tempRoot
            )
            XCTAssertFalse(decision.isAllowed, "Expected path to be blocked: \(path)")
        }
    }

    func testAllowsSafeHomeSubpathsAndRespectsCustomExclusions() throws {
        let cacheDir = tempRoot.appendingPathComponent("Library/Caches/com.example.App", isDirectory: true)
        try FileManager.default.createDirectory(at: cacheDir, withIntermediateDirectories: true)
        let nestedFile = cacheDir.appendingPathComponent("chunk.bin")
        try Data(repeating: 0xAA, count: 64).write(to: nestedFile)

        XCTAssertTrue(
            MacCleanerSafetyPolicy.validateDeletion(url: cacheDir, homeDirectory: tempRoot).isAllowed
        )
        XCTAssertFalse(
            MacCleanerSafetyPolicy.validateDeletion(
                url: nestedFile,
                homeDirectory: tempRoot,
                customExclusions: [cacheDir.path]
            ).isAllowed
        )
    }

    func testBlocksSymlinkInsideAllowedCacheDirectory() throws {
        let cacheRoot = tempRoot.appendingPathComponent("Library/Caches", isDirectory: true)
        let documents = tempRoot.appendingPathComponent("Documents", isDirectory: true)
        try FileManager.default.createDirectory(at: cacheRoot, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: documents, withIntermediateDirectories: true)

        let symlink = cacheRoot.appendingPathComponent("com.example.Symlink")
        try FileManager.default.createSymbolicLink(at: symlink, withDestinationURL: documents)

        let decision = MacCleanerSafetyPolicy.validateDeletion(url: symlink, homeDirectory: tempRoot)
        XCTAssertFalse(decision.isAllowed)

        // Intermediate symlink pointing to Documents must also block nested children.
        let nestedInsideSymlink = symlink.appendingPathComponent("secret.txt")
        try Data("secret".utf8).write(to: documents.appendingPathComponent("secret.txt"))
        XCTAssertFalse(
            MacCleanerSafetyPolicy.validateDeletion(url: nestedInsideSymlink, homeDirectory: tempRoot).isAllowed,
            "Intermediate symlink must be rejected"
        )

        // Leaf symlink is allowed only when explicitly requested (e.g. emptying ~/.Trash).
        XCTAssertTrue(
            MacCleanerSafetyPolicy.validateDeletion(
                url: symlink,
                homeDirectory: tempRoot,
                allowSymlinkLeaf: true
            ).isAllowed
        )
    }

    func testApplicationsBundleDeletionRequiresExplicitFlagAndRejectsUtilities() {
        let appURL = URL(fileURLWithPath: "/Applications/SampleTest.app")
        XCTAssertFalse(
            MacCleanerSafetyPolicy.validateDeletion(
                url: appURL,
                homeDirectory: tempRoot,
                allowApplicationsBundle: false
            ).isAllowed
        )
        XCTAssertTrue(
            MacCleanerSafetyPolicy.validateDeletion(
                url: appURL,
                homeDirectory: tempRoot,
                allowApplicationsBundle: true
            ).isAllowed
        )

        let utilityApp = URL(fileURLWithPath: "/Applications/Utilities/Terminal.app")
        XCTAssertFalse(
            MacCleanerSafetyPolicy.validateDeletion(
                url: utilityApp,
                homeDirectory: tempRoot,
                allowApplicationsBundle: true
            ).isAllowed
        )
    }

    func testProtectedBundleAndCacheNames() {
        XCTAssertTrue(MacCleanerSafetyPolicy.isProtectedBundleID("com.apple.Safari"))
        XCTAssertTrue(MacCleanerSafetyPolicy.isProtectedBundleID("com.nailuyltyev.NotchApp"))
        XCTAssertTrue(MacCleanerSafetyPolicy.isProtectedBundleID("com.nailuyltyev.NotchApp.NoolQuotaWidget"))
        XCTAssertFalse(MacCleanerSafetyPolicy.isProtectedBundleID("com.example.ThirdParty"))

        XCTAssertTrue(MacCleanerSafetyPolicy.isProtectedCacheName("CloudKit"))
        XCTAssertTrue(MacCleanerSafetyPolicy.isProtectedCacheName("com.apple.bird"))
        XCTAssertTrue(MacCleanerSafetyPolicy.isProtectedCacheName("com.nailuyltyev.NotchApp"))
        XCTAssertFalse(MacCleanerSafetyPolicy.isProtectedCacheName("com.example.SomeCache"))
    }
}
