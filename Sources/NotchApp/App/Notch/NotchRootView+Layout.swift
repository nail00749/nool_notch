import SwiftUI

extension NotchRootView {
    private var isCompactPlaybackActive: Bool {
        model.modules.isEnabled(.music)
            && model.nowPlayingSnapshot?.playbackState.isPlaying == true
    }

    var usesWideCompactLayout: Bool {
        model.compactMeetingReminder != nil
            || model.compactTimer != nil
            || model.hasCompactLiveActivity
            || (isCompactPlaybackActive && customizationSettings.showsMusicIndicator)
            || showsCompactQuotaIndicator
    }

    private var showsCompactQuotaIndicator: Bool {
        customizationSettings.showsQuotaIndicator
            && model.modules.isEnabled(.quotas)
            && model.compactQuotaDisplayMode == .top
            && (isCompactPlaybackActive || customizationSettings.showsQuotaWhenIdle)
    }

    var compactHeight: CGFloat {
        displaySettings.effectiveCompactHeight(fallback: visualSettings.compactHeight)
    }

    var layoutMetrics: NotchLayoutMetrics { displaySettings.activeMetrics }

    var currentSize: CGSize {
        NotchWindowSizingPolicy.panelSize(
            metrics: layoutMetrics,
            isExpanded: model.isExpanded,
            selectedPanel: model.selectedPanel,
            calendarViewMode: model.calendarViewMode,
            isShowingSettings: false,
            compactHeight: compactHeight,
            isPlaying: usesWideCompactLayout,
            showsAgentMascot: model.compactMascotNotice != nil,
            isHovered: model.isCompactHovered,
            expandedWidth: customizationSettings.expandedWidth,
            maxExpandedHeight: customizationSettings.maxExpandedHeight,
            hasSideControls: customizationSettings.quickActions.contains { $0.placement != .bottom },
            activeUtility: model.activeUtility,
            isArrangingDisplays: model.displays.isArranging
        )
    }

    var surfaceShape: NotchSurfaceShape {
        let compactSize = NotchWindowSizingPolicy.compactInteractionSize(
            metrics: layoutMetrics,
            isPlaying: usesWideCompactLayout,
            compactHeight: compactHeight,
            showsAgentMascot: model.compactMascotNotice != nil,
            isHovered: model.isCompactHovered
        )
        let surfaceHeight = model.compactMascotNotice == nil
            ? compactHeight + (model.isCompactHovered ? 6 : 0)
            : compactSize.height - NotchLayout.compactHoverBottomPadding
        let expandedSize = NotchWindowSizingPolicy.size(
            metrics: layoutMetrics, isExpanded: true,
            selectedPanel: model.selectedPanel, calendarViewMode: model.calendarViewMode,
            isShowingSettings: false,
            expandedWidth: customizationSettings.expandedWidth,
            maxExpandedHeight: customizationSettings.maxExpandedHeight,
            activeUtility: model.activeUtility,
            isArrangingDisplays: model.displays.isArranging
        )
        return NotchSurfaceShape(
            compactWindowSize: compactSize,
            compactSurfaceHeight: surfaceHeight,
            expandedHeight: expandedSize.height,
            expandedSurfaceWidth: expandedSize.width,
            holdsExpandedShape: model.isExpanded && model.expansionSurfaceSettled
        )
    }

    var playbackSignal: String {
        guard let snapshot = model.nowPlayingSnapshot else { return "none" }
        return "\(snapshot.id)|\(snapshot.playbackState)"
    }
}
