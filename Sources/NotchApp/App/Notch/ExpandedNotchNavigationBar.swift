import SwiftUI

struct ExpandedNotchNavigationBar: View {
    @ObservedObject var model: NotchViewModel
    let onSelectPanel: (PanelID) -> Void

    var body: some View {
        HStack(spacing: 4) {
            NavUtilityButton(
                icon: "square.grid.2x2",
                title: NotchUtilityPanel.overview.title,
                isActive: model.activeUtility == .overview,
                showsDot: false
            ) {
                toggleUtility(.overview)
            }

            PanelSwitcher(
                panels: model.visiblePanels,
                selectedPanel: model.activeUtility == nil ? model.selectedPanel : nil,
                badge: panelBadge,
                onSelect: onSelectPanel
            )

            NavUtilityButton(
                icon: "magnifyingglass",
                title: NotchUtilityPanel.search.title,
                isActive: model.activeUtility == .search,
                showsDot: false
            ) {
                toggleUtility(.search)
            }

            if model.modules.isEnabled(.fileShelf) {
                NavUtilityButton(
                    icon: "tray",
                    title: NotchUtilityPanel.files.title,
                    isActive: model.activeUtility == .files,
                    showsDot: model.fileShelfStore.entries.isEmpty == false
                ) {
                    toggleUtility(.files)
                }
            }

            NavUtilityButton(
                icon: "chevron.up",
                title: "Свернуть чёлку",
                helpText: "Свернуть чёлку и снять закрепление",
                isActive: false,
                showsDot: false,
                action: model.requestCollapse
            )
        }
        .frame(height: 32)
    }

    private func toggleUtility(_ utility: NotchUtilityPanel) {
        if model.activeUtility == utility { model.closeUtility() }
        else { model.openUtility(utility) }
    }

    private func panelBadge(_ panel: PanelID) -> PanelTabBadge? {
        switch panel {
        case .ai:
            let warningCount = model.numericBadgeCount(for: .ai) ?? 0
            guard warningCount > 0 else { return nil }
            return PanelTabBadge(
                text: String(warningCount),
                color: model.aiAttentionCount > 0 ? Color.signalAmber : Color.signalCoral
            )
        case .live:
            let count = model.numericBadgeCount(for: .live) ?? 0
            guard count > 0 else { return nil }
            return PanelTabBadge(
                text: String(min(count, 99)),
                color: NotchPalette.secondary
            )
        case .calendar:
            let todayCount = model.numericBadgeCount(for: .calendar) ?? 0
            guard todayCount > 0 else { return nil }
            return PanelTabBadge(
                text: String(todayCount),
                color: NotchPalette.secondary
            )
        case .music:
            guard model.nowPlayingSnapshot?.playbackState.isPlaying == true else { return nil }
            return PanelTabBadge(text: nil, color: Color.signalMint)
        case .displays:
            return nil
        case .homeAssistant:
            let activeCount = model.numericBadgeCount(for: .homeAssistant) ?? 0
            guard activeCount > 0 else { return nil }
            return PanelTabBadge(
                text: activeCount > 99 ? "99+" : String(activeCount),
                color: Color.signalAmber
            )
        case .jira:
            let issues: [JiraIssue]
            switch model.jiraState.list {
            case .loaded(let loaded, _): issues = loaded
            case .loading(let previous), .failed(_, let previous): issues = previous ?? []
            case .idle: issues = []
            }
            let issueCount = model.numericBadgeCount(for: .jira) ?? 0
            guard issueCount > 0 else { return nil }
            let startOfToday = Calendar.current.startOfDay(for: .now)
            let hasOverdue = issues.contains { issue in
                issue.dueDate.map { $0 < startOfToday } ?? false
            }
            return PanelTabBadge(
                text: issueCount > 99 ? "99+" : String(issueCount),
                color: hasOverdue
                    ? Color.signalCoral
                    : NotchPalette.secondary
            )
        }
    }
}

