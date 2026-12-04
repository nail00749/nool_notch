import AppKit
import SwiftUI

struct CompactNotchActivitySlot: View {
    @ObservedObject var model: NotchViewModel
    let layoutMetrics: NotchLayoutMetrics
    let compactHeight: CGFloat
    let baseCompactSize: CGSize
    let leadingMascotExtension: CGFloat
    let usesWideLayout: Bool
    let showsMusicIndicator: Bool
    let showsQuotaIndicator: Bool
    let reduceMotion: Bool
    let gesturePreferences: NotchGesturePreferences
    let volumeFeedback: NotchVolumeAdjustmentResult?
    let onOpenDefault: () -> Void
    let onDoubleClick: (NotchDoubleClickAction) -> Void
    let onVolume: (NotchVolumeAdjustmentResult) -> Void

    var body: some View {
        Group {
            if model.selectedCompactActivity == .meeting, let reminder = model.compactMeetingReminder {
                CompactMeetingReminderView(
                    reminder: reminder,
                    physicalNotchSize: layoutMetrics.physicalNotchSize,
                    onOpenCalendar: model.openReminderCalendar,
                    onJoin: model.openMeetingURL
                )
                .frame(
                    width: baseCompactSize.width,
                    height: compactHeight + (model.isCompactHovered ? 6 : 0)
                )
                .frame(width: baseCompactSize.width + leadingMascotExtension, alignment: .trailing)
            } else if model.selectedCompactActivity == .timer, let timer = model.compactTimer {
                CompactTimerView(
                    timer: timer,
                    physicalNotchSize: layoutMetrics.physicalNotchSize,
                    onOpen: model.openTimer,
                    onToggle: model.timerSource.toggle
                )
                .frame(
                    width: baseCompactSize.width,
                    height: compactHeight + (model.isCompactHovered ? 6 : 0)
                )
                .frame(width: baseCompactSize.width + leadingMascotExtension, alignment: .trailing)
            } else if case .live(let id) = model.selectedCompactActivity,
                      let activity = model.liveActivities.first(where: { $0.id == id }) {
                CompactLiveActivityView(
                    activity: activity,
                    physicalNotchSize: layoutMetrics.physicalNotchSize,
                    onOpen: { model.openPanel(.live) }
                )
                .frame(
                    width: baseCompactSize.width,
                    height: compactHeight + (model.isCompactHovered ? 6 : 0)
                )
                .frame(width: baseCompactSize.width + leadingMascotExtension, alignment: .trailing)
            } else {
                CompactNotchDefaultSlot(
                    model: model,
                    layoutMetrics: layoutMetrics,
                    compactHeight: compactHeight,
                    baseCompactSize: baseCompactSize,
                    leadingMascotExtension: leadingMascotExtension,
                    usesWideLayout: usesWideLayout,
                    showsMusicIndicator: showsMusicIndicator,
                    showsQuotaIndicator: showsQuotaIndicator,
                    reduceMotion: reduceMotion,
                    gesturePreferences: gesturePreferences,
                    volumeFeedback: volumeFeedback,
                    onOpen: onOpenDefault,
                    onDoubleClick: onDoubleClick,
                    onVolume: onVolume
                )
            }
        }
        .id(model.selectedCompactActivity?.id)
        .transition(.opacity)
        .animation(reduceMotion ? nil : .easeOut(duration: 0.12), value: model.selectedCompactActivity)
        .onChange(of: model.compactActivityPages.map(\.id)) { _, ids in
            if let selectedID = model.selectedCompactActivityID, !ids.contains(selectedID) {
                model.selectedCompactActivityID = nil
            }
        }
        .overlay(alignment: .bottomTrailing) {
            if model.compactActivityPages.count > 1 {
                activityPosition
                    .padding(.trailing, 16)
                    .padding(.bottom, 3)
                    .allowsHitTesting(false)
            }
        }
        .background {
            if model.compactActivityPages.count > 1 {
                HorizontalSwipeMonitor(onChanged: { _ in }, onThresholdReached: { direction in
                    model.cycleCompactActivity(forward: direction == .next)
                    return true
                }, onEnded: { _ in })
            }
        }
        .contextMenu {
            if model.compactActivityPages.count > 1 {
                ForEach(model.compactActivityPages) { page in
                    Button {
                        model.selectCompactActivity(page)
                    } label: {
                        if model.selectedCompactActivity == page {
                            Label(activityTitle(page), systemImage: "checkmark")
                        } else {
                            Text(activityTitle(page))
                        }
                    }
                }
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: NSMenu.didBeginTrackingNotification)) { _ in
            model.contextMenuDidBeginTracking()
        }
        .onReceive(NotificationCenter.default.publisher(for: NSMenu.didEndTrackingNotification)) { _ in
            model.contextMenuDidEndTracking()
        }
        .accessibilityAction(named: Text("Следующая активность")) {
            model.cycleCompactActivity(forward: true)
        }
        .accessibilityAction(named: Text("Предыдущая активность")) {
            model.cycleCompactActivity(forward: false)
        }
        .help(model.compactActivityPages.count > 1
              ? "Свайп влево или вправо — другая активность. Правый клик — список."
              : "Открыть NooL App")
    }

