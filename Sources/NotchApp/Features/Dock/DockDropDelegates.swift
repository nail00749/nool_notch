import AppKit
import SwiftUI
import UniformTypeIdentifiers

/// Trash takes a move, like the system Dock: a copy proposal is refused by drag sources
/// that only offer move or generic, such as files dragged out of the stack fan.
struct DockTrashDropDelegate: DropDelegate {
    @Binding var targeted: Bool
    let drop: @MainActor ([NSItemProvider]) -> Bool

    func validateDrop(info: DropInfo) -> Bool { info.hasItemsConforming(to: [.utf8PlainText, .fileURL]) }
    func dropEntered(info: DropInfo) { targeted = true }
    func dropExited(info: DropInfo) { targeted = false }
    func dropUpdated(info: DropInfo) -> DropProposal? { DropProposal(operation: .move) }
    func performDrop(info: DropInfo) -> Bool {
        targeted = false
        return drop(info.itemProviders(for: [.utf8PlainText, .fileURL]))
    }
}

/// Drops on the free area of an open folder: Dock items, running applications and
/// applications from Finder are filed into it.
struct DockFolderDropDelegate: DropDelegate {
    let folderID: String
    let preferences: DockPreferences
    @Binding var dragID: String?
    @Binding var targeted: String?
    @Binding var liveOrder: [String]?
    @Binding var insertion: DockInsertion?
    @Binding var groupTarget: String?
    @Binding var dwell: Task<Void, Never>?
    let interactionChanged: (Bool) -> Void

    func validateDrop(info: DropInfo) -> Bool { info.hasItemsConforming(to: [.utf8PlainText, .fileURL]) }
    func dropEntered(info: DropInfo) { targeted = folderID }
    func dropExited(info: DropInfo) { if targeted == folderID { targeted = nil } }
    func dropUpdated(info: DropInfo) -> DropProposal? { DropProposal(operation: dragID == nil ? .copy : .move) }

    func performDrop(info: DropInfo) -> Bool {
        defer {
            dwell?.cancel(); dwell = nil; groupTarget = nil; targeted = nil; dragID = nil
            liveOrder = nil; insertion = nil
            interactionChanged(false)
        }
        if let id = dragID { return file(id) }
        let fileProviders = info.itemProviders(for: [.fileURL])
        if fileProviders.isEmpty {
            guard let provider = info.itemProviders(for: [.utf8PlainText]).first else { return false }
            _ = provider.loadObject(ofClass: NSString.self) { object, _ in
                guard let id = object as? String else { return }
                Task { @MainActor in _ = file(id) }
            }
            return true
        }
        return DockFileDrop.load(fileProviders) { urls in
            for url in urls where url.pathExtension.lowercased() == "app" {
                _ = file("running:" + url.standardizedFileURL.resolvingSymlinksInPath().path)
            }
        }
    }

    @MainActor
    private func file(_ original: String) -> Bool {
        var id = original
        if id.hasPrefix("running:") {
            let path = String(id.dropFirst("running:".count))
            _ = preferences.addApplication(URL(fileURLWithPath: path))
            guard let pinned = preferences.flattenedApps.first(where: { $0.applicationPath == path }) else { return false }
            id = pinned.id
        }
        if preferences.items.first(where: { $0.id == folderID })?.children.contains(where: { $0.id == id }) == true {
            return true
        }
        return preferences.moveIntoFolder(id, folderID: folderID)
    }
}

struct DockElementDropDelegate: DropDelegate {
    let item: DockElement
    /// Cell length along the Dock axis without an open gap; the outer fifths insert, the middle groups.
    let length: CGFloat
    let vertical: Bool
    let preferences: DockPreferences
    let applications: DockApplicationStore
    @Binding var dragID: String?
    @Binding var dropTarget: String?
    @Binding var groupTarget: String?
    @Binding var liveOrder: [String]?
    @Binding var insertion: DockInsertion?
    /// Width of a gap opened before the cell; pointer offsets are measured from the cell itself.
    let leadingInset: CGFloat
    let commitLiveOrder: (String) -> Void
    @Binding var dwell: Task<Void, Never>?
    let expand: () -> Void
    let interactionChanged: (Bool) -> Void
    let receiveFiles: ([URL], String) -> Void
    var spring: () -> Void = {}
    var insideFolder = false

