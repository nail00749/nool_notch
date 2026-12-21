import AppKit
import Carbon
import XCTest
@testable import NotchApp

@MainActor
final class SettingsPanelEditingTests: XCTestCase {
    func testSettingsPanelCanBecomeKeyAndMain() {
        let panel = SettingsPanel(
            contentRect: NSRect(x: 0, y: 0, width: 400, height: 240),
            styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )

        XCTAssertTrue(panel.canBecomeKey)
        XCTAssertTrue(panel.canBecomeMain)
    }

    func testSettingsPanelPastesIntoSecureTextFieldViaCommandV() throws {
        let pasteboard = NSPasteboard.general
        let previousContents = pasteboard.string(forType: .string)
        defer {
            pasteboard.clearContents()
            if let previousContents {
                pasteboard.setString(previousContents, forType: .string)
            }
        }
        pasteboard.clearContents()
        pasteboard.setString("jira-pat-secret-token", forType: .string)

        let panel = SettingsPanel(
            contentRect: NSRect(x: 0, y: 0, width: 320, height: 120),
            styleMask: [.titled, .closable],
            backing: .buffered,
            defer: false
        )
        let contentView = NSView(frame: panel.frame)
        let secureField = NSSecureTextField(frame: NSRect(x: 16, y: 40, width: 280, height: 24))
        contentView.addSubview(secureField)
        panel.contentView = contentView

        XCTAssertTrue(panel.makeFirstResponder(secureField))

        let commandV = try XCTUnwrap(
            NSEvent.keyEvent(
                with: .keyDown,
                location: .zero,
                modifierFlags: [.command],
                timestamp: 0,
                windowNumber: panel.windowNumber,
                context: nil,
                characters: "v",
                charactersIgnoringModifiers: "v",
                isARepeat: false,
                keyCode: UInt16(kVK_ANSI_V)
            )
        )

        XCTAssertTrue(panel.performKeyEquivalent(with: commandV))
        XCTAssertEqual(secureField.stringValue, "jira-pat-secret-token")
    }

    func testSettingsPanelPastesWithRussianLayoutIntoSecureTextField() throws {
        let pasteboard = NSPasteboard.general
        let previousContents = pasteboard.string(forType: .string)
        defer {
            pasteboard.clearContents()
            if let previousContents {
                pasteboard.setString(previousContents, forType: .string)
            }
        }
        pasteboard.clearContents()
        pasteboard.setString("ru-layout-token", forType: .string)

        let panel = SettingsPanel(
            contentRect: NSRect(x: 0, y: 0, width: 320, height: 120),
            styleMask: [.titled, .closable],
            backing: .buffered,
            defer: false
        )
        let contentView = NSView(frame: panel.frame)
        let secureField = NSSecureTextField(frame: NSRect(x: 16, y: 40, width: 280, height: 24))
        contentView.addSubview(secureField)
        panel.contentView = contentView

        XCTAssertTrue(panel.makeFirstResponder(secureField))

        let commandV = try XCTUnwrap(
            NSEvent.keyEvent(
                with: .keyDown,
                location: .zero,
                modifierFlags: [.command],
                timestamp: 0,
                windowNumber: panel.windowNumber,
                context: nil,
                characters: "м",
                charactersIgnoringModifiers: "м",
                isARepeat: false,
                keyCode: UInt16(kVK_ANSI_V)
            )
        )

        XCTAssertTrue(panel.performKeyEquivalent(with: commandV))
        XCTAssertEqual(secureField.stringValue, "ru-layout-token")
    }
}
