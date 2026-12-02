import SwiftUI

struct CompactNotch: View {
    @ObservedObject var model: NotchViewModel
    @ObservedObject var visualSettings: NotchVisualSettings
    @ObservedObject var customizationSettings: NotchCustomizationSettings
    @ObservedObject private var gestureSettings = NotchGestureSettings.shared
    let layoutMetrics: NotchLayoutMetrics
    let compactHeight: CGFloat
    let onExpand: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var presentedMascotNotice: CompactMascotNotice?
    @State private var mascotPresentationTask: Task<Void, Never>?
    @State private var volumeFeedback: NotchVolumeAdjustmentResult?
    @State private var volumeFeedbackTask: Task<Void, Never>?

    private var isPlaying: Bool {
        model.modules.isEnabled(.music)
            && model.nowPlayingSnapshot?.playbackState.isPlaying == true
    }

    private var usesWideLayout: Bool {
        model.compactMeetingReminder != nil
            || model.compactTimer != nil
            || model.hasCompactLiveActivity
            || showsMusicIndicator
            || showsQuotaIndicator
    }

    private var showsMusicIndicator: Bool {
        customizationSettings.showsMusicIndicator
            && model.modules.isEnabled(.music)
            && isPlaying
    }

    private var showsQuotaIndicator: Bool {
        guard customizationSettings.showsQuotaIndicator,
              model.modules.isEnabled(.quotas),
              model.compactQuotaDisplayMode == .top else { return false }
        return isPlaying || customizationSettings.showsQuotaWhenIdle
    }

    private var mascotNotice: CompactMascotNotice? {
        model.compactMascotNotice
    }

    private var primaryLiveActivity: LiveActivity? {
        model.primaryLiveActivity
    }

    private var baseCompactSize: CGSize {
        layoutMetrics.compactSize(
            isPlaying: usesWideLayout,
            compactHeight: compactHeight,
            isHovered: model.isCompactHovered
        )
    }

    private var compactSize: CGSize {
        layoutMetrics.compactSize(
            isPlaying: usesWideLayout,
            compactHeight: compactHeight,
            showsAgentMascot: mascotNotice != nil,
            isHovered: model.isCompactHovered
        )
    }

    private var leadingMascotExtension: CGFloat {
        mascotNotice == nil ? 0 : NotchLayout.compactAgentMascotLaneWidth
    }

    private var mascotLayoutAnimation: Animation {
        NotchMotion.compactResizeAnimation(reduceMotion: reduceMotion)
    }

    private var mascotContentAnimation: Animation {
        reduceMotion ? .linear(duration: 0.01) : .easeOut(duration: 0.18)
    }

    var body: some View {
        ZStack(alignment: .top) {
            compactSurface

            HStack(spacing: 0) {
                CompactNotchActivitySlot(
                    model: model,
                    layoutMetrics: layoutMetrics,
                    compactHeight: compactHeight,
                    baseCompactSize: baseCompactSize,
                    leadingMascotExtension: leadingMascotExtension,
                    usesWideLayout: usesWideLayout,
                    showsMusicIndicator: showsMusicIndicator,
                    showsQuotaIndicator: showsQuotaIndicator,
                    reduceMotion: reduceMotion,
                    gesturePreferences: gestureSettings.preferences,
                    volumeFeedback: volumeFeedback,
                    onOpenDefault: openCompactContent,
                    onDoubleClick: performGestureAction,
                    onVolume: showVolumeFeedback
                )
                .frame(
                    width: baseCompactSize.width + leadingMascotExtension,
                    height: baseCompactSize.height,
                    alignment: .topTrailing
                )

                if let presentedMascotNotice {
                    Button(action: { model.openCompactMascotNotice(presentedMascotNotice) }) {
                        mascotView(for: presentedMascotNotice)
                            .frame(width: 46, height: 52)
                    }
                    .buttonStyle(NotchButtonStyle())
                    .frame(
                        width: NotchLayout.compactAgentMascotLaneWidth,
                        height: compactSize.height,
                        alignment: .top
                    )
                    .accessibilityLabel(
                        accessibilityLabel(for: presentedMascotNotice)
                    )
                    .accessibilityHint("Открывает связанную панель")
                    .transition(
                        .scale(scale: 0.25, anchor: .topLeading)
                            .combined(with: .opacity)
                    )
                } else if mascotNotice != nil {
                    Color.clear
                        .frame(
                            width: NotchLayout.compactAgentMascotLaneWidth,
                            height: compactSize.height
                        )
                        .allowsHitTesting(false)
                }
            }
        }
        .frame(
            width: compactSize.width,
            height: compactSize.height,
            alignment: .top
        )
        .animation(mascotLayoutAnimation, value: mascotNotice?.id)
        .onAppear {
            scheduleMascotPresentation(for: mascotNotice)
        }
        .onChange(of: model.compactMascotPresentation?.id) { _, _ in
            scheduleMascotPresentation(for: mascotNotice)
        }
        .onChange(of: mascotNotice) { _, notice in
            if presentedMascotNotice != nil, notice != nil {
                presentedMascotNotice = notice
            }
        }
        .onDisappear {
            mascotPresentationTask?.cancel()
            mascotPresentationTask = nil
            volumeFeedbackTask?.cancel()
            volumeFeedbackTask = nil
        }
    }

