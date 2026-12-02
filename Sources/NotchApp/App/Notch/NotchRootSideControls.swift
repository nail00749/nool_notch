import AppKit
import SwiftUI

struct NotchRootSideControls: View {
    let isExpanded: Bool
    let layoutMetrics: NotchLayoutMetrics
    @ObservedObject var customizationSettings: NotchCustomizationSettings
    let onQuickAction: (NotchQuickActionID) -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        HStack(spacing: 0) {
            sideControlColumn(isLeading: true, direction: -1)
            Spacer(minLength: 0)
            sideControlColumn(isLeading: false, direction: 1)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .allowsHitTesting(isExpanded)
        .accessibilityHidden(isExpanded == false)
    }

    private func sideControlColumn(
        isLeading: Bool,
        direction: CGFloat
    ) -> some View {
        let placement: NotchQuickActionPlacement = isLeading ? .leading : .trailing
        let actions = customizationSettings.actions(at: placement)
        return VStack(
            alignment: isLeading ? .leading : .trailing,
            spacing: NotchLayout.expandedSideControlSpacing
        ) {
            ForEach(actions) { action in
                let index = actions.firstIndex(where: { $0.id == action.id }) ?? 0
                sideControlButton(
                    action: action,
                    delay: Double(index) * 0.055,
                    direction: direction
                ) {
                    onQuickAction(action.action)
                }
            }
        }
        .frame(
            width: NotchLayout.expandedSideControlLaneWidth,
            alignment: isLeading ? .topLeading : .topTrailing
        )
        .padding(.top, layoutMetrics.physicalNotchSize.height + 18)
    }

    private func sideControlButton(
        action: NotchQuickAction,
        delay: TimeInterval,
        direction: CGFloat,
        perform: @escaping () -> Void
    ) -> some View {
        let controlAnimation = NotchMotion.sideControlAnimation(
            isExpanded: isExpanded, delay: delay, reduceMotion: reduceMotion
        )

        return Button(action: perform) {
            Image(systemName: action.iconName)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(Color.white.opacity(0.92))
                .frame(
                    width: NotchLayout.expandedSideControlButtonSize,
                    height: NotchLayout.expandedSideControlButtonSize
                )
                .background(Color.black, in: Circle())
                .overlay {
                    Circle()
                        .strokeBorder(Color.white.opacity(0.24), lineWidth: 2)
                }
                .contentShape(Circle())
        }
        .buttonStyle(NotchButtonStyle())
        .accessibilityLabel(action.title)
        .help(action.title)
        .opacity(isExpanded ? 1 : 0)
        .scaleEffect(reduceMotion || isExpanded ? 1 : 0.86)
        .offset(x: reduceMotion || isExpanded ? 0 : direction * 20)
        .animation(controlAnimation, value: isExpanded)
    }
}

@MainActor
enum NotchQuickActionDispatcher {
    static func perform(
        _ action: NotchQuickActionID,
        model: NotchViewModel,
        onOpenSettings: (NotchSettingsSection) -> Void
    ) {
        switch action {
        case .modules:
            model.openUtility(.overview)
        case .scratchpad:
            if model.modules.isEnabled(.scratchpad) { model.openUtility(.scratchpad) }
            else { onOpenSettings(.modules) }
        case .recentCaptures:
            if model.modules.isEnabled(.recentCaptures) { model.openUtility(.recentCaptures) }
            else { onOpenSettings(.modules) }
        case .settings:
            onOpenSettings(.general)
        case .sound:
            if let url = URL(string: "x-apple.systempreferences:com.apple.Sound-Settings") {
                NSWorkspace.shared.open(url)
            }
        case .timer:
            guard model.modules.isEnabled(.liveActivities) else {
                onOpenSettings(.modules)
                return
            }
            model.openTimer()
        case .ai:
            openPanel(.ai, model: model, onOpenSettings: onOpenSettings)
        case .live:
            openPanel(.live, model: model, onOpenSettings: onOpenSettings)
        case .calendar:
            openPanel(.calendar, model: model, onOpenSettings: onOpenSettings)
        case .music:
            openPanel(.music, model: model, onOpenSettings: onOpenSettings)
        case .jira:
            openPanel(.jira, model: model, onOpenSettings: onOpenSettings)
        }
    }

    private static func openPanel(
        _ panel: PanelID,
        model: NotchViewModel,
        onOpenSettings: (NotchSettingsSection) -> Void
    ) {
        guard model.isPanelAvailable(panel) else {
            onOpenSettings(.modules)
            return
        }
        model.openPanel(panel)
    }
}
