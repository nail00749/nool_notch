import SwiftUI

struct JiraPanel: View {
    @ObservedObject var model: NotchViewModel
    let onOpenSettings: () -> Void

    @State private var searchText = ""
    @State private var sortOption = JiraIssueSortOption.priority
    @State private var quickFilters: Set<JiraIssueQuickFilter> = []
    @State private var isShowingSearch = false
    @State private var isShowingFilters = false
    @State private var mode = JiraPanelMode.mine

    var body: some View {
        Group {
            if showsSplitLayout {
                splitContent
            } else {
                stateContent
            }
        }
        .padding(.horizontal, 12)
        .padding(.bottom, 4)
        .onChange(of: model.transientSurfaceDismissalRequest) { _, _ in
            isShowingFilters = false
            isShowingSearch = false
        }
    }

    private var showsSplitLayout: Bool {
        switch model.jiraState.connection {
        case .ready, .connected:
            true
        default:
            false
        }
    }

    private var splitContent: some View {
        HStack(spacing: 10) {
            if mode == .mine {
                projectSidebar

                Rectangle()
                    .fill(NotchPalette.text.opacity(0.08))
                    .frame(width: 1)
            }

            VStack(spacing: 8) {
                taskHeader
                Group {
                    if mode == .mine {
                        stateContent
                    } else {
                        JiraPinnedPanel(
                            model: model,
                            searchText: searchText,
                            sortOption: sortOption,
                            quickFilters: quickFilters,
                            onOpenSettings: onOpenSettings
                        )
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private var projectSidebar: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("ПРОЕКТЫ")
                .font(.system(size: 9, weight: .bold, design: .default))
                .tracking(0.8)
                .foregroundStyle(NotchPalette.text.opacity(0.38))
                .padding(.horizontal, 8)

            ScrollView(.vertical, showsIndicators: false) {
                LazyVStack(spacing: 5) {
                    JiraProjectListRow(
                        title: "Все",
                        subtitle: model.jiraState.issueScope == .mine
                            ? "Мои задачи"
                            : "Все доступные",
                        isSelected: model.jiraState.selectedProjectKeys.isEmpty
                    ) {
                        model.setJiraSelectedProjectKeys([])
                    }

                    ForEach(model.jiraState.projects) { project in
                        JiraProjectListRow(
                            title: project.key,
                            subtitle: project.name,
                            isSelected: model.jiraState.selectedProjectKeys.contains(project.key)
                        ) {
                            toggleProject(project.key)
                        }
                    }
                }
            }
        }
        .frame(width: 104)
        .frame(maxHeight: .infinity, alignment: .topLeading)
    }

    private var taskHeader: some View {
        HStack(spacing: 8) {
            HStack(spacing: 2) {
                ForEach(JiraPanelMode.allCases) { candidate in
                    Button {
                        mode = candidate
                        if candidate == .pinned,
                           let source = model.jiraState.pinned.selectedSource
                                ?? model.jiraState.pinned.availableSources.first {
                            model.selectJiraPinnedSource(source)
                        }
                    } label: {
                        Text(candidate.title)
                            .font(.system(size: 9, weight: .semibold, design: .default))
                            .foregroundStyle(mode == candidate ? NotchPalette.text : NotchPalette.text.opacity(0.42))
                            .frame(width: 50, height: 30)
                            .background(
                                mode == candidate ? NotchPalette.text.opacity(0.13) : .clear,
                                in: RoundedRectangle(cornerRadius: 9, style: .continuous)
                            )
                    }
                    .buttonStyle(NotchButtonStyle())
                    .accessibilityAddTraits(mode == candidate ? .isSelected : [])
                }
            }
            .padding(2)
            .background(NotchPalette.text.opacity(0.045), in: RoundedRectangle(cornerRadius: 11))

            Spacer(minLength: 0)

            Menu {
                ForEach(JiraIssueSortOption.allCases) { option in
                    Button {
                        sortOption = option
                    } label: {
                        if option == sortOption {
                            Label(option.title, systemImage: "checkmark")
                        } else {
                            Text(option.title)
                        }
                    }
                }
            } label: {
                Image(systemName: "arrow.up.arrow.down")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(NotchPalette.text.opacity(0.76))
                    .frame(width: 40, height: 40)
                    .background(
                        NotchPalette.text.opacity(0.08),
                        in: RoundedRectangle(cornerRadius: 12, style: .continuous)
                    )
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .accessibilityLabel("Сортировка задач: \(sortOption.title)")

            Button {
                model.transientSurfaceDidPresent(.jiraFilters)
                isShowingFilters = true
            } label: {
                ZStack(alignment: .topTrailing) {
                    Image(systemName: "line.3.horizontal.decrease")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(
                            activeFilterCount == 0 ? NotchPalette.text.opacity(0.76) : NotchPalette.accent
                        )
                        .frame(width: 40, height: 40)

                    if activeFilterCount > 0 {
                        Text("\(activeFilterCount)")
                            .font(.system(size: 8, weight: .black, design: .monospaced))
                            .foregroundStyle(.white)
                            .frame(width: 13, height: 13)
                            .background(NotchPalette.accent, in: Circle())
                            .overlay {
                                Circle()
                                    .stroke(NotchPalette.separator, lineWidth: 1)
                            }
                            .padding(3)
                            .accessibilityHidden(true)
                    }
                }
                .background(
                    NotchPalette.text.opacity(activeFilterCount == 0 ? 0.08 : 0.12),
                    in: RoundedRectangle(cornerRadius: 12, style: .continuous)
                )
            }
            .buttonStyle(NotchButtonStyle())
            .popover(isPresented: $isShowingFilters, arrowEdge: .bottom) {
                JiraFilterPopover(
                    activeFilters: $quickFilters,
                    issueScope: model.jiraState.issueScope,
                    onIssueScopeChange: model.setJiraIssueScope
                )
                    .onDisappear {
                        model.transientSurfaceDidDisappear(.jiraFilters)
                    }
            }
            .accessibilityLabel("Фильтры задач Jira")
            .accessibilityValue(
                activeFilterCount == 0 ? "Не выбраны" : "Выбрано: \(activeFilterCount)"
            )

            Button {
                model.transientSurfaceDidPresent(.jiraSearch)
                isShowingSearch = true
            } label: {
                Image(systemName: searchText.isEmpty ? "magnifyingglass" : "line.3.horizontal.decrease.circle.fill")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(searchText.isEmpty ? NotchPalette.text.opacity(0.76) : NotchPalette.accent)
                    .frame(width: 40, height: 40)
                    .background(
                        NotchPalette.text.opacity(searchText.isEmpty ? 0.08 : 0.12),
                        in: RoundedRectangle(cornerRadius: 12, style: .continuous)
                    )
            }
            .buttonStyle(NotchButtonStyle())
            .popover(isPresented: $isShowingSearch, arrowEdge: .bottom) {
                JiraSearchPopover(text: $searchText)
                    .onDisappear {
                        model.transientSurfaceDidDisappear(.jiraSearch)
                    }
            }
            .accessibilityLabel(searchText.isEmpty ? "Поиск задач Jira" : "Изменить поиск задач Jira")

            Button(action: refreshSelectedMode) {
                Group {
                    if isLoadingIssues {
                        ProgressView().controlSize(.small)
                    } else {
                        Image(systemName: "arrow.clockwise")
                            .font(.system(size: 11, weight: .semibold))
                    }
                }
                .foregroundStyle(NotchPalette.text.opacity(0.76))
                .frame(width: 40, height: 40)
                .background(
                    NotchPalette.text.opacity(0.08),
                    in: RoundedRectangle(cornerRadius: 12, style: .continuous)
                )
            }
            .buttonStyle(NotchButtonStyle())
            .disabled(isLoadingIssues)
            .accessibilityLabel("Обновить задачи Jira")
        }
    }

    private var isLoadingIssues: Bool {
        if mode == .pinned,
           let source = model.jiraState.pinned.selectedSource,
           case .loading = model.jiraState.pinned.sourceStates[source] {
            return true
        }
        if case .loading = model.jiraState.list { return true }
        return false
    }

    private var activeFilterCount: Int {
        quickFilters.count + (model.jiraState.issueScope == .mine ? 1 : 0)
    }

    private func refreshSelectedMode() {
        if mode == .pinned {
            model.refreshJiraPinnedSource()
        } else {
            model.refreshJira()
        }
    }

    @ViewBuilder
    private var stateContent: some View {
        switch model.jiraState.connection {
        case .notConfigured:
            if let presentation = JiraPanelConnectionRecoveryPolicy.presentation(
                for: model.jiraState.connection
            ) {
                recoveryMessage(presentation, icon: "gearshape")
            }
        case .validating:
            JiraProgressMessage(text: "Проверяю подключение…")
        case .validated(let user):
            JiraPanelMessage(
                icon: "checkmark.circle",
                title: "Подключение проверено",
                detail: "Сохраните подключение для \(user.displayName) в Настройках."
            )
        case .failed(let error):
            let recovery = JiraPanelConnectionRecoveryPolicy.presentation(
                for: model.jiraState.connection
            )
            JiraListContent(
                model: model,
                state: model.jiraState.list,
                searchText: searchText,
                sortOption: sortOption,
                quickFilters: quickFilters,
                leadingError: recovery?.title ?? error.safeRussianMessage,
                recovery: recovery,
                onRecovery: perform
            )
        case .ready, .connected:
            JiraListContent(
                model: model,
                state: model.jiraState.list,
                searchText: searchText,
                sortOption: sortOption,
                quickFilters: quickFilters
            )
        }
    }

    private func toggleProject(_ key: String) {
        var keys = model.jiraState.selectedProjectKeys
        if keys.contains(key) {
            keys.remove(key)
        } else {
            keys.insert(key)
        }
        model.setJiraSelectedProjectKeys(keys)
    }

    private func recoveryMessage(
        _ presentation: JiraPanelConnectionRecoveryPresentation,
        icon: String
    ) -> some View {
        JiraPanelMessage(
            icon: icon,
            title: presentation.title,
            detail: presentation.detail,
            actionTitle: presentation.actionTitle
        ) {
            perform(presentation.intent)
        }
    }

    private func perform(_ intent: JiraPanelConnectionIntent) {
        switch intent {
        case .openSettings:
            onOpenSettings()
        }
    }
}