    private func scheduleMascotPresentation(for notice: CompactMascotNotice?) {
        mascotPresentationTask?.cancel()
        mascotPresentationTask = nil

        guard notice != nil else {
            withAnimation(mascotContentAnimation) {
                presentedMascotNotice = nil
            }
            return
        }

        presentedMascotNotice = nil
        let presentationID = model.compactMascotPresentation?.id
        mascotPresentationTask = Task { @MainActor in
            let delay = reduceMotion ? 0.02 : NotchMotion.compactResizeDuration + 0.04
            try? await Task.sleep(for: .seconds(delay))
            guard Task.isCancelled == false,
                  model.compactMascotPresentation?.id == presentationID,
                  let latestNotice = model.compactMascotNotice else { return }

            withAnimation(mascotContentAnimation) {
                presentedMascotNotice = latestNotice
            }
            mascotPresentationTask = nil
        }
    }

    private var compactSurface: some View {
        Color.clear
            .frame(
                width: compactSize.width,
                height: mascotNotice == nil
                    ? compactHeight + (model.isCompactHovered ? 6 : 0)
                    : compactSize.height
            )
            .clipShape(
                UnevenRoundedRectangle(
                    cornerRadii: RectangleCornerRadii(
                        topLeading: 0,
                        bottomLeading: NotchLayout.compactBottomRadius,
                        bottomTrailing: NotchLayout.compactBottomRadius,
                        topTrailing: 0
                    ),
                    style: .continuous
                )
            )
            .overlay {
                CompactQuotaBorder(
                    remainingRatio: showsQuotaIndicator
                        ? model.compactWeeklyRemainingRatio
                        : nil,
                    lineColor: visualSettings.lineColor,
                    lineGradientColor: visualSettings.lineGradientColor,
                    lineMode: visualSettings.lineMode,
                    showsLine: visualSettings.showsLine,
                    pulsesLine: visualSettings.pulsesLine,
                    pulseIntensity: visualSettings.pulseIntensity,
                    pulseSpeed: visualSettings.pulseSpeed,
                    reduceMotion: reduceMotion
                )
            }
            .compositingGroup()
            .animation(
                reduceMotion ? .linear(duration: 0.01) : .easeInOut(duration: 0.30),
                value: usesWideLayout
            )
            .animation(
                reduceMotion ? .linear(duration: 0.01) : .easeInOut(duration: 0.24),
                value: compactHeight
            )
            .allowsHitTesting(false)
    }

    private func mascotView(for notice: CompactMascotNotice) -> some View {
        CompactNoticeMascot(notice: notice)
    }

    private func accessibilityLabel(for notice: CompactMascotNotice) -> String {
        switch notice {
        case .agent(let signal):
            return "\(signal.kind.compactMascotAccessibilityLabel). Открыть AI-сессии"
        case .live(let activity):
            return "\(activity.title). \(activity.detail ?? "Системное событие"). Открыть Live"
        }
    }

    private func openCompactContent() {
        if model.selectedCompactActivity == .music {
            model.selectPanel(.music)
            model.isExpanded = true
        } else if primaryLiveActivity != nil {
            model.prepareToOpenPrimaryLiveActivity()
            model.isExpanded = true
        }
        onExpand()
    }

    private func performGestureAction(_ action: NotchDoubleClickAction) {
        switch action {
        case .disabled: break
        case .playPause: model.nowPlayingTogglePlayPause()
        case .nextTrack: model.nowPlayingNextTrack()
        case .previousTrack: model.nowPlayingPreviousTrack()
        }
    }

    private func showVolumeFeedback(_ result: NotchVolumeAdjustmentResult) {
        volumeFeedback = result
        volumeFeedbackTask?.cancel()
        volumeFeedbackTask = Task { @MainActor in
            do { try await Task.sleep(for: .seconds(1.5)) } catch { return }
            volumeFeedback = nil
        }
    }
}
