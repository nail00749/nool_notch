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

        return SideControlOrbButton(
            iconName: action.iconName,
            title: action.title,
            action: perform
        )
        .opacity(isExpanded ? 1 : 0)
        .scaleEffect(reduceMotion || isExpanded ? 1 : 0.86)
        .offset(x: reduceMotion || isExpanded ? 0 : direction * 20)
        .animation(controlAnimation, value: isExpanded)
    }
}

private struct SideControlOrbButton: View {
    let iconName: String
    let title: String
    let action: () -> Void

    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            Image(systemName: iconName)
                .font(.system(size: 13.5, weight: .semibold))
                .foregroundStyle(isHovered ? NotchPalette.accent : NotchPalette.text)
                .frame(width: 36, height: 36)
                .background(
                    isHovered
                        ? Color(red: 0.08, green: 0.09, blue: 0.11)
                        : Color(red: 0.02, green: 0.024, blue: 0.032),
                    in: Circle()
                )
                .overlay {
                    Circle()
                        .strokeBorder(
                            isHovered
                                ? AnyShapeStyle(NotchPalette.accentBorder)
                                : AnyShapeStyle(ObsidianTheme.borderGradient),
                            lineWidth: 1
                        )
                }
                .shadow(color: .black.opacity(0.45), radius: 8, y: 3)
                .frame(
                    width: NotchLayout.expandedSideControlButtonSize,
                    height: NotchLayout.expandedSideControlButtonSize
                )
                .contentShape(Circle())
        }
        .buttonStyle(NotchButtonStyle())
        .onHover { isHovered = $0 }
        .accessibilityLabel(title)
        .help(title)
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
