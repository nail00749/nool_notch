import AppKit
import SwiftUI

@MainActor
final class MirrorWindowCoordinator: NSObject, NSWindowDelegate {
    private static let compactSize = NSSize(width: 360, height: 270)
    private static let expandedSize = NSSize(width: 520, height: 390)

    private let controller = MirrorSessionController()
    private var panel: NSPanel?
    private var keyMonitor: Any?
    private var isExpandedSize = false

    var isVisible: Bool { panel?.isVisible == true }

    func toggle(on screen: NSScreen? = nil) {
        if isVisible {
            close()
        } else {
            show(on: screen)
        }
    }

    func show(on screen: NSScreen? = nil) {
        let targetPanel = ensurePanel()
        let size = isExpandedSize ? Self.expandedSize : Self.compactSize
        let targetScreen = screen ?? preferredScreen()
        targetPanel.setFrame(Self.frame(for: size, on: targetScreen), display: true)
        updateContentView(in: targetPanel)
        installKeyMonitor()
        targetPanel.orderFrontRegardless()
        controller.start()
    }

    func close() {
        removeKeyMonitor()
        controller.stop()
        panel?.orderOut(nil)
    }

    func stop() {
        close()
        panel?.contentView = nil
        panel = nil
    }

    func windowWillClose(_ notification: Notification) {
        removeKeyMonitor()
        controller.stop()
    }

    private func toggleSize() {
        guard let panel else { return }
        isExpandedSize.toggle()
        let targetSize = isExpandedSize ? Self.expandedSize : Self.compactSize
        let currentFrame = panel.frame
        let newOrigin = NSPoint(
            x: round(currentFrame.midX - targetSize.width / 2),
            y: round(currentFrame.midY - targetSize.height / 2)
        )
        var targetFrame = NSRect(origin: newOrigin, size: targetSize)
        if let visible = (panel.screen ?? preferredScreen())?.visibleFrame {
            targetFrame.origin.x = min(max(targetFrame.origin.x, visible.minX + 8), visible.maxX - targetFrame.width - 8)
            targetFrame.origin.y = min(max(targetFrame.origin.y, visible.minY + 8), visible.maxY - targetFrame.height - 8)
        }
        updateContentView(in: panel)
        panel.setFrame(targetFrame, display: true, animate: true)
    }

    private func ensurePanel() -> NSPanel {
        if let panel { return panel }
        let panel = NSPanel(
            contentRect: NSRect(origin: .zero, size: Self.compactSize),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.title = "Зеркало"
        panel.identifier = NSUserInterfaceItemIdentifier("nool.mirror")
        panel.isFloatingPanel = true
        panel.level = .floating
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.isMovableByWindowBackground = true
        panel.appearance = NSAppearance(named: .darkAqua)
        panel.delegate = self
        self.panel = panel
        return panel
    }

    private func updateContentView(in panel: NSPanel) {
        let host = NSHostingView(
            rootView: MirrorView(
                controller: controller,
                isExpandedSize: isExpandedSize,
                onToggleSize: { [weak self] in self?.toggleSize() },
                onClose: { [weak self] in self?.close() }
            )
        )
        host.sizingOptions = []
        panel.contentView = host
    }

    private func installKeyMonitor() {
        guard keyMonitor == nil else { return }
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self, self.isVisible, event.keyCode == 53 else { return event }
            self.close()
            return nil
        }
    }

    private func removeKeyMonitor() {
        if let keyMonitor {
            NSEvent.removeMonitor(keyMonitor)
        }
        keyMonitor = nil
    }

    private func preferredScreen() -> NSScreen? {
        let mouseLocation = NSEvent.mouseLocation
        return NSScreen.screens.first(where: { $0.frame.contains(mouseLocation) })
            ?? NSScreen.main
            ?? NSScreen.screens.first
    }

    static func frame(for size: NSSize, on screen: NSScreen?) -> NSRect {
        guard let screen else {
            return NSRect(origin: .zero, size: size)
        }
        let visible = screen.visibleFrame
        let x = round(visible.midX - size.width / 2)
        let y = round(visible.midY - size.height / 2)
        let clampedX = min(max(x, visible.minX + 8), visible.maxX - size.width - 8)
        let clampedY = min(max(y, visible.minY + 8), visible.maxY - size.height - 8)
        return NSRect(x: clampedX, y: clampedY, width: size.width, height: size.height)
    }
}
