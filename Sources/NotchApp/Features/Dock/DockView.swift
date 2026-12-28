import AppKit
import SwiftUI
import UniformTypeIdentifiers

struct DockView: View {
    @ObservedObject var feature: DockFeatureModel
    let model: NotchViewModel
    let interactionChanged: (Bool) -> Void
    let hoverChanged: (Bool) -> Void

    var body: some View {
        DockStrip(feature: feature, preferences: feature.prefs, applications: feature.applications,
                  trash: feature.trash, accessibility: feature.accessibility, downloads: feature.downloads,
                  loginItems: feature.loginItems, model: model, modules: model.modules,
                  interactionChanged: interactionChanged, hoverChanged: hoverChanged)
    }
}

struct DockStrip: View {
    @ObservedObject var feature: DockFeatureModel
    @ObservedObject var preferences: DockPreferences
    @ObservedObject var applications: DockApplicationStore
    @ObservedObject var trash: DockTrashModel
    @ObservedObject var accessibility: DockAccessibilityMonitor
    @ObservedObject var downloads: DockDownloadProgressModel
    @ObservedObject var loginItems: DockLoginItems
    let model: NotchViewModel
    @ObservedObject var modules: AppModuleStore
    let interactionChanged: (Bool) -> Void
    let hoverChanged: (Bool) -> Void
    @Environment(\.accessibilityReduceTransparency) var reduceTransparency
    @Environment(\.accessibilityReduceMotion) var reduceMotion
    @State var trashTargeted = false
    @State var downloadsTargeted = false
    @State var shownError: String?
    @State var expandedID: String?
    @State var previewPath: String?
    @State var dragID: String?
    @State var dropTarget: String?
    @State var groupTarget: String?
    @State var dwell: Task<Void, Never>?
    @State var springTask: Task<Void, Never>?
    @State var springKey: String?
    @State var folderDropTarget: String?
    @State var previewTask: Task<Void, Never>?
    @State var previewDismissTask: Task<Void, Never>?
    @State var interactionIDs = Set<String>()
    @State var dragWatch: Task<Void, Never>?
    /// Pinned order while one of its items is dragged; the gap follows the pointer.
    @State var liveOrder: [String]?
    /// Gap opened for an application or file arriving from outside the pinned list.
    @State var insertion: DockInsertion?

    var cell: CGFloat { DockLayout.cellWidth(scale: preferences.scale) }
    var spacing: CGFloat { DockLayout.spacing(scale: preferences.scale) }
    var logicalHeight: CGFloat { DockLayout.contentHeight(showLabels: preferences.showAppLabels) }
    var height: CGFloat { logicalHeight * preferences.scale }
    var running: [DockRunningApplication] { feature.unpinnedApplications }
    var recent: [DockRecentApplication] { feature.recentApplications }
    var vertical: Bool { preferences.position.isVertical }
    var edge: Edge { feature.popoverEdge }

    var reorderAnimation: Animation? {
        reduceMotion ? nil : .spring(response: 0.28, dampingFraction: 0.82)
    }

    /// The strip side facing the screen interior, where the panel has headroom.
    private var headroomEdge: Edge.Set {
        switch preferences.position {
        case .bottom: .top
        case .left: .trailing
        case .right: .leading
        }
    }

