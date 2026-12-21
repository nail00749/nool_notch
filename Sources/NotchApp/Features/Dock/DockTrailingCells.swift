import AppKit
import SwiftUI
import UniformTypeIdentifiers

extension DockStrip {
    func trailingCell<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        content()
            .frame(width: DockLayout.baseCellWidth, height: logicalHeight)
            .scaleEffect(preferences.scale)
            .frame(width: cell, height: height)
    }

    func handoffCell(_ item: DockHandoffItem) -> some View {
        let device = item.deviceName
        let title = device.map { "\(item.title) — \($0)" } ?? item.title
        let icon = item.applicationPath.map { applications.icon(for: $0) } ?? NSWorkspace.shared.icon(for: .application)
        return DockHandoffTile(
            icon: icon,
            symbol: Self.handoffSymbol(for: item.deviceIdentifier),
            label: item.title,
            accessibilityTitle: "Продолжить \(title)",
            showsLabel: preferences.showAppLabels,
            magnification: dragID == nil ? preferences.magnification : 0,
            position: preferences.position,
            action: { accessibility.openHandoff(item) }
        )
        .modifier(DockHoverTitle(title: title, position: preferences.position,
                                 enabled: canShowTitle, generation: feature.surfaceGeneration))
    }

    static func handoffSymbol(for identifier: String) -> String {
        let id = identifier.lowercased()
        if id.contains("ipad") { return "ipad" }
        if id.contains("iphone") { return "iphone" }
        if id.contains("macbook") { return "laptopcomputer" }
        if id.contains("watch") { return "applewatch" }
        return "desktopcomputer"
    }

    func minimizedCell(_ window: DockMinimizedWindow) -> some View {
        let title = window.title.isEmpty ? "Свёрнутое окно" : window.title
        return DockMinimizedTile(
            appIcon: applications.icon(for: window.applicationPath),
            title: title,
            showsLabel: preferences.showAppLabels,
            magnification: dragID == nil ? preferences.magnification : 0,
            position: preferences.position,
            action: { accessibility.restore(window) }
        )
        .modifier(DockHoverTitle(title: title, position: preferences.position,
                                 enabled: canShowTitle, generation: feature.surfaceGeneration))
    }

    var downloadsCell: some View {
        let element = feature.downloadsElement
        return DockSystemIcon(image: NSWorkspace.shared.icon(forFile: element.directoryPath ?? ""), title: element.title,
                              showsLabel: preferences.showAppLabels, progress: downloads.fraction,
                              magnification: dragID == nil ? preferences.magnification : 0,
                              position: preferences.position)
            .modifier(DockBounceOnce(trigger: downloads.finishedCount, position: preferences.position))
            .dockTapTarget(element.title) {
                openStack(element, sort: preferences.downloadsSort, style: preferences.downloadsStyle)
            }.help(element.title)
            .background(DockAnchorView(id: element.id, registry: feature.anchors))
            .background(.white.opacity(downloadsTargeted ? 0.12 : 0), in: RoundedRectangle(cornerRadius: 12))
            .dockPopover(isPresented: expansion(element.id), arrowEdge: edge) {
                DockStackSurface(provider: feature.stacks, preferences: preferences, element: element,
                                 interactionChanged: interaction("stack"), sortOverride: $preferences.downloadsSort,
                                 styleOverride: $preferences.downloadsStyle)
            }
            .contextMenu {
                stackMenu(sort: $preferences.downloadsSort, style: $preferences.downloadsStyle)
                Button("Открыть в Finder") {
                    if let path = element.directoryPath { NSWorkspace.shared.open(URL(fileURLWithPath: path)) }
                }
            }
            .onChange(of: downloadsTargeted) { _, targeted in
                springTargetChanged(element.id, targeted: targeted) { openInFinder(element) }
            }
            .onDrop(of: [.fileURL], isTargeted: $downloadsTargeted) { providers in
                guard let path = element.directoryPath else { return false }
                return DockFileDrop.load(providers) { urls in feature.receiveFiles(urls, into: path) }
            }
    }

    var trashCell: some View {
        DockSystemIcon(image: trash.icon, title: "Корзина", showsLabel: preferences.showAppLabels,
                       magnification: dragID == nil ? preferences.magnification : 0,
                       position: preferences.position)
            .dockTapTarget("Корзина") { trash.open() }.help("Корзина")
            .background(.white.opacity(trashTargeted ? 0.12 : 0), in: RoundedRectangle(cornerRadius: 12))
            .contextMenu {
                Button("Открыть") { trash.open() }
                Button("Очистить Корзину…") { trash.emptyAfterConfirmation() }
            }
            .onDrop(of: [.utf8PlainText, .fileURL], delegate: DockTrashDropDelegate(targeted: $trashTargeted, drop: dropOnTrash))
            .onAppear { trash.refresh() }
    }

    /// Dock items are unpinned or removed from recents; external files move to Trash.
    func dropOnTrash(_ providers: [NSItemProvider]) -> Bool {
        if let id = dragID {
            if id.hasPrefix("running:") {
                let path = String(id.dropFirst("running:".count))
                if preferences.recentApplications.contains(path),
                   !applications.running.contains(where: { $0.path == path }) {
                    preferences.removeRecentApplication(path)
                    DockTrashModel.play("dock/poof item off dock.aif")
                }
            } else {
                preferences.remove(id: id)
                DockTrashModel.play("dock/poof item off dock.aif")
            }
            clearDragState()
            return true
        }
        return DockFileDrop.load(providers) { urls in trash.moveToTrash(urls) }
    }
}

