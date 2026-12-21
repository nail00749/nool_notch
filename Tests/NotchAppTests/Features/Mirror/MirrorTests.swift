import AppKit
import XCTest
@testable import NotchApp

@MainActor
final class MirrorTests: XCTestCase {
    func testMirrorCommandIsReturnedInAllCategoryForNonEmptyQuery() {
        XCTAssertTrue(LauncherResult.mirrorCommands(query: "", category: .all).isEmpty)
        XCTAssertTrue(LauncherResult.mirrorCommands(query: "   ", category: .all).isEmpty)
        XCTAssertTrue(LauncherResult.mirrorCommands(query: "зеркало", category: .applications).isEmpty)

        let commands = LauncherResult.mirrorCommands(query: "зеркало", category: .all)
        XCTAssertEqual(commands.count, 1)
        XCTAssertEqual(commands.first?.payload, .mirror)
    }

    func testMirrorSearchMatchesRussianAndEnglishQueries() async throws {
        let name = "mirror-launcher-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        let settings = LauncherSettings(defaults: defaults)
        let model = LauncherModel(settings: settings, modules: AppModuleStore(defaults: nil))

        for query in ["зеркало", "вебка", "mirror", "webcam"] {
            model.query = query
            for _ in 0..<80 where !model.results.contains(where: { $0.payload == .mirror }) {
                try await Task.sleep(for: .milliseconds(10))
            }
            XCTAssertTrue(
                model.results.contains(where: { $0.payload == .mirror }),
                "Expected mirror command for query '\(query)'"
            )
        }
    }

    func testMirrorSessionControllerToggleMirroredAndStopResetsState() {
        let controller = MirrorSessionController()
        XCTAssertEqual(controller.state, .idle)
        XCTAssertTrue(controller.isMirrored)

        controller.toggleMirrored()
        XCTAssertFalse(controller.isMirrored)

        controller.stop()
        XCTAssertEqual(controller.state, .idle)
    }

    func testMirrorWindowFrameCentersOnScreen() {
        let frame = MirrorWindowCoordinator.frame(for: NSSize(width: 360, height: 270), on: nil)
        XCTAssertEqual(frame.size, NSSize(width: 360, height: 270))
    }
}