    private func offset(_ info: DropInfo) -> CGFloat {
        (vertical ? info.location.y : info.location.x) - leadingInset
    }
    /// The middle of the cell acts on it: groups, opens files with the app, or files them into a stack.
    private var actsOnMiddle: Bool {
        if item.kind == .folder { return true }
        if dragID != nil { return item.kind == .app && !insideFolder }
        return item.kind == .app || item.kind == .stack
    }
    private var reordersLive: Bool { !insideFolder && liveOrder != nil && dragID != nil }

    func dropEntered(info: DropInfo) {
        dropTarget = item.id
        _ = dropUpdated(info: info)
    }

    func dropUpdated(info: DropInfo) -> DropProposal? {
        let proposal = DropProposal(operation: dragID == nil ? .copy : .move)
        guard dragID != item.id else {
            cancelDwell()
            return proposal
        }
        let offset = offset(info)
        if reordersLive, let id = dragID, let order = liveOrder {
            if let moved = DockLiveReorder.reordered(order, dragged: id, target: item.id,
                                                     offset: offset, length: length) {
                cancelDwell()
                liveOrder = moved
            } else if actsOnMiddle, !DockLiveReorder.insertsAtEdge(offset: offset, length: length) {
                startDwell()
            } else { cancelDwell() }
            return proposal
        }
        if insideFolder {
            if actsOnMiddle, !DockLiveReorder.insertsAtEdge(offset: offset, length: length) { startDwell() } else { cancelDwell() }
            return proposal
        }
        if !actsOnMiddle || DockLiveReorder.insertsAtEdge(offset: offset, length: length) {
            cancelDwell()
            let next = DockInsertion(id: item.id, after: offset > length / 2)
            if insertion != next { insertion = next }
        } else {
            if insertion?.id == item.id { insertion = nil }
            startDwell()
        }
        return proposal
    }

