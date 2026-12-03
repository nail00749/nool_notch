import AppKit
import Carbon
import Foundation
import XCTest
@testable import NotchApp

final class SlowPasteTests: XCTestCase {
    private final class RecordingPoster: SlowPasteEventPosting, @unchecked Sendable {
        private let lock = NSLock()
        private var recorded: [SlowPasteKeyAction] = []
        var onPost: (() -> Void)?

        func post(_ action: SlowPasteKeyAction) -> Bool {
            lock.withLock { recorded.append(action) }
            onPost?()
            return true
        }

        var actions: [SlowPasteKeyAction] {
            lock.withLock { recorded }
        }
    }

    func testScheduleNormalizesLineEndingsHandlesCyrillicEmojiAndPunctuationJitter() {
        let steps = SlowPasteSchedule.steps(
            for: "Пр.\r\n\t🚀",
            baseDelayMs: 50,
            humanJitter: true,
            randomUnit: { 0.5 }
        )
        XCTAssertEqual(steps.count, 6)
        XCTAssertEqual(steps[0].action, .unicode(Array("П".utf16)))
        XCTAssertEqual(steps[1].action, .unicode(Array("р".utf16)))
        XCTAssertEqual(steps[2].action, .unicode(Array(".".utf16)))
        XCTAssertEqual(steps[3].action, .returnKey)
        XCTAssertEqual(steps[4].action, .tabKey)
        XCTAssertEqual(steps[5].action, .unicode(Array("🚀".utf16)))

        // Punctuation (.) and newline get the extra human pause multiplier
        XCTAssertGreaterThan(steps[2].delayMilliseconds, steps[0].delayMilliseconds * 1.5)
        XCTAssertGreaterThan(steps[3].delayMilliseconds, steps[0].delayMilliseconds * 1.5)
    }

    @MainActor
    func testPreferencesRoundTrip() throws {
        let suite = "SlowPastePrefs.\(UUID())"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }

        let prefs = SlowPastePreferences(defaults: defaults)
        XCTAssertTrue(prefs.enabled)
        XCTAssertEqual(prefs.shortcut, SlowPastePreferences.defaultShortcut)
        XCTAssertEqual(prefs.delayMilliseconds, 60)

        prefs.enabled = false
        prefs.delayMilliseconds = 110
        prefs.humanJitter = false
        prefs.stopOnAppSwitch = false
        prefs.shortcut = LauncherShortcut(keyCode: UInt32(kVK_ANSI_B), modifiers: UInt32(cmdKey | shiftKey), keyLabel: "B")

        let restored = SlowPastePreferences(defaults: defaults)
        XCTAssertFalse(restored.enabled)
        XCTAssertEqual(restored.delayMilliseconds, 110)
        XCTAssertFalse(restored.humanJitter)
        XCTAssertFalse(restored.stopOnAppSwitch)
        XCTAssertEqual(restored.shortcut.keyLabel, "B")
    }

    @MainActor
    func testControllerTypesClipboardAndStopsOnAppSwitch() async throws {
        let suite = "SlowPasteController.\(UUID())"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }

        let prefs = SlowPastePreferences(defaults: defaults)
        prefs.delayMilliseconds = 10
        prefs.humanJitter = false
        prefs.stopOnAppSwitch = true

        let poster = RecordingPoster()
        var currentPID: pid_t = 100
        let controller = SlowPasteController(
            preferences: prefs,
            poster: poster,
            accessibilityTrusted: { true },
            clipboardReader: { "Привет" },
            frontmostPID: { currentPID },
            modifierFlags: { [] }
        )

        poster.onPost = {
            if poster.actions.count == 2 {
                currentPID = 200
            }
        }

        controller.handleHotKeyPress()
        await controller.waitForTyping()

        XCTAssertFalse(controller.isTyping)
        XCTAssertEqual(poster.actions.count, 2)
        XCTAssertEqual(poster.actions[0], .unicode(Array("П".utf16)))
        XCTAssertEqual(poster.actions[1], .unicode(Array("р".utf16)))
    }

    @MainActor
    func testSecondHotKeyPressCancelsActiveTyping() async throws {
        let suite = "SlowPasteCancel.\(UUID())"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }

        let prefs = SlowPastePreferences(defaults: defaults)
        prefs.delayMilliseconds = 40
        prefs.humanJitter = false

        let poster = RecordingPoster()
        let controller = SlowPasteController(
            preferences: prefs,
            poster: poster,
            accessibilityTrusted: { true },
            clipboardReader: { "Очень длинный текст для проверки отмены печати" },
            frontmostPID: { 100 },
            modifierFlags: { [] }
        )

        controller.handleHotKeyPress()
        try await Task.sleep(for: .milliseconds(90))
        XCTAssertTrue(controller.isTyping)
        controller.handleHotKeyPress()
        await controller.waitForTyping()

        XCTAssertFalse(controller.isTyping)
        XCTAssertLessThan(poster.actions.count, 10)
    }
}