    private var activityPosition: some View {
        let pages = model.compactActivityPages
        let index = pages.firstIndex(where: { $0 == model.selectedCompactActivity }) ?? 0
        return HStack(spacing: 3) {
            if pages.count <= 5 {
                ForEach(pages.indices, id: \.self) { position in
                    Capsule().fill(Color.white.opacity(position == index ? 0.85 : 0.25))
                        .frame(width: position == index ? 7 : 3, height: 3)
                }
            } else {
                Text("\(index + 1)/\(pages.count)")
                    .font(.system(size: 7, weight: .medium)).monospacedDigit()
                    .foregroundStyle(NotchPalette.secondary)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Активность \(index + 1) из \(pages.count)")
    }

    private func activityTitle(_ page: CompactActivityPage) -> String {
        switch page {
        case .meeting: return model.compactMeetingReminder?.event.title ?? "Встреча"
        case .timer: return model.compactTimer?.title ?? "Таймер"
        case .music: return "Музыка"
        case .live(let id): return model.liveActivities.first(where: { $0.id == id })?.title ?? "Live"
        }
    }
}

private struct CompactNotchDefaultSlot: View {
    @ObservedObject var model: NotchViewModel
    let layoutMetrics: NotchLayoutMetrics
    let compactHeight: CGFloat
    let baseCompactSize: CGSize
    let leadingMascotExtension: CGFloat
    let usesWideLayout: Bool
    let showsMusicIndicator: Bool
    let showsQuotaIndicator: Bool
    let reduceMotion: Bool
    let gesturePreferences: NotchGesturePreferences
    let volumeFeedback: NotchVolumeAdjustmentResult?
    let onOpen: () -> Void
    let onDoubleClick: (NotchDoubleClickAction) -> Void
    let onVolume: (NotchVolumeAdjustmentResult) -> Void

    var body: some View {
        Button(action: onOpen) {
            compactContent
                .frame(
                    width: baseCompactSize.width,
                    height: compactHeight + (model.isCompactHovered ? 6 : 0)
                )
                .background {
                    if model.modules.isEnabled(.gestures) {
                        NotchGestureSurface(
                            preferences: gesturePreferences,
                            isCompact: true,
                            onSingleClick: onOpen,
                            onDoubleClick: onDoubleClick,
                            onVolume: onVolume
                        )
                        .allowsHitTesting(false)
                    }
                }
                .frame(
                    width: baseCompactSize.width + leadingMascotExtension,
                    alignment: .trailing
                )
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .frame(
            width: baseCompactSize.width + leadingMascotExtension,
            height: baseCompactSize.height,
            alignment: .topTrailing
        )
        .contentShape(Rectangle())
        .accessibilityLabel("Открыть NooL App")
        .overlay(alignment: .bottomTrailing) {
            if let volumeFeedback {
                Text(volumeFeedback.compactFeedback)
                    .font(.system(size: 9, weight: .semibold))
                    .foregroundStyle(NotchPalette.text)
                    .lineLimit(1)
                    .minimumScaleFactor(0.65)
                    .padding(.horizontal, 6)
                    .frame(maxWidth: 88, minHeight: 18)
                    .background(Color.black.opacity(0.88), in: Capsule())
                    .overlay {
                        Capsule().strokeBorder(NotchPalette.border, lineWidth: 0.75)
                    }
                    .padding(.trailing, 10)
                    .padding(.bottom, 2)
                    .allowsHitTesting(false)
                    .accessibilityLabel(volumeFeedback.feedback)
            }
        }
    }

    @ViewBuilder
    private var compactContent: some View {
        let physicalNotchSize = layoutMetrics.physicalNotchSize

        if physicalNotchSize.width > 0, physicalNotchSize.height > 0 {
            if usesWideLayout {
                HStack(spacing: 0) {
                    Group {
                        if showsMusicIndicator {
                            musicIndicator
                                .padding(.leading, 4)
                        } else {
                            Color.clear
                        }
                    }
                    .frame(width: NotchLayout.compactWingWidth)

                    PhysicalNotchSafeZone(size: physicalNotchSize)
                        .frame(width: physicalNotchSize.width)

                    if showsQuotaIndicator {
                        CompactWeeklyQuotaIndicator(
                            remainingRatio: model.compactWeeklyRemainingRatio,
                            providerName: model.compactQuotaProviderName
                        )
                        .padding(.trailing, 4)
                        .frame(width: NotchLayout.compactWingWidth)
                    } else {
                        Color.clear.frame(width: NotchLayout.compactWingWidth)
                    }
                }
            } else {
                PhysicalNotchSafeZone(size: physicalNotchSize)
                    .frame(width: physicalNotchSize.width)
            }
        } else {
            HStack(spacing: 0) {
                if showsMusicIndicator {
                    musicIndicator
                        .padding(.leading, 16)
                }

                Spacer(minLength: 0)

                if showsQuotaIndicator {
                    CompactWeeklyQuotaIndicator(
                        remainingRatio: model.compactWeeklyRemainingRatio,
                        providerName: model.compactQuotaProviderName
                    )
                    .padding(.trailing, 16)
                }
            }
        }
    }

    @ViewBuilder
    private var musicIndicator: some View {
        if let snapshot = model.nowPlayingSnapshot {
            CompactMusicIndicator(snapshot: snapshot, reduceMotion: reduceMotion)
        } else {
            Color.clear
        }
    }
}
