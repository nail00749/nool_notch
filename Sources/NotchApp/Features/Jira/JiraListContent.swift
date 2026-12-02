import SwiftUI

struct JiraListContent: View {
    @ObservedObject var model: NotchViewModel
    let state: JiraListState
    let searchText: String
    let sortOption: JiraIssueSortOption
    let quickFilters: Set<JiraIssueQuickFilter>
    var leadingError: String?
    var recovery: JiraPanelConnectionRecoveryPresentation?
    var onRecovery: ((JiraPanelConnectionIntent) -> Void)?

    init(
        model: NotchViewModel,
        state: JiraListState,
        searchText: String = "",
        sortOption: JiraIssueSortOption = .priority,
        quickFilters: Set<JiraIssueQuickFilter> = [],
        leadingError: String? = nil,
        recovery: JiraPanelConnectionRecoveryPresentation? = nil,
        onRecovery: ((JiraPanelConnectionIntent) -> Void)? = nil
    ) {
        self.model = model
        self.state = state
        self.searchText = searchText
        self.sortOption = sortOption
        self.quickFilters = quickFilters
        self.leadingError = leadingError
        self.recovery = recovery
        self.onRecovery = onRecovery
    }

    var body: some View {
        switch state {
        case .idle:
            if let leadingError {
                failureMessage(
                    icon: "exclamationmark.triangle",
                    title: "Не удалось подключиться",
                    detail: leadingError
                )
            } else {
                JiraPanelMessage(
                    icon: "gearshape",
                    title: "Jira готова к подключению",
                    detail: "Откройте Настройки, чтобы проверить сохранённое подключение."
                )
            }
        case .loading(let previous):
            if let previous, previous.isEmpty == false {
                issueList(
                    presentedIssues(previous),
                    notice: leadingError ?? "Обновляю задачи…",
                    showsProgress: leadingError == nil
                )
            } else {
                JiraProgressMessage(text: "Загружаю задачи…")
            }
        case .loaded(let issues, let total):
            let presented = presentedIssues(issues)
            let countNotice = JiraLoadedIssueNoticePolicy.text(
                visibleCount: issues.count,
                total: total
            )
            let notices = [leadingError, countNotice].compactMap { $0 }
            let notice = notices.isEmpty ? nil : notices.joined(separator: " • ")
            if issues.isEmpty {
                VStack(spacing: 7) {
                    if let notice {
                        JiraInlineNotice(text: notice)
                    }
                    if recovery != nil {
                        failureMessage(
                            icon: "exclamationmark.triangle",
                            title: "Не удалось подключиться",
                            detail: leadingError ?? "Проверьте подключение Jira."
                        )
                    } else {
                        JiraPanelMessage(
                            icon: "checkmark.circle",
                            title: "Задач нет",
                            detail: "Для выбранных проектов очередь пуста."
                        )
                    }
                }
            } else if presented.isEmpty {
                emptyResultsMessage()
            } else {
                issueList(presented, notice: notice)
            }
        case .failed(let error, let previous):
            if let previous, previous.isEmpty == false {
                let presented = presentedIssues(previous)
                if presented.isEmpty {
                    emptyResultsMessage(usesStaleData: true)
                } else {
                    issueList(presented, notice: leadingError ?? error.safeRussianMessage)
                }
            } else {
                failureMessage(
                    icon: "exclamationmark.triangle",
                    title: "Не удалось загрузить задачи",
                    detail: error.safeRussianMessage
                )
            }
        }
    }

    private func presentedIssues(_ issues: [JiraIssue]) -> [JiraIssue] {
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        let searchMatches = query.isEmpty ? issues : issues.filter { issue in
            [
                issue.key,
                issue.summary,
                issue.projectKey,
                issue.projectName,
                issue.status.name,
                issue.priorityName ?? ""
            ].contains { $0.localizedCaseInsensitiveContains(query) }
        }
        let filtered = JiraIssueFilterPolicy.filteredIssues(
            searchMatches,
            active: quickFilters
        )

        switch sortOption {
        case .priority:
            return filtered
        case .dueDate:
            return filtered.sorted { left, right in
                switch (left.dueDate, right.dueDate) {
                case let (leftDate?, rightDate?) where leftDate != rightDate:
                    return leftDate < rightDate
                case (_?, nil):
                    return true
                case (nil, _?):
                    return false
                default:
                    return left.key < right.key
                }
            }
        case .updated:
            return filtered.sorted { left, right in
                switch (left.updatedAt, right.updatedAt) {
                case let (leftDate?, rightDate?) where leftDate != rightDate:
                    return leftDate > rightDate
                case (_?, nil):
                    return true
                case (nil, _?):
                    return false
                default:
                    return left.key < right.key
                }
            }
        }
    }