private struct NavUtilityButton: View {
    let icon: String
    let title: String
    var helpText: String? = nil
    let isActive: Bool
    let showsDot: Bool
    let action: () -> Void

    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.system(size: 11.5, weight: .semibold))
                .foregroundStyle(
                    isActive
                        ? NotchPalette.accent
                        : (isHovered ? NotchPalette.text : NotchPalette.secondary)
                )
                .frame(width: 28, height: 28)
                .background(
                    isActive
                        ? NotchPalette.accentSurface
                        : (isHovered ? NotchPalette.raised : .clear),
                    in: RoundedRectangle(cornerRadius: 8, style: .continuous)
                )
                .overlay {
                    if isActive {
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .strokeBorder(NotchPalette.accentBorder, lineWidth: 0.75)
                    }
                }
                .overlay(alignment: .topTrailing) {
                    if showsDot {
                        Circle()
                            .fill(NotchPalette.accent)
                            .frame(width: 5, height: 5)
                            .padding(3)
                    }
                }
        }
        .buttonStyle(NotchButtonStyle())
        .onHover { isHovered = $0 }
        .accessibilityLabel(title)
        .accessibilityAddTraits(isActive ? .isSelected : [])
        .help(helpText ?? title)
    }
}

private struct PanelSwitcher: View {
    let panels: [PanelID]
    let selectedPanel: PanelID?
    let badge: (PanelID) -> PanelTabBadge?
    let onSelect: (PanelID) -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView(.horizontal, showsIndicators: false) {
                tabs
            }
            .onAppear { if let selectedPanel { proxy.scrollTo(selectedPanel) } }
            .onChange(of: selectedPanel) { _, panel in
                guard let panel else { return }
                withAnimation(reduceMotion ? nil : .easeOut(duration: 0.18)) {
                    proxy.scrollTo(panel)
                }
            }
        }
        .frame(height: 32)
    }

    private var tabs: some View {
        HStack(spacing: 3) {
            ForEach(panels) { panel in
                PanelTabPill(
                    panel: panel,
                    isSelected: selectedPanel == panel,
                    badge: badge(panel),
                    onSelect: { onSelect(panel) }
                )
                .id(panel)
            }
        }
        .padding(.horizontal, 2)
        .frame(height: 32)
    }
}

private struct PanelTabPill: View {
    let panel: PanelID
    let isSelected: Bool
    let badge: PanelTabBadge?
    let onSelect: () -> Void

    @State private var isHovered = false

    var body: some View {
        Button(action: onSelect) {
            HStack(spacing: 5) {
                Image(systemName: panel.iconName)
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundStyle(isSelected ? NotchPalette.accent : (isHovered ? NotchPalette.text : NotchPalette.secondary))

                Text(panel.title)
                    .font(.system(size: 11, weight: isSelected ? .semibold : .medium, design: .default))
                    .foregroundStyle(isSelected ? NotchPalette.text : (isHovered ? NotchPalette.text.opacity(0.85) : NotchPalette.secondary))
                    .lineLimit(1)

                if let badge {
                    PanelTabBadgeView(badge: badge)
                }
            }
            .fixedSize(horizontal: true, vertical: false)
            .padding(.horizontal, 9)
            .frame(height: 26)
            .background(
                isSelected
                    ? NotchPalette.raisedHover
                    : (isHovered ? NotchPalette.raised : .clear),
                in: Capsule()
            )
            .overlay {
                if isSelected {
                    Capsule()
                        .strokeBorder(NotchPalette.border, lineWidth: 0.75)
                }
            }
            .contentShape(Capsule())
        }
        .buttonStyle(NotchButtonStyle())
        .onHover { isHovered = $0 }
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

private struct PanelTabBadge {
    let text: String?
    let color: Color
}

private struct PanelTabBadgeView: View {
    let badge: PanelTabBadge

    var body: some View {
        Group {
            if let text = badge.text {
                Text(text)
                    .font(.system(size: 8.5, weight: .bold, design: .default))
                    .monospacedDigit()
                    .padding(.horizontal, 4.5)
                    .frame(minWidth: 15, minHeight: 15)
                    .background(badge.color.opacity(0.18), in: Capsule())
                    .foregroundStyle(badge.color)
            } else {
                Circle()
                    .fill(badge.color)
                    .frame(width: 5.5, height: 5.5)
            }
        }
        .accessibilityHidden(true)
    }
}
