import AppKit
import SwiftUI
import UniformTypeIdentifiers

struct NotchTransitionStack<Content: View>: View {
    @ViewBuilder let content: Content

    init(@ViewBuilder content: () -> Content) {
        self.content = content()
    }

    var body: some View {
        GeometryReader { geometry in
            ZStack(alignment: .top) {
                content
            }
            .frame(width: geometry.size.width, height: geometry.size.height, alignment: .top)
            // AppKit supplies each intermediate frame; do not interpolate it again.
            .animation(nil, value: geometry.size)
        }
    }
}

struct NotchRootView: View {
    @ObservedObject var model: NotchViewModel
    @ObservedObject var presentation: NotchWindowPresentation
    @ObservedObject var visualSettings: NotchVisualSettings
    @ObservedObject var displaySettings: NotchDisplaySettings
    @ObservedObject var customizationSettings: NotchCustomizationSettings
    @ObservedObject private var gestureInteraction = NotchGestureInteraction.shared
    let onToggleMirror: () -> Void
    let onToggleCleaningMode: () -> Void
    let onOpenSettings: (NotchSettingsSection) -> Void
    let onLayoutChange: (_ isExpanded: Bool, _ reduceMotion: Bool) -> Void
    var onKeyboardFocusChange: (Bool) -> Void = { _ in }

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var expansionStartedAt: Date?

    private var surfaceContent: some View {
        NotchTransitionStack {
            if presentation.mountsExpandedContent {
                ExpandedNotch(
                    model: model,
                    layoutMetrics: layoutMetrics,
                    customizationSettings: customizationSettings,
                    showsSettingsMascot: visualSettings.showsExpandedMascot,
                    onToggleMirror: onToggleMirror,
                    onToggleCleaningMode: onToggleCleaningMode,
                    onOpenSettings: onOpenSettings,
                    onQuickAction: performQuickAction
                )
                .opacity(model.isExpanded ? 1 : 0)
                .allowsHitTesting(model.isExpanded)
                .accessibilityHidden(!model.isExpanded)
                .transition(.identity)
            }
            if !model.isExpanded || !presentation.mountsExpandedContent {
                CompactNotch(
                    model: model,
                    visualSettings: visualSettings,
                    customizationSettings: customizationSettings,
                    layoutMetrics: layoutMetrics,
                    compactHeight: compactHeight,
                    onExpand: { setExpanded(true) }
                )
                .allowsHitTesting(!model.isExpanded)
                .accessibilityHidden(model.isExpanded)
                .transition(.opacity.animation(.easeOut(duration: reduceMotion ? 0.01 : 0.10)))
            }
        }
        .animation(.easeOut(duration: reduceMotion ? 0.01 : 0.12), value: model.isExpanded)
        .clipShape(surfaceShape)
        .overlay(alignment: .top) {
            NotchRootSideControls(
                isExpanded: model.isExpanded,
                layoutMetrics: layoutMetrics,
                customizationSettings: customizationSettings,
                onQuickAction: performQuickAction
            )
        }
        .background {
            // Match the physical camera cutout in both states and during transitions.
            surfaceShape.fill(.black)
        }
        .overlay {
            if model.isExpanded, customizationSettings.showsOutline {
                NotchSurfaceOutlineShape(surfaceShape: surfaceShape, inset: 0.5)
                    .stroke(NotchPalette.outlineGradient, lineWidth: 1)
                    .allowsHitTesting(false)
            }
        }
        .tint(NotchPalette.accent)
        .environment(\.colorScheme, .dark)
        .contentShape(
            NotchRootInteractionShape(
                isExpanded: model.isExpanded,
                expandedSurfaceShape: surfaceShape,
                sideControlsTop: layoutMetrics.physicalNotchSize.height + 18,
                leadingButtonCount: customizationSettings.actions(at: .leading).count,
                trailingButtonCount: customizationSettings.actions(at: .trailing).count,
                excludesLeadingMascotLane: model.isExpanded == false
                    && model.compactMascotNotice != nil
            )
        )
    }

    private func performQuickAction(_ action: NotchQuickActionID) {
        NotchQuickActionDispatcher.perform(
            action,
            model: model,
            onOpenSettings: onOpenSettings
        )
    }

    private var interactiveContent: some View {
        surfaceContent
        .onHover(perform: handleHover)
        .onDrop(of: [UTType.fileURL.identifier], isTargeted: $model.isFileDropTargeted,
                perform: model.acceptShelfDrop)
        .onChange(of: model.isFileDropTargeted) { _, isTargeted in
            if isTargeted { model.openUtility(.files) }
        }
        .onChange(of: model.activeUtility) { previous, utility in
            onLayoutChange(model.isExpanded, reduceMotion)
        }
        .onChange(of: model.requiresNotchKeyboardFocus) { _, needsFocus in
            onKeyboardFocusChange(needsFocus)
        }
    }

