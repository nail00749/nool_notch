import AppKit
import Carbon
import XCTest
@testable import NotchApp

@MainActor
final class CleaningModeTests: XCTestCase {
    func testCoordinatorStartToggleAndStopLifecycle() {
        let blocker = FakeCleaningKeyboardBlocker(startMode: .systemWide)
        let coordinator = CleaningModeCoordinator(
            keyboardBlocker: blocker,
            screenProvider: { NSScreen.screens }
        )

        XCTAssertFalse(coordinator.isActive)
        XCTAssertEqual(coordinator.blockMode, .inactive)

        coordinator.toggle()
        XCTAssertTrue(coordinator.isActive)
        XCTAssertEqual(coordinator.blockMode, .systemWide)
        XCTAssertEqual(blocker.startCount, 1)

        coordinator.toggle()
        XCTAssertFalse(coordinator.isActive)
        XCTAssertEqual(coordinator.blockMode, .inactive)
        XCTAssertEqual(blocker.stopCount, 1)
    }

    func testEmergencyUnlockCallbackStopsCleaningMode() {
        let blocker = FakeCleaningKeyboardBlocker(startMode: .windowOnly)
        let coordinator = CleaningModeCoordinator(
            keyboardBlocker: blocker,
            screenProvider: { NSScreen.screens }
        )

        coordinator.start()
        XCTAssertTrue(coordinator.isActive)
        XCTAssertEqual(coordinator.blockMode, .windowOnly)

        blocker.triggerEmergencyUnlock()
        XCTAssertFalse(coordinator.isActive)
        XCTAssertEqual(coordinator.blockMode, .inactive)
        XCTAssertEqual(blocker.stopCount, 1)
    }

    func testCoordinatorDoesNotActivateWithoutScreens() {
        let blocker = FakeCleaningKeyboardBlocker(startMode: .systemWide)
        let coordinator = CleaningModeCoordinator(
            keyboardBlocker: blocker,
            screenProvider: { [] }
        )

        coordinator.start()
        XCTAssertFalse(coordinator.isActive)
        XCTAssertEqual(blocker.startCount, 0)
    }

    func testEmergencyUnlockKeyDetection() {
        XCTAssertTrue(
            SystemCleaningKeyboardBlocker.isEmergencyUnlockKey(
                keyCode: Int64(kVK_ANSI_L),
                flags: [.maskControl, .maskAlternate, .maskCommand]
            )
        )
        XCTAssertFalse(
            SystemCleaningKeyboardBlocker.isEmergencyUnlockKey(
                keyCode: Int64(kVK_ANSI_L),
                flags: [.maskCommand]
            )
        )
        XCTAssertFalse(
            SystemCleaningKeyboardBlocker.isEmergencyUnlockKey(
                keyCode: Int64(kVK_ANSI_L),
                flags: [.maskControl, .maskAlternate, .maskCommand, .maskShift]
            )
        )
        XCTAssertFalse(
            SystemCleaningKeyboardBlocker.isEmergencyUnlockKey(
                keyCode: Int64(kVK_Escape),
                flags: [.maskControl, .maskAlternate, .maskCommand]
            )
        )
    }

    func testBlockedCGEventMaskIncludesKeyboardAndTrackpadGestures() {
        let mask = SystemCleaningKeyboardBlocker.blockedCGEventMask
        XCTAssertNotEqual(mask & (CGEventMask(1) << CGEventMask(CGEventType.keyDown.rawValue)), 0)
        XCTAssertNotEqual(mask & (CGEventMask(1) << CGEventMask(CGEventType.scrollWheel.rawValue)), 0)
        XCTAssertNotEqual(mask & (CGEventMask(1) << 29), 0) // trackpad gesture / Spaces / Mission Control
        XCTAssertNotEqual(mask & (CGEventMask(1) << 31), 0) // swipe
        XCTAssertNotEqual(mask & (CGEventMask(1) << 34), 0) // Force Touch pressure
        // Left mouse events remain unblocked so the user can hold the lock button to unlock.
        XCTAssertEqual(mask & (CGEventMask(1) << CGEventMask(CGEventType.leftMouseDown.rawValue)), 0)
        XCTAssertEqual(mask & (CGEventMask(1) << CGEventMask(CGEventType.leftMouseUp.rawValue)), 0)
        XCTAssertEqual(mask & (CGEventMask(1) << CGEventMask(CGEventType.mouseMoved.rawValue)), 0)
    }

    func testLauncherCleaningModeCommandMatchesQuery() {
        let results = LauncherResult.cleaningModeCommands(query: "чистка", category: .all)
        XCTAssertEqual(results.count, 1)
        XCTAssertEqual(results.first?.payload, .cleaningMode)

        let empty = LauncherResult.cleaningModeCommands(query: "   ", category: .all)
        XCTAssertTrue(empty.isEmpty)
    }
}

@MainActor
private final class FakeCleaningKeyboardBlocker: CleaningKeyboardBlocking {
    let startMode: CleaningKeyboardBlockMode
    private(set) var mode: CleaningKeyboardBlockMode = .inactive
    private(set) var startCount = 0
    private(set) var stopCount = 0
    private var onEmergencyUnlock: (@MainActor () -> Void)?

    init(startMode: CleaningKeyboardBlockMode) {
        self.startMode = startMode
    }

    func start(
        onBlockedKeyPress: @escaping @MainActor () -> Void,
        onEmergencyUnlock: @escaping @MainActor () -> Void
    ) -> CleaningKeyboardBlockMode {
        startCount += 1
        self.onEmergencyUnlock = onEmergencyUnlock
        mode = startMode
        return mode
    }

    func stop() {
        stopCount += 1
        onEmergencyUnlock = nil
        mode = .inactive
    }

    func triggerEmergencyUnlock() {
        onEmergencyUnlock?()
    }
}
