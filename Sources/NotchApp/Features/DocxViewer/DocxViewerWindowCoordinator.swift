import AppKit
import SwiftUI

@MainActor
final class DocxViewerWindowCoordinator: NSObject, NSWindowDelegate {
    private var window: NSPanel?
    private var controller: DocxViewerController?

    func show(url: URL) {
        guard DocxDocumentLoader.supports(url: url) else { return }
        controller?.teardown()

        let nextController = DocxViewerController(url: url)
        controller = nextController

        let panel = window ?? UtilityPanel(
            title: url.lastPathComponent,
            contentSize: NSSize(width: 900, height: 780),
            minimumSize: NSSize(width: 640, height: 500)
        )
        panel.title = url.lastPathComponent
        let host = NSHostingView(rootView: DocxViewerView(controller: nextController))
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
