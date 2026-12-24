import AppKit
import SwiftUI

struct ExpandedNotch: View {
    @ObservedObject var model: NotchViewModel
    let layoutMetrics: NotchLayoutMetrics
    @ObservedObject var customizationSettings: NotchCustomizationSettings
    let showsSettingsMascot: Bool
    let onToggleMirror: () -> Void
    let onToggleCleaningMode: () -> Void
    let onOpenSettings: (NotchSettingsSection) -> Void
    let onQuickAction: (NotchQuickActionID) -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var swipeTranslation: CGFloat = 0
    @State private var hasPreparedNeighbors = false

    private var carouselAnimation: Animation {
        NotchMotion.panelAnimation(reduceMotion: reduceMotion)
    }

    private var expandedSize: CGSize {
        NotchWindowSizingPolicy.size(
            metrics: layoutMetrics,
            isExpanded: true,
            selectedPanel: model.selectedPanel,
            calendarViewMode: model.calendarViewMode,
            isShowingSettings: false,
            expandedWidth: customizationSettings.expandedWidth,
            maxExpandedHeight: customizationSettings.maxExpandedHeight,
            activeUtility: model.activeUtility,
            isArrangingDisplays: model.displays.isArranging
        )
    }

    private var headerTitle: String {
        model.activeUtility?.title ?? (model.visiblePanels.isEmpty ? "Модули" : model.selectedPanel.title)
    }

    private var recognizeTextAction: (([URL]) -> Void)? {
        guard model.modules.isEnabled(.textRecognition) else { return nil }
        return { model.recognizeText($0) }
    }

    var body: some View {
        VStack(spacing: 0) {
            ExpandedNotchHeader(
                title: headerTitle,
                physicalNotchSize: layoutMetrics.physicalNotchSize,
                sideWingWidth: layoutMetrics.expandedHeaderWingWidth(
                    width: customizationSettings.expandedWidth
                ),
                showsMascot: showsSettingsMascot,
                isPinned: model.isExpansionPinned,
                onToggleMirror: onToggleMirror,
                onToggleCleaningMode: onToggleCleaningMode,
                onTogglePin: model.toggleExpansionPin,
                onShowSettings: { onOpenSettings(.general) }
            )

            ExpandedNotchNavigationBar(
                model: model,
                onSelectPanel: selectPanel
            )
            .padding(.horizontal, 16)
            .padding(.bottom, 5)
            .overlay(alignment: .bottom) {
                Rectangle().fill(NotchPalette.separator)
                    .frame(height: 1)
                    .padding(.horizontal, 20)
                    .allowsHitTesting(false)
            }
            .padding(.bottom, 4)

            mainContent
                .padding(.horizontal, NotchLayout.expandedTopEarRadius)
                .frame(maxWidth: .infinity, maxHeight: .infinity)

            if !customizationSettings.actions(at: .bottom).isEmpty {
                bottomQuickActions
            }

            ExpandedNotchFooter(model: model)
                .font(.system(size: 10, weight: .medium, design: .default))
                .foregroundStyle(NotchPalette.muted)
                .padding(.horizontal, 22)
                .padding(.top, 7)
                .padding(.bottom, 9)
                .overlay(alignment: .top) {
                    Rectangle().fill(NotchPalette.separator)
                        .frame(height: 1)
                        .padding(.horizontal, 20)
                        .allowsHitTesting(false)
                }
        }
        .frame(width: expandedSize.width, height: expandedSize.height)

        // Adjacent pages are mounted only when a swipe or tab selection needs
        // them. Opening the notch must not start hidden panels' onAppear work.
        .contentShape(Rectangle())
    }

    @ViewBuilder
    private var mainContent: some View {
        if model.activeUtility == .recentCaptures {
            recentCapturesContent
        } else if model.activeUtility == .scratchpad {
            ScratchpadPanel(
                store: model.scratchpad,
                onExportPresentationChange: { presented in
                    if presented { model.transientSurfaceDidPresent(.scratchpadExport) }
                    else { model.transientSurfaceDidDisappear(.scratchpadExport) }
                },
                dismissalRequest: model.transientSurfaceDismissalRequest
            )
        } else if model.activeUtility == .overview {
            NotchOverviewPanel(model: model, onOpenSettings: { onOpenSettings(.modules) })
        } else if model.activeUtility == .search {
            UnifiedSearchPanel(model: model)
        } else if model.activeUtility == .files {
            FileShelfPanel(
                store: model.fileShelfStore,
                onChooseFiles: model.chooseShelfFiles,
                onProcessFiles: model.openFileActions,
                onRecognizeText: recognizeTextAction,
                onPreviewDocx: model.previewDocx,
                onPreviewData: model.previewData
            )
        } else if model.visiblePanels.isEmpty {
            emptyModulesState
        } else {
            SwipeCarousel(
                items: model.visiblePanels,
                selection: model.selectedPanel,
                translation: swipeTranslation,
                retainedRadius: hasPreparedNeighbors ? 1 : 0
            ) { panel in panelPage(panel) }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background {
                HorizontalSwipeMonitor(
                    onChanged: updateSwipe,
                    onThresholdReached: commitSwipe,
                    onEnded: finishSwipe
                )
            }
        }
    }