    private var lifecycleContent: some View {
        NotchVisualViewport(size: presentation.size) {
            interactiveContent
        }
        .task {
            onLayoutChange(model.isExpanded, reduceMotion)
        }
        .task(id: model.isCompactHovered && !gestureInteraction.isResolvingCompactClick
              ? model.hoverExpansionDelay : -1) {
            let delay = model.hoverExpansionDelay
            guard model.isCompactHovered, !gestureInteraction.isResolvingCompactClick,
                  delay > 0 else { return }
            do {
                try await Task.sleep(for: .seconds(delay))
            } catch {
                return
            }
            guard Task.isCancelled == false,
                  model.isCompactHovered,
                  !gestureInteraction.isResolvingCompactClick,
                  model.isExpanded == false,
                  model.isTransientSurfaceVisible == false,
                  let screenFrame = displaySettings.activeScreenFrame,
                  NotchHoverPolicy.shouldCollapse(
                    pointerLocation: NSEvent.mouseLocation,
                    screenFrame: screenFrame,
                    windowSize: currentSize
                  ) == false else { return }
            setExpanded(true)
        }
    }

    private var layoutContent: some View {
        lifecycleContent
        .onChange(of: model.isExpanded) { _, isExpanded in
            if isExpanded {
                NotchHaptics.notchExpanded()
            } else {
                model.isCompactHovered = false
                expansionStartedAt = nil
            }
            onLayoutChange(isExpanded, reduceMotion)
        }
        .onChange(of: model.isCompactHovered) { _, _ in
            onLayoutChange(model.isExpanded, reduceMotion)
        }
        .onChange(of: model.selectedPanel) { _, _ in
            onLayoutChange(model.isExpanded, reduceMotion)
        }
        .onChange(of: model.calendarViewMode) { _, _ in
            onLayoutChange(model.isExpanded, reduceMotion)
        }
        .onChange(of: model.displays.isArranging) { _, _ in
            onLayoutChange(model.isExpanded, reduceMotion)
        }
    }

    var body: some View {
        layoutContent
        .onChange(of: compactHeight) { _, _ in
            onLayoutChange(model.isExpanded, reduceMotion)
        }
        .onChange(of: displaySettings.activeDisplayID) { _, _ in
            onLayoutChange(model.isExpanded, reduceMotion)
        }
        .onChange(of: model.compactMascotNotice?.id) { _, _ in
            onLayoutChange(model.isExpanded, reduceMotion)
        }
        .onChange(of: model.primaryLiveActivity?.id) { _, _ in
            onLayoutChange(model.isExpanded, reduceMotion)
        }
        .onChange(of: model.compactMeetingReminder?.event.id) { _, _ in
            onLayoutChange(model.isExpanded, reduceMotion)
        }
        .onChange(of: model.usesWideCompactLayout) { _, _ in
            onLayoutChange(model.isExpanded, reduceMotion)
        }
        .onChange(of: model.isTransientSurfaceVisible) { wasVisible, isVisible in
            guard wasVisible, isVisible == false, model.isExpanded else { return }
            if model.completeRequestedCollapse() { return }
            guard let screenFrame = displaySettings.activeScreenFrame,
                  NotchHoverPolicy.shouldCollapse(
                    pointerLocation: NSEvent.mouseLocation,
                    screenFrame: screenFrame,
                    windowSize: currentSize
                  ) else { return }
            setExpanded(false)
        }
        .onChange(of: model.isExpansionPinned) { _, pinned in
            if !pinned, model.isExpanded { setExpanded(false) }
        }
        .onChange(of: playbackSignal) { _, _ in
            onLayoutChange(model.isExpanded, reduceMotion)
        }
    }

    private func setExpanded(_ isExpanded: Bool) {
        guard model.isExpanded != isExpanded else { return }

        if isExpanded {
            model.cancelScheduledCollapse()
            model.prepareDefaultExpansion()
            expansionStartedAt = Date()
        } else {
            let elapsed = expansionStartedAt.map { Date().timeIntervalSince($0) }
            let expandedWindowSize = currentSize
            model.scheduleCollapse(
                after: NotchHoverPolicy.collapseDelay(elapsedSinceExpansion: elapsed),
                onlyIf: {
                    guard let screenFrame = displaySettings.activeScreenFrame else { return true }
                    return NotchHoverPolicy.shouldCollapse(
                        pointerLocation: NSEvent.mouseLocation,
                        screenFrame: screenFrame,
                        windowSize: expandedWindowSize
                    )
                }
            )
            return
        }

        model.isExpanded = isExpanded
    }

    private func handleHover(_ isHovering: Bool) {
        // The outgoing compact view must keep its hover size throughout expansion.
        if model.isExpanded == false {
            if isHovering, model.isCompactHovered == false {
                NotchHaptics.compactHoverEntered()
            }
            model.isCompactHovered = isHovering
        }

        switch NotchHoverPolicy.action(
            isHovering: isHovering,
            isExpanded: model.isExpanded,
            hoverExpansionEnabled: false,
            isContextMenuVisible: model.isTransientSurfaceVisible
        ) {
        case .cancelCollapse:
            model.cancelScheduledCollapse()
        case .scheduleCollapse:
            setExpanded(false)
        case .none:
            break
        }
    }
}
