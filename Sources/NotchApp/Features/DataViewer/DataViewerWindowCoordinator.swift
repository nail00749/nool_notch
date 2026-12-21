import AppKit
import SwiftUI

@MainActor
final class DataViewerWindowCoordinator: NSObject, NSWindowDelegate {
    private var window: NSPanel?
    private var controller: DataViewerController?

    func show(url: URL) {
        guard DataDocumentLoader.supports(url: url) else { return }
        if let existing = controller, let panel = window, panel.isVisible {
            existing.loadFile(url)
            panel.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
            return
        }
        present(controller: DataViewerController(url: url), title: url.lastPathComponent)
    }

    func showFromClipboard() {
        let text = NSPasteboard.general.string(forType: .string) ?? ""
        if let existing = controller, let panel = window, panel.isVisible {
            existing.loadText(text, title: "Буфер обмена")
            panel.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
            return
        }
        present(controller: DataViewerController(clipboardText: text), title: "Буфер обмена")
    }

    private func present(controller nextController: DataViewerController, title: String) {
        controller?.teardown()
        controller = nextController

        let panel = window ?? UtilityPanel(
            title: title,
            contentSize: NSSize(width: 980, height: 760),
            minimumSize: NSSize(width: 680, height: 520)
        )
        panel.title = title
        let host = NSHostingView(rootView: DataViewerView(controller: nextController))
        host.sizingOptions = []
        panel.contentView = host
        panel.delegate = self
        window = panel
        nextController.window = panel
        panel.center()
        panel.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    func windowWillClose(_ notification: Notification) {
        controller?.teardown()
        window?.contentView = nil
        controller = nil
    }

    func stop() {
        controller?.teardown()
        controller = nil
        window?.close()
    }
}