private struct DockHandoffTile: View {
    let icon: NSImage
    let symbol: String
    let label: String
    let accessibilityTitle: String
    let showsLabel: Bool
    let magnification: Double
    let position: DockPosition
    let action: () -> Void
    @State private var hovered = false

    var body: some View {
        VStack(spacing: 4) {
            ZStack(alignment: .bottomTrailing) {
                Image(nsImage: icon).resizable().interpolation(.high)
                    .frame(width: DockLayout.iconSize, height: DockLayout.iconSize)
                Image(systemName: symbol)
                    .font(.system(size: 9, weight: .semibold)).foregroundStyle(.white)
                    .padding(3).background(Circle().fill(.black.opacity(0.65)))
                    .overlay { Circle().strokeBorder(.white.opacity(0.35), lineWidth: 0.6) }
                    .offset(x: 3, y: 3)
            }
            .frame(width: DockLayout.iconSize, height: DockLayout.iconSize)
            .modifier(DockIconHoverEffect(magnification: magnification, position: position, hovered: hovered))
            .shadow(color: .black.opacity(hovered ? 0.42 : 0.28), radius: hovered ? 6 : 3, y: hovered ? 4 : 2)
            Capsule().fill(.clear).frame(width: 4, height: 3)
            if showsLabel {
                Text(label).font(.system(size: 10, weight: .medium)).lineLimit(1)
                    .foregroundStyle(ObsidianTheme.textPrimary.opacity(0.82)).accessibilityHidden(true)
            }
        }.frame(maxWidth: .infinity, maxHeight: .infinity)
            .dockTapTarget(accessibilityTitle, action: action)
            .onHover { hovered = $0 }
    }
}

private struct DockMinimizedTile: View {
    let appIcon: NSImage
    let title: String
    let showsLabel: Bool
    let magnification: Double
    let position: DockPosition
    let action: () -> Void
    @State private var hovered = false

    var body: some View {
        VStack(spacing: 4) {
            ZStack(alignment: .bottomTrailing) {
                RoundedRectangle(cornerRadius: 7).fill(.white.opacity(hovered ? 0.17 : 0.12))
                    .overlay { RoundedRectangle(cornerRadius: 7).strokeBorder(.white.opacity(hovered ? 0.3 : 0.2), lineWidth: 0.7) }
                    .overlay { Image(systemName: "macwindow").font(.system(size: 17)).foregroundStyle(.white.opacity(0.62)) }
                    .frame(width: 40, height: 31)
                Image(nsImage: appIcon).resizable().interpolation(.high).frame(width: 20, height: 20)
                    .offset(x: 6, y: 6)
            }
            .frame(width: DockLayout.iconSize, height: DockLayout.iconSize)
            .modifier(DockIconHoverEffect(magnification: magnification, position: position, hovered: hovered))
            .shadow(color: .black.opacity(hovered ? 0.4 : 0.24), radius: hovered ? 6 : 3, y: hovered ? 4 : 2)
            Capsule().fill(.clear).frame(width: 4, height: 3)
            if showsLabel {
                Text(title).font(.system(size: 10, weight: .medium)).lineLimit(1)
                    .foregroundStyle(ObsidianTheme.textPrimary.opacity(0.82)).accessibilityHidden(true)
            }
        }.frame(maxWidth: .infinity, maxHeight: .infinity)
            .dockTapTarget("Развернуть \(title)", action: action)
            .onHover { hovered = $0 }
    }
}
