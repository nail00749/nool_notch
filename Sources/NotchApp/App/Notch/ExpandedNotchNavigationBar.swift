import SwiftUI

struct ExpandedNotchNavigationBar: View {
    @ObservedObject var model: NotchViewModel
    let onSelectPanel: (PanelID) -> Void

    var body: some View {
        HStack(spacing: 4) {
            utilityButton(.overview, icon: "square.grid.2x2")
            PanelSwitcher(
                panels: model.visiblePanels,
                selectedPanel: model.activeUtility == nil ? model.selectedPanel : nil,
                badge: panelBadge,
                onSelect: onSelectPanel
            )
            utilityButton(.search, icon: "magnifyingglass")
            if model.modules.isEnabled(.fileShelf) {
                utilityButton(.files, icon: "tray")
            }
            Button(action: model.requestCollapse) {
                Image(systemName: "chevron.up")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(NotchPalette.secondary)
                    .frame(width: 40, height: 40)
            }
            .buttonStyle(NotchButtonStyle())
            .accessibilityLabel("Свернуть чёлку")
            .help("Свернуть чёлку и снять закрепление")
        }
    }

    private func utilityButton(_ utility: NotchUtilityPanel, icon: String) -> some View {
        Button {
            if model.activeUtility == utility { model.closeUtility() }
            else { model.openUtility(utility) }
        } label: {
            Image(systemName: icon)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(model.activeUtility == utility ? NotchPalette.accent : NotchPalette.secondary)
                .frame(width: 34, height: 40)
                .background(
                    model.activeUtility == utility ? NotchPalette.raised : .clear,
                    in: RoundedRectangle(cornerRadius: 10)
                )
                .overlay(alignment: .topTrailing) {
                    if utility == .files, model.fileShelfStore.entries.isEmpty == false {
                        Circle().fill(NotchPalette.accent).frame(width: 5, height: 5).padding(4)
                    }
                }
        }
        .buttonStyle(.plain)
        .accessibilityLabel(utility.title)
        .help(utility.title)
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
                color: NotchPalette.text.opacity(0.42)
            )
        case .calendar:
            let todayCount = model.numericBadgeCount(for: .calendar) ?? 0
            guard todayCount > 0 else { return nil }
            return PanelTabBadge(
                text: String(todayCount),
                color: NotchPalette.text.opacity(0.42)
            )
        case .music:
            guard model.nowPlayingSnapshot?.playbackState.isPlaying == true else { return nil }
            return PanelTabBadge(text: nil, color: Color.signalMint)
        case .displays:
            return nil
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
                    : NotchPalette.text.opacity(0.42)
            )
        }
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
        .frame(height: 40)
    }

    private var tabs: some View {
        HStack(spacing: 2) {
            ForEach(panels) { panel in
                Button {
                    onSelect(panel)
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: panel.iconName)
                            .font(.system(size: 11, weight: .semibold))
                        Text(panel.title)
                            .font(.system(size: 11, weight: .semibold, design: .default))
                            .lineLimit(1)
                        if let badge = badge(panel) {
                            PanelTabBadgeView(badge: badge)
                        }
                    }
                    .foregroundStyle(selectedPanel == panel ? NotchPalette.text : NotchPalette.secondary)
                    .fixedSize(horizontal: true, vertical: false)
                    .padding(.horizontal, 8)
                    .frame(height: 40)
                    .contentShape(Rectangle())
                    .overlay(alignment: .bottom) {
                        Capsule().fill(NotchPalette.accent)
                            .frame(height: 3)
                            .padding(.horizontal, 6)
                            .opacity(selectedPanel == panel ? 1 : 0)
                    }
                }
                .buttonStyle(NotchButtonStyle())
                .id(panel)
                .accessibilityAddTraits(selectedPanel == panel ? .isSelected : [])
            }
        }
        .padding(.horizontal, 2)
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
                    .font(.system(size: 8, weight: .bold, design: .default))
                    .monospacedDigit()
                    .padding(.horizontal, 5)
                    .frame(minWidth: 16, minHeight: 16)
                    .background(badge.color.opacity(0.2), in: Capsule())
                    .foregroundStyle(badge.color)
            } else {
                Circle()
                    .fill(badge.color)
                    .frame(width: 7, height: 7)
            }
        }
        .accessibilityHidden(true)
    }
}