    func dropExited(info: DropInfo) {
        cancelDwell()
        if dropTarget == item.id { dropTarget = nil }
        // Another cell takes the gap on entering; leaving the strip closes it.
        guard insertion?.id == item.id else { return }
        let gap = insertion
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(90))
            if dropTarget == nil, insertion == gap { insertion = nil }
        }
    }

    private func startDwell() {
        guard dwell == nil, groupTarget == nil else { return }
        dwell = Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(500))
            guard !Task.isCancelled else { return }
            groupTarget = item.id
            if item.kind == .folder { expand(); return }
            // Files held over an application or a stack spring it open; Dock items group instead.
            guard dragID == nil, !insideFolder, item.kind == .app || item.kind == .stack,
                  let delay = DockSpringLoading.delay else { return }
            try? await Task.sleep(for: delay)
            guard !Task.isCancelled, groupTarget == item.id else { return }
            spring()
        }
    }
    private func cancelDwell() {
        dwell?.cancel(); dwell = nil
        if groupTarget == item.id { groupTarget = nil }
    }

    func performDrop(info: DropInfo) -> Bool {
        let offset = offset(info)
        let edge = !actsOnMiddle || DockLiveReorder.insertsAtEdge(offset: offset, length: length)
        let after = insertion?.id == item.id ? insertion?.after ?? false : offset > length * 0.5
        // A folder's middle takes the item at once, like a stack in the system Dock.
        let grouping = groupTarget == item.id || (item.kind == .folder && !edge)
        defer {
            dwell?.cancel(); dwell = nil; dropTarget = nil; groupTarget = nil; dragID = nil
            liveOrder = nil; insertion = nil
            interactionChanged(false)
        }
        if let id = dragID {
            if reordersLive {
                if grouping, id != item.id { return moveDragged(id, grouping: true, after: after) }
                commitLiveOrder(id)
                return true
            }
            return id == item.id || moveDragged(id, grouping: grouping, after: after)
        }
        let fileProviders = info.itemProviders(for: [.fileURL])
        if fileProviders.isEmpty {
            // Fallback: the drag state was lost, but our own item carries its identifier.
            guard let provider = info.itemProviders(for: [.utf8PlainText]).first else { return false }
            _ = provider.loadObject(ofClass: NSString.self) { object, _ in
                guard let id = object as? String else { return }
                Task { @MainActor in
                    guard id != item.id, id.hasPrefix("running:") || preferences.items.contains(where: {
                        $0.id == id || $0.children.contains { $0.id == id }
                    }) else { return }
                    _ = moveDragged(id, grouping: false, after: after)
                }
            }
            return true
        }
        return DockFileDrop.load(fileProviders) { urls in
            if !edge, item.kind == .app, let path = item.applicationPath {
                applications.openFiles(urls, with: path)
            } else if !edge, item.kind == .stack, let directory = item.directoryPath {
                // Like a Finder folder: move on the same volume, copy across volumes or with ⌥.
                receiveFiles(urls, directory)
            } else {
                // Applications and folders from Finder are inserted where they were dropped.
                for url in urls {
                    let path = url.standardizedFileURL.resolvingSymlinksInPath().path
                    if url.pathExtension.lowercased() == "app" {
                        guard preferences.addApplication(url),
                              let added = preferences.flattenedApps.first(where: { $0.applicationPath == path }) else { continue }
                        if item.kind == .folder, !edge { _ = preferences.moveIntoFolder(added.id, folderID: item.id) }
                        else if insideFolder { _ = joinFolder(added.id, after: after) }
                        else { place(added.id, after: after) }
                    } else if !insideFolder, preferences.addStack(url) {
                        place("stack:\(path)", after: after)
                    }
                }
            }
        }
    }

    @MainActor
    private func moveDragged(_ original: String, grouping: Bool, after: Bool) -> Bool {
        var id = original
        if id.hasPrefix("running:") {
            let path = String(id.dropFirst("running:".count))
            _ = preferences.addApplication(URL(fileURLWithPath: path))
            guard let pinned = preferences.flattenedApps.first(where: { $0.applicationPath == path }) else { return false }
            id = pinned.id
        }
        guard id != item.id else { return true }
        if grouping, item.kind == .folder { return preferences.moveIntoFolder(id, folderID: item.id) }
        if grouping, item.kind == .app, !insideFolder { return preferences.group(id, with: item.id) }
        if insideFolder { return joinFolder(id, after: after) }
        if !insideFolder, preferences.items.flatMap(\.children).contains(where: { $0.id == id }) {
            preferences.moveOutOfFolder(id, before: item.id)
        }
        place(id, after: after)
        return true
    }

    /// Inside an open folder: brings an item from elsewhere into this folder, then places it.
    @MainActor
    private func joinFolder(_ id: String, after: Bool) -> Bool {
        guard let folder = preferences.items.first(where: { $0.children.contains { $0.id == item.id } }) else { return false }
        if !folder.children.contains(where: { $0.id == id }),
           !preferences.moveIntoFolder(id, folderID: folder.id) { return false }
        place(id, after: after)
        return true
    }

    /// Inserts before the target, or after it when dropped on its trailing half.
    @MainActor
    private func place(_ id: String, after: Bool) {
        guard id != item.id else { return }
        let siblings = insideFolder
            ? preferences.items.first { $0.children.contains { $0.id == item.id } }?.children.map(\.id) ?? []
            : preferences.items.map(\.id)
        guard let index = siblings.firstIndex(of: item.id) else { return }
        guard after else { preferences.move(id: id, before: item.id); return }
        let following = siblings.dropFirst(index + 1).first { $0 != id }
        if let following { preferences.move(id: id, before: following) }
        else if !insideFolder { preferences.moveToEnd(id: id) }
    }
}