    private func emptyResultsMessage(usesStaleData: Bool = false) -> some View {
        if quickFilters.isEmpty == false {
            JiraPanelMessage(
                icon: "line.3.horizontal.decrease.circle",
                title: "Нет задач по выбранным фильтрам",
                detail: usesStaleData
                    ? "Старые данные сохранены. Измените или сбросьте фильтры."
                    : "Измените или сбросьте фильтры."
            )
        } else {
            JiraPanelMessage(
                icon: "magnifyingglass",
                title: "Ничего не найдено",
                detail: usesStaleData
                    ? "Старые данные сохранены, но запросу ничего не соответствует."
                    : "Измените поисковый запрос или очистите его."
            )
        }
    }

    private func issueList(
        _ issues: [JiraIssue],
        notice: String? = nil,
        showsProgress: Bool = false
    ) -> some View {
        VStack(spacing: 7) {
            if let notice {
                JiraInlineNotice(text: notice, showsProgress: showsProgress)
            }

            if let recovery {
                recoveryButton(recovery)
            }

            ScrollView(.vertical, showsIndicators: false) {
                LazyVStack(spacing: 7) {
                    ForEach(issues) { issue in
                        JiraIssueRow(model: model, issue: issue)
                    }

                    paginationFooter
                }
            }
        }
    }

    @ViewBuilder
    private var paginationFooter: some View {
        if model.jiraState.isLoadingMoreIssues {
            HStack(spacing: 7) {
                ProgressView()
                    .controlSize(.small)
                Text("Загружаю ещё задачи…")
            }
            .font(.system(size: 9, weight: .medium, design: .default))
            .foregroundStyle(NotchPalette.text.opacity(0.56))
            .frame(minHeight: 32)
        } else if let error = model.jiraState.loadMoreIssuesError {
            Button {
                model.loadMoreJiraIssues()
            } label: {
                Label("Не удалось загрузить ещё: \(error.safeRussianMessage)", systemImage: "arrow.clockwise")
                    .font(.system(size: 9, weight: .semibold, design: .default))
                    .foregroundStyle(Color.signalAmber)
                    .lineLimit(1)
                    .frame(minHeight: 32)
            }
            .buttonStyle(NotchButtonStyle())
            .accessibilityLabel("Повторить загрузку следующей страницы задач Jira")
        } else if model.jiraState.canLoadMoreIssues {
            Color.clear
                .frame(height: 1)
                .onAppear {
                    model.loadMoreJiraIssues()
                }
        }
    }

    private func failureMessage(
        icon: String,
        title: String,
        detail: String
    ) -> some View {
        JiraPanelMessage(
            icon: icon,
            title: recovery?.title ?? title,
            detail: recovery?.detail ?? detail,
            actionTitle: recovery?.actionTitle,
            action: recovery.map { presentation in
                { onRecovery?(presentation.intent) }
            }
        )
    }

    private func recoveryButton(
        _ presentation: JiraPanelConnectionRecoveryPresentation
    ) -> some View {
        Button {
            onRecovery?(presentation.intent)
        } label: {
            Label(presentation.actionTitle, systemImage: "gearshape")
                .font(.system(size: 9, weight: .semibold, design: .default))
                .foregroundStyle(NotchPalette.accent)
        }
        .buttonStyle(NotchButtonStyle())
    }
}

private struct JiraInlineNotice: View {
    let text: String
    var showsProgress = false

    var body: some View {
        HStack(spacing: 7) {
            if showsProgress {
                ProgressView()
                    .controlSize(.small)
            } else {
                Image(systemName: "exclamationmark.triangle.fill")
                    .foregroundStyle(Color.signalAmber)
            }
            Text(text)
                .lineLimit(1)
            Spacer(minLength: 0)
        }
        .font(.system(size: 10, weight: .medium, design: .default))
        .foregroundStyle(NotchPalette.text.opacity(0.6))
        .padding(.horizontal, 2)
    }
}

struct JiraProgressMessage: View {
    let text: String

    var body: some View {
        VStack(spacing: 10) {
            ProgressView()
            Text(text)
                .font(.system(size: 11, weight: .medium, design: .default))
                .foregroundStyle(NotchPalette.text.opacity(0.52))
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

struct JiraPanelMessage: View {
    let icon: String
    let title: String
    let detail: String
    var actionTitle: String?
    var action: (() -> Void)?

    var body: some View {
        VStack(spacing: 10) {
            Image(systemName: icon)
                .font(.system(size: 25, weight: .light))
                .foregroundStyle(NotchPalette.accent)
            Text(title)
                .font(.system(size: 15, weight: .semibold, design: .default))
                .foregroundStyle(NotchPalette.text)
            Text(detail)
                .font(.system(size: 10, weight: .medium, design: .default))
                .foregroundStyle(NotchPalette.text.opacity(0.45))
                .multilineTextAlignment(.center)
                .frame(maxWidth: 290)
            if let actionTitle, let action {
                Button(action: action) {
                    Label(actionTitle, systemImage: "arrow.right.circle.fill")
                        .font(.system(size: 10, weight: .semibold, design: .default))
                        .foregroundStyle(NotchPalette.accent)
                        .padding(.horizontal, 12)
                        .frame(minHeight: 34)
                        .background(
                            NotchPalette.text.opacity(0.07),
                            in: Capsule()
                        )
                }
                .buttonStyle(NotchButtonStyle())
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