    private var displayedItems: [DockElement] {
        guard let liveOrder else { return preferences.items }
        let byID = Dictionary(preferences.items.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let ordered = liveOrder.compactMap { byID[$0] }
        return ordered.count == preferences.items.count ? ordered : preferences.items
    }

    private var axis: AnyLayout {
        vertical ? AnyLayout(VStackLayout(spacing: spacing)) : AnyLayout(HStackLayout(spacing: spacing))
    }

    var canShowTitle: Bool {
        previewPath == nil && expandedID == nil && dragID == nil && feature.fan.presentedID == nil
    }

    private var currentError: String? {
        applications.errorMessage ?? trash.errorMessage ?? loginItems.errorMessage ?? feature.errorMessage
    }

    private var separator: some View {
        ObsidianDivider(axis: vertical ? .horizontal : .vertical, length: 30)
    }

    private func context(for item: DockElement) -> DockIntegrationContext {
        DockIntegrationContext(model: model, preferences: preferences, interactionChanged: interaction("integration:\(item.id)"),
                               openLauncher: feature.openLauncher, openDisplays: feature.openDisplays,
                               popoverEdge: edge, surfaceGeneration: feature.surfaceGeneration,
                               openSpeedTest: feature.openSpeedTest,
                               openMacCleaner: feature.openMacCleaner)
    }

    var body: some View {
        axis {
            ScrollView(vertical ? .vertical : .horizontal, showsIndicators: false) {
                axis {
                    ForEach(displayedItems) { item in pinnedCell(item) }
                    if !preferences.items.isEmpty, !running.isEmpty || !recent.isEmpty { separator }
                    ForEach(running) { app in
                        otherApplicationCell(path: app.path, title: app.title)
                            .transition(.scale(scale: 0.72).combined(with: .opacity))
                    }
                    ForEach(recent) { app in
                        otherApplicationCell(path: app.path, title: app.title)
                            .transition(.scale(scale: 0.72).combined(with: .opacity))
                    }
                }.padding(vertical ? .vertical : .horizontal, 3)
                    .padding(vertical ? .horizontal : .vertical, DockLayout.basePadding * preferences.scale)
                    .animation(reorderAnimation, value: liveOrder)
                    .animation(reorderAnimation, value: insertion)
                    .animation(reorderAnimation, value: running.map(\.path))
                    .animation(reorderAnimation, value: recent.map(\.path))
            }
            // Icons may bounce or magnify into the panel's headroom; only the scroll axis clips.
            .scrollClipDisabled()
            .mask {
                Rectangle().padding(headroomEdge, -DockLayout.headroom(scale: preferences.scale))
            }
            if feature.trailingCellCount > 0 {
                separator
                if let handoff = feature.handoff {
                    trailingCell { handoffCell(handoff) }
                        .transition(.scale(scale: 0.72).combined(with: .opacity))
                }
                ForEach(feature.minimizedWindows) { window in
                    trailingCell { minimizedCell(window) }
                        .transition(.scale(scale: 0.72).combined(with: .opacity))
                }
                if preferences.showDownloads { trailingCell { downloadsCell } }
                if preferences.showTrash { trailingCell { trashCell } }
            }
        }.padding(vertical ? .vertical : .horizontal, DockLayout.basePadding * preferences.scale)
            .animation(reorderAnimation, value: feature.minimizedWindows.map(\.id))
            .animation(reorderAnimation, value: feature.handoff != nil)
            .frame(width: vertical ? DockLayout.verticalThickness(scale: preferences.scale) : nil,
                   height: vertical ? nil : DockLayout.height(scale: preferences.scale, showLabels: preferences.showAppLabels))
            .background {
                ObsidianGlassSurface(
                    cornerRadius: 22,
                    tintOpacity: max(0.32, preferences.opacity * 0.68)
                )
                .shadow(color: .black.opacity(0.30), radius: 4.5, y: 1.5)
            }
            .foregroundStyle(ObsidianTheme.textPrimary).preferredColorScheme(.dark)
            .onHover { hoverChanged($0) }
            .contextMenu { dockStripMenu }
            .dockPopover(isPresented: Binding(get: { shownError != nil }, set: { if !$0 { shownError = nil } }),
                         arrowEdge: edge) {
                Text(shownError ?? "").font(.system(size: 12)).padding(12).frame(maxWidth: 320)
            }
            .onChange(of: currentError) { _, message in
                shownError = message
                guard let message else { return }
                Task { @MainActor in
                    try? await Task.sleep(for: .seconds(4))
                    if shownError == message { shownError = nil }
                }
            }
            .onChange(of: feature.surfaceGeneration) { _, _ in closeSurfaces() }
            .onChange(of: preferences.activeProfileID) { _, _ in feature.closeSurfaces(); closeSurfaces() }
            .onChange(of: preferences.position) { _, _ in closeSurfaces() }
            .onExitCommand { closeSurfaces() }
            .onDisappear { closeSurfaces(); interactionIDs.removeAll(); interactionChanged(false) }
    }

    private func pinnedCell(_ item: DockElement) -> some View {
        let length = DockLayout.width(span: feature.effectiveElement(item).span, scale: preferences.scale)
        let gap = cell + spacing
        let leading = insertion == DockInsertion(id: item.id, after: false) ? gap : 0
        let trailing = insertion == DockInsertion(id: item.id, after: true) ? gap : 0
        let isGap = liveOrder != nil && dragID == item.id
        return element(feature.effectiveElement(item))
            .opacity(isGap ? 0 : 1)
            .frame(width: length / preferences.scale, height: logicalHeight)
            .scaleEffect(preferences.scale)
            .frame(width: length, height: height)
            .modifier(DockHoverTitle(title: item.title, position: preferences.position,
                                     enabled: item.applicationPath != nil && canShowTitle,
                                     generation: feature.surfaceGeneration))
            .dockPopover(isPresented: previewBinding(item.applicationPath), arrowEdge: edge) {
                if let path = item.applicationPath { windowPreview(path: path, title: item.title) }
            }
            .scaleEffect(groupTarget == item.id ? 1.12 : 1)
            .background {
                RoundedRectangle(cornerRadius: 12)
                    .fill(.white.opacity(groupTarget == item.id ? 0.16 : 0))
            }
            .animation(reorderAnimation, value: groupTarget)
            .padding(vertical ? .top : .leading, leading)
            .padding(vertical ? .bottom : .trailing, trailing)
            .contentShape(Rectangle())
            .onDrag { beginDrag(item.id) }
            .onDrop(of: [.utf8PlainText, .fileURL], delegate: DockElementDropDelegate(
                item: item, length: vertical ? height : length, vertical: vertical,
                preferences: preferences, applications: applications,
                dragID: $dragID, dropTarget: $dropTarget, groupTarget: $groupTarget,
                liveOrder: $liveOrder, insertion: $insertion, leadingInset: leading,
                commitLiveOrder: commitLiveOrder,
                dwell: $dwell, expand: { expandedID = item.id; previewPath = nil },
                interactionChanged: interaction("drag"), receiveFiles: feature.receiveFiles,
                spring: { spring(item) }))
            .contextMenu { itemMenu(item) }
    }

    private func otherApplicationCell(path: String, title: String) -> some View {
        appIcon(path: path, title: title, id: "running:\(path)")
            .frame(width: DockLayout.baseCellWidth, height: logicalHeight)
            .scaleEffect(preferences.scale)
            .frame(width: cell, height: height)
            .modifier(DockHoverTitle(title: title, position: preferences.position, enabled: canShowTitle,
                                     generation: feature.surfaceGeneration))
            .dockPopover(isPresented: previewBinding(path), arrowEdge: edge) {
                windowPreview(path: path, title: title)
            }
            .onDrag { beginDrag("running:\(path)") }
            .contextMenu { appMenu(path: path, pinnedID: nil) }
            .onDrop(of: [.fileURL], isTargeted: Binding(get: { springKey == "running:\(path)" }, set: { targeted in
                springTargetChanged("running:\(path)", targeted: targeted) { applications.springOpen(path: path) }
            })) { providers in openFiles(providers, path: path) }
    }

    @ViewBuilder private func element(_ item: DockElement) -> some View {
        switch item.kind {
        case .app:
            appIcon(path: item.applicationPath ?? "", title: item.title, id: item.id)
        case .folder:
            DockFolderIcon(element: item, applications: applications,
                           magnification: dragID == nil ? preferences.magnification : 0,
                           position: preferences.position)
                .frame(width: DockLayout.iconSize, height: DockLayout.iconSize)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .dockTapTarget(item.title) { toggleExpansion(item.id) }.help(item.title)
                .dockPopover(isPresented: expansion(item.id), arrowEdge: edge) { folder(item) }
        case .stack:
            DockActionWidget(symbol: "folder.fill", title: item.title) {
                openStack(item, sort: stackBinding("sort", item: item, fallback: DockStackSort.modified).wrappedValue,
                          style: stackBinding("style", item: item, fallback: DockStackStyle.automatic).wrappedValue)
            }
                .background(DockAnchorView(id: item.id, registry: feature.anchors))
                .dockPopover(isPresented: expansion(item.id), arrowEdge: edge) {
                    DockStackSurface(provider: feature.stacks, preferences: preferences,
                                     element: item, interactionChanged: interaction("stack"))
                }
        case .integration:
            if let entry = DockIntegrationRegistry.integration(item.integrationID) {
                if entry.isAvailable(model) { entry.content(item, context(for: item)).id("\(item.id):\(feature.surfaceGeneration)") }
                else {
                    VStack(spacing: 5) {
                        Image(systemName: entry.symbol).font(.system(size: 20))
                        if item.span > 1 { Text("Модуль выключен").font(.system(size: 9)) }
                    }.foregroundStyle(.white.opacity(0.3)).help("\(entry.title): модуль выключен")
                }
            }
        }
    }

    private func appIcon(path: String, title: String, id: String, inFolder: Bool = false) -> some View {
        let launching = preferences.animateLaunch && applications.launching.contains(path)
        return DockApplicationIcon(applications: applications, path: path, title: title,
                                   magnification: dragID == nil ? preferences.magnification : 0,
                                   showsLabel: preferences.showAppLabels && !inFolder,
                                   badge: preferences.showBadges ? accessibility.badges[path] : nil,
                                   isLaunching: launching, dimsHidden: preferences.dimHiddenApplications,
                                   position: preferences.position) {
            activate(path: path)
        }
        .onHover { hovered in
            previewTask?.cancel(); previewDismissTask?.cancel()
            if !hovered, previewPath == path { schedulePreviewDismissal(); return }
            guard hovered, preferences.previewEnabled, dragID == nil,
                  applications.running.contains(where: { $0.path == path }) else { return }
            previewTask = Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(650))
                guard !Task.isCancelled else { return }
                if !inFolder { expandedID = nil }
                previewPath = path
            }
        }
    }

    private func folder(_ original: DockElement) -> some View {
        DockFolderSurface(preferences: preferences, element: original, isDropTargeted: folderDropTarget == original.id,
                          interactionChanged: interaction("folder")) { child in
            VStack(spacing: 5) {
                appIcon(path: child.applicationPath ?? "", title: child.title, id: child.id, inFolder: true).frame(width: 64, height: 57)
                Text(child.title).font(.system(size: 10)).lineLimit(2).multilineTextAlignment(.center)
            }.frame(width: 72, height: 83)
                .dockPopover(isPresented: previewBinding(child.applicationPath)) {
                    if let path = child.applicationPath { windowPreview(path: path, title: child.title) }
                }
                .onDrag { beginDrag(child.id) }
                .onDrop(of: [.utf8PlainText, .fileURL], delegate: DockElementDropDelegate(
                    item: child, length: 72, vertical: false, preferences: preferences, applications: applications,
                    dragID: $dragID, dropTarget: $dropTarget, groupTarget: $groupTarget,
                    liveOrder: .constant(nil), insertion: .constant(nil), leadingInset: 0,
                    commitLiveOrder: { _ in },
                    dwell: $dwell, expand: {}, interactionChanged: interaction("drag"),
                    receiveFiles: feature.receiveFiles, insideFolder: true))
                .contextMenu {
                    Button("Вернуть в Dock") { preferences.moveOutOfFolder(child.id) }
                    Button("Убрать") { preferences.remove(id: child.id) }
                }
        }
        .onDrop(of: [.utf8PlainText, .fileURL], delegate: DockFolderDropDelegate(
            folderID: original.id, preferences: preferences, dragID: $dragID, targeted: $folderDropTarget,
            liveOrder: $liveOrder, insertion: $insertion, groupTarget: $groupTarget, dwell: $dwell,
            interactionChanged: interaction("drag")))
    }
}
