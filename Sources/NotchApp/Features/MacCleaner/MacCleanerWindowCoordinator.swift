import AppKit
import SwiftUI

@MainActor
final class MacCleanerWindowCoordinator: NSObject, NSWindowDelegate {
    let store: MacCleanerStore
    private var panel: UtilityPanel?

    init(store: MacCleanerStore = .shared) {
        self.store = store
        super.init()
    }

    func show(section: MacCleanerSection = .overview) {
        store.selectedSection = section
        store.resume()
        if let panel {
            panel.makeKeyAndOrderFront(nil)
        } else {
            let window = UtilityPanel(
                title: "Очистка Mac",
                contentSize: NSSize(width: 980, height: 680),
                minimumSize: NSSize(width: 840, height: 580)
            )
            window.styleMask.insert(.miniaturizable)
            window.styleMask.insert(.fullSizeContentView)
            window.titlebarAppearsTransparent = true
            window.titleVisibility = .hidden
            window.delegate = self
            let hosting = NSHostingView(rootView: MacCleanerView(store: store))
            hosting.sizingOptions = []
            window.contentView = hosting
            window.center()
            panel = window
            window.makeKeyAndOrderFront(nil)
        }
        NSApp.activate(ignoringOtherApps: true)
    }

    func windowWillClose(_ notification: Notification) {
        if store.isScanning || store.isScanningApps {
            store.cancelScan()
        }
    }

    func stop() {
        store.stop()
        panel?.close()
    }

    func waitForCompletion() async {
        await store.waitForOperations()
    }
}
