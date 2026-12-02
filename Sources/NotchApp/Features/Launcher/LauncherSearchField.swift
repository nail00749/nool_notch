import AppKit
import SwiftUI

struct LauncherToolbarButtonStyle: ButtonStyle {
    @State private var hovered = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .foregroundStyle(hovered ? ObsidianTheme.mint : ObsidianTheme.textSecondary)
            .background(
                Color.white.opacity(configuration.isPressed ? 0.14 : (hovered ? 0.08 : 0)),
                in: RoundedRectangle(cornerRadius: 8, style: .continuous)
            )
            .contentShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            .onHover { hovered = $0 }
    }
}

struct LauncherSearchField: NSViewRepresentable {
    @Binding var text: String
    let move: (Int) -> Void
    let submit: (Bool) -> Void
    let cancel: () -> Void
    let cycle: (Bool) -> Void
    let moveHorizontally: (Int) -> Bool
    let invalidatePreviewSelection: () -> Void

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeNSView(context: Context) -> NSTextField {
        let field = NSTextField(frame: .zero)
        field.cell = VerticallyCenteredTextFieldCell(textCell: "")
        field.isEditable = true
        field.isSelectable = true
        field.isBordered = false
        field.drawsBackground = false
        field.usesSingleLineMode = true
        field.cell?.isScrollable = true
        field.focusRingType = .none
        field.font = .systemFont(ofSize: 21, weight: .regular)
        field.textColor = NSColor.white.withAlphaComponent(0.94)
        field.placeholderAttributedString = NSAttributedString(
            string: "Поиск в NooL App…",
            attributes: [
                .font: NSFont.systemFont(ofSize: 21, weight: .regular),
                .foregroundColor: NSColor.white.withAlphaComponent(0.36)
            ]
        )
        field.setAccessibilityLabel("Поиск в NooL Launcher")
        field.identifier = NSUserInterfaceItemIdentifier("nool.launcher.search")
        field.delegate = context.coordinator
        return field
    }

    func updateNSView(_ field: NSTextField, context: Context) {
        context.coordinator.parent = self
        if field.stringValue != text { field.stringValue = text }
    }

    final class Coordinator: NSObject, NSTextFieldDelegate {
        var parent: LauncherSearchField
        init(_ parent: LauncherSearchField) { self.parent = parent }

        func controlTextDidChange(_ notification: Notification) {
            guard let field = notification.object as? NSTextField else { return }
            parent.invalidatePreviewSelection()
            parent.text = field.stringValue
        }

        func textViewDidChangeSelection(_ notification: Notification) {
            parent.invalidatePreviewSelection()
        }

        func control(_ control: NSControl, textView: NSTextView, doCommandBy selector: Selector) -> Bool {
            if textView.hasMarkedText() { return false }
            let command = NSStringFromSelector(selector)
            switch command {
            case "moveUp:": parent.move(-1)
            case "moveDown:": parent.move(1)
            case "insertNewline:": parent.submit(NSApp.currentEvent?.modifierFlags.contains(.command) == true)
            case "cancelOperation:": parent.cancel()
            case "insertTab:": parent.cycle(false)
            case "insertBacktab:": parent.cycle(true)
            case "moveLeft:", "moveRight:":
                if parent.moveHorizontally(command == "moveLeft:" ? -1 : 1) { return true }
                parent.invalidatePreviewSelection()
                return false
            case "moveToBeginningOfLine:", "moveToEndOfLine:",
                 "moveToBeginningOfDocument:", "moveToEndOfDocument:", "selectAll:":
                parent.invalidatePreviewSelection()
                return false
            default:
                if command.hasPrefix("move") || command.hasPrefix("select") {
                    parent.invalidatePreviewSelection()
                }
                return false
            }
            return true
        }
    }
}

final class VerticallyCenteredTextFieldCell: NSTextFieldCell {
    override func drawingRect(forBounds rect: NSRect) -> NSRect {
        verticallyCenteredRect(in: super.drawingRect(forBounds: rect))
    }

    override func edit(
        withFrame rect: NSRect,
        in controlView: NSView,
        editor textObject: NSText,
        delegate: Any?,
        event: NSEvent?
    ) {
        super.edit(
            withFrame: verticallyCenteredRect(in: rect),
            in: controlView,
            editor: textObject,
            delegate: delegate,
            event: event
        )
    }

    override func select(
        withFrame rect: NSRect,
        in controlView: NSView,
        editor textObject: NSText,
        delegate: Any?,
        start selectionStart: Int,
        length selectionLength: Int
    ) {
        super.select(
            withFrame: verticallyCenteredRect(in: rect),
            in: controlView,
            editor: textObject,
            delegate: delegate,
            start: selectionStart,
            length: selectionLength
        )
    }

    private func verticallyCenteredRect(in bounds: NSRect) -> NSRect {
        let textHeight = cellSize(forBounds: bounds).height
        guard textHeight < bounds.height else { return bounds }
        return NSRect(
            x: bounds.minX,
            y: bounds.minY + (bounds.height - textHeight) / 2,
            width: bounds.width,
            height: textHeight
        )
    }
}
