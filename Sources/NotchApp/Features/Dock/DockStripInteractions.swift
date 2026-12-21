import AppKit
import SwiftUI
import UniformTypeIdentifiers

extension DockStrip {
    func beginDrag(_ id: String) -> NSItemProvider {
        dragID = id; insertion = nil; liveOrder = nil
        if preferences.items.contains(where: { $0.id == id }) {
            Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(60))
                guard dragID == id, liveOrder == nil else { return }
                withAnimation(reorderAnimation) { liveOrder = preferences.items.map(\.id) }
            }
        }
        previewPath = nil
        setInteraction("drag", active: true)
        dragWatch?.cancel()
        dragWatch = Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(80))
            while !Task.isCancelled, NSEvent.pressedMouseButtons != 0 {
                try? await Task.sleep(for: .milliseconds(40))
            }
            let point = NSEvent.mouseLocation
            try? await Task.sleep(for: .milliseconds(250))
            guard !Task.isCancelled else { return }
            finishDrag(id, at: point)
        }
        return DockDragProvider(id: id)
    }

    func finishDrag(_ id: String, at point: CGPoint) {
        dragWatch = nil
        let unconsumed = dragID == id
        if unconsumed { dragID = nil }
        dropTarget = nil; groupTarget = nil
        dwell?.cancel(); setInteraction("drag", active: false)
        let outside = feature.isOutsideDock(point)
        if unconsumed, liveOrder != nil, !outside { commitLiveOrder(id) }
        withAnimation(reorderAnimation) { liveOrder = nil; insertion = nil }
        guard unconsumed, !id.hasPrefix("running:"), outside,
              !NSApp.windows.contains(where: { $0.isVisible && $0.frame.contains(point) }) else { return }
        preferences.remove(id: id)
        DockTrashModel.play("dock/poof item off dock.aif")
    }

    func clearDragState() {
        dragID = nil; dropTarget = nil; groupTarget = nil; liveOrder = nil; insertion = nil
        dwell?.cancel(); setInteraction("drag", active: false)
    }

    func commitLiveOrder(_ id: String) {
        guard let order = liveOrder, order.contains(id) else { return }
        if let next = DockLiveReorder.successor(of: id, in: order) { preferences.move(id: id, before: next) }
        else { preferences.moveToEnd(id: id) }
    }

    func activate(path: String) {
        feature.fan.dismiss(); previewTask?.cancel(); previewPath = nil
        let flags = NSEvent.modifierFlags
        if flags.contains(.command) { applications.revealInFinder(path: path) }
        else if flags.contains(.option) { applications.openHidingOthers(path: path) }
        else { applications.open(path: path) }
    }

    func showAllWindows(for path: String) {
        expandedID = nil; previewTask?.cancel(); previewPath = path
    }

    func openStack(_ element: DockElement, sort: DockStackSort, style: DockStackStyle) {
        if NSEvent.modifierFlags.contains(.command) {
            feature.fan.dismiss(); expandedID = nil
            openInFinder(element)
            return
        }
        if feature.fan.presentedID == element.id { feature.fan.dismiss(animated: true); return }
        if expandedID == element.id { expandedID = nil; return }
        guard style == .fan || style == .automatic, preferences.position == .bottom,
              let path = element.directoryPath else { toggleExpansion(element.id); return }
        previewTask?.cancel(); previewPath = nil; expandedID = nil
        feature.fan.dismiss()
        let directory = URL(fileURLWithPath: path, isDirectory: true)
        setInteraction("fan-loading", active: true)
        Task { @MainActor in
            defer { setInteraction("fan-loading", active: false) }
            let files = (try? await Task.detached(priority: .userInitiated) {
                try DockFileStackProvider.read(directory: directory, sort: sort)
            }.value) ?? []
            guard !files.isEmpty, style == .fan || files.count <= DockFanLayout.maxRows,
                  let anchor = feature.anchors.screenRect(element.id),
                  let screen = NSScreen.screens.first(where: { $0.frame.intersects(anchor) }) else {
                toggleExpansion(element.id); return
            }
            feature.fan.present(element: element, files: files, provider: feature.stacks, anchor: anchor,
                                dockTop: feature.dockFrame?.maxY ?? anchor.maxY, screen: screen.visibleFrame,
                                interactionChanged: interaction("fan"))
        }
    }

    func previewBinding(_ path: String?) -> Binding<Bool> {
        Binding(get: { path != nil && previewPath == path },
                set: { if !$0, previewPath == path { previewPath = nil } })
    }

    func windowPreview(path: String, title: String) -> some View {
        DockPreviewSurface(service: feature.previews, applicationPath: path, title: title,
                           interactionChanged: interaction("preview:\(path)"), hoverChanged: { inside in
            previewDismissTask?.cancel()
            if !inside { schedulePreviewDismissal() }
        })
    }

    func expansion(_ id: String) -> Binding<Bool> {
        Binding(get: { expandedID == id }, set: { if !$0 { expandedID = nil } })
    }

    func toggleExpansion(_ id: String) {
        feature.fan.dismiss(); previewTask?.cancel(); previewPath = nil
        expandedID = expandedID == id ? nil : id
    }

    func closeSurfaces() {
        expandedID = nil; previewPath = nil
        previewTask?.cancel(); previewDismissTask?.cancel(); dwell?.cancel(); feature.previews.cancel(); feature.stacks.cancel()
        dragID = nil; dropTarget = nil; groupTarget = nil; liveOrder = nil; insertion = nil
        interactionIDs.removeAll()
        interactionChanged(false)
    }

    func schedulePreviewDismissal() {
        previewDismissTask = Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(400))
            guard !Task.isCancelled else { return }
            previewPath = nil
        }
    }

    func interaction(_ id: String) -> (Bool) -> Void { { setInteraction(id, active: $0) } }

    func setInteraction(_ id: String, active: Bool) {
        if active { interactionIDs.insert(id) } else { interactionIDs.remove(id) }
        interactionChanged(!interactionIDs.isEmpty)
    }

    func spring(_ item: DockElement) {
        if item.kind == .app, let path = item.applicationPath { applications.springOpen(path: path) }
        else if item.kind == .stack { openInFinder(item) }
    }

    func openInFinder(_ element: DockElement) {
        guard let path = element.directoryPath else { return }
        NSWorkspace.shared.open(URL(fileURLWithPath: path, isDirectory: true))
    }

    func springTargetChanged(_ key: String, targeted: Bool, action: @escaping @MainActor () -> Void) {
        if targeted {
            guard springKey != key, let delay = DockSpringLoading.delay else { return }
            springTask?.cancel()
            springKey = key
            springTask = Task { @MainActor in
                try? await Task.sleep(for: delay)
                guard !Task.isCancelled, springKey == key else { return }
                springKey = nil; springTask = nil
                action()
            }
        } else if springKey == key {
            springTask?.cancel(); springTask = nil; springKey = nil
        }
    }

    func openFiles(_ providers: [NSItemProvider], path: String) -> Bool {
        DockFileDrop.load(providers) { urls in applications.openFiles(urls, with: path) }
    }
}