    private var recentCapturesContent: some View {
        RecentCapturesPanel(
            store: model.recentCaptures,
            onAddToShelf: addCaptureToShelf,
            onFolderPickerPresentationChange: { presented in
                if presented { model.transientSurfaceDidPresent(.recentCapturesFolderPicker) }
                else { model.transientSurfaceDidDisappear(.recentCapturesFolderPicker) }
            },
            dismissalRequest: model.transientSurfaceDismissalRequest
        )
        .padding(.horizontal, 22)
        .padding(.top, 4)
    }

    private var addCaptureToShelf: ((URL) -> Void)? {
        guard model.modules.isEnabled(.fileShelf) else { return nil }
        return { model.addRecentCaptureToShelf($0) }
    }

    private var emptyModulesState: some View {
        VStack(spacing: 12) {
            Image(systemName: "square.grid.2x2")
                .font(.system(size: 28, weight: .light))
                .foregroundStyle(NotchPalette.secondary)
            Text("Выберите модули для чёлки")
                .font(.system(size: 14, weight: .semibold))
            Text("Включить панели можно в настройках NooL App.")
                .font(.system(size: 11))
                .foregroundStyle(NotchPalette.secondary)
            Button("Открыть модули") { onOpenSettings(.modules) }
                .buttonStyle(NotchButtonStyle())
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    @ViewBuilder
    private func panelPage(_ panel: PanelID) -> some View {
        switch panel {
        case .ai:
            AIPanel(model: model)
        case .live:
            LiveActivitiesPanel(model: model)
        case .calendar:
            CalendarPanel(
                model: model,
                onOpenSettings: { onOpenSettings(.calendar) }
            )
        case .music:
            MusicPanel(model: model)
        case .jira:
            JiraPanel(
                model: model,
                onOpenSettings: { onOpenSettings(.jira) }
            )
        case .displays:
            DisplaysPanel(model: model.displays, isActive: model.isExpanded && model.selectedPanel == .displays)
        case .homeAssistant:
            HomeAssistantPanel(
                store: model.homeAssistant,
                onOpenSettings: { onOpenSettings(.homeAssistant) }
            )
        }
    }

    private var bottomQuickActions: some View {
        HStack(spacing: 6) {
            ForEach(customizationSettings.actions(at: .bottom)) { action in
                Button { onQuickAction(action.action) } label: {
                    Label(action.title, systemImage: action.iconName)
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(NotchPalette.text)
                        .lineLimit(1)
                        .frame(maxWidth: .infinity, minHeight: 28)
                        .background(
                            NotchPalette.raised,
                            in: RoundedRectangle(cornerRadius: 8.5, style: .continuous)
                        )
                        .overlay {
                            RoundedRectangle(cornerRadius: 8.5, style: .continuous)
                                .strokeBorder(NotchPalette.border, lineWidth: 0.75)
                        }
                }
                .buttonStyle(NotchButtonStyle())
                .help(action.title)
            }
        }
        .padding(.horizontal, 20)
        .padding(.top, 4)
        .padding(.bottom, 2)
    }

    private func selectPanel(_ panel: PanelID) {
        guard panel != model.selectedPanel || model.activeUtility != nil else { return }
        hasPreparedNeighbors = true
        withAnimation(carouselAnimation) {
            swipeTranslation = 0
            model.selectPanel(panel)
        }
    }

    private func updateSwipe(_ distance: CGFloat) {
        guard reduceMotion == false else { return }
        hasPreparedNeighbors = true
        let direction: HorizontalSwipeDirection = distance > 0 ? .next : .previous
        let resistance: CGFloat = targetPanel(direction) == nil ? 0.16 : 1
        var transaction = Transaction(animation: nil)
        transaction.disablesAnimations = true
        withTransaction(transaction) {
            swipeTranslation = -distance * resistance
        }
    }

    private func finishSwipe(_ direction: HorizontalSwipeDirection?) {
        guard let direction, let target = targetPanel(direction) else {
            withAnimation(carouselAnimation) {
                swipeTranslation = 0
            }
            return
        }

        withAnimation(carouselAnimation) {
            swipeTranslation = 0
            model.selectPanel(target)
        }
    }

    private func commitSwipe(_ direction: HorizontalSwipeDirection) -> Bool {
        guard targetPanel(direction) != nil else { return false }
        model.acknowledgePanelSwipe()
        NotchHaptics.selectionChanged()
        return true
    }

    private func targetPanel(_ direction: HorizontalSwipeDirection) -> PanelID? {
        let panels = model.visiblePanels
        guard let currentIndex = panels.firstIndex(of: model.selectedPanel) else { return nil }

        let nextIndex = direction == .next ? currentIndex + 1 : currentIndex - 1
        guard panels.indices.contains(nextIndex) else { return nil }
        return panels[nextIndex]
    }
}

private struct PlaceholderPanel: View {
    let icon: String
    let title: String
    let detail: String

    var body: some View {
        VStack(spacing: 13) {
            Image(systemName: icon)
                .font(.system(size: 27, weight: .light))
                .foregroundStyle(Color.signalMint)
            Text(title)
                .font(.system(size: 17, weight: .semibold, design: .default))
                .foregroundStyle(NotchPalette.text)
            Text(detail)
                .font(.system(size: 11, weight: .medium, design: .default))
                .foregroundStyle(NotchPalette.text.opacity(0.42))
                .multilineTextAlignment(.center)
                .frame(maxWidth: 250)
        }
        .padding(20)
    }
}
