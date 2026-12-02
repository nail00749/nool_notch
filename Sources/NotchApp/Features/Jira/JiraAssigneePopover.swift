import SwiftUI

struct JiraAssigneePopover: View {
    @ObservedObject var model: NotchViewModel
    let issue: JiraIssue
    let state: JiraAssigneeState
    let dismiss: () -> Void

    @State private var query = ""
    @State private var searchTask: Task<Void, Never>?
    @FocusState private var isSearchFocused: Bool

    private var visibleUsers: [JiraAssignee] {
        switch state {
        case .loaded(let users), .submitting(let users):
            users
        case .loading(let previous), .failed(_, let previous):
            previous ?? []
        case .idle:
            []
        }
    }

    private var isLoading: Bool {
        if case .loading = state { return true }
        return false
    }

    private var isSubmitting: Bool {
        if case .submitting = state { return true }
        return false
    }

    private var error: JiraAPIError? {
        if case .failed(let error, _) = state { return error }
        return nil
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(issue.key)
                .font(.system(size: 10, weight: .bold, design: .monospaced))
                .foregroundStyle(.secondary)

            VStack(alignment: .leading, spacing: 5) {
                Text("Текущий исполнитель")
                    .font(.system(size: 9, weight: .medium, design: .default))
                    .foregroundStyle(.secondary)

                Label(
                    issue.assignee?.displayName ?? "Без исполнителя",
                    systemImage: issue.assignee == nil ? "person.slash" : "person.fill"
                )
                .font(.system(size: 10, weight: .semibold, design: .default))
                .foregroundStyle(Color.signalCyan)
                .lineLimit(1)
                .padding(.horizontal, 8)
                .padding(.vertical, 5)
                .background(Color.signalCyan.opacity(0.12), in: Capsule())
            }

            HStack(spacing: 6) {
                quickAction(
                    title: "На себя",
                    icon: "person.crop.circle.badge.checkmark",
                    selection: .currentUser,
                    disabled: false
                )
                quickAction(
                    title: "Снять",
                    icon: "person.crop.circle.badge.minus",
                    selection: .unassigned,
                    disabled: issue.assignee == nil
                )
            }

            TextField("Поиск по имени", text: $query)
                .textFieldStyle(.roundedBorder)
                .font(.system(size: 11, weight: .medium, design: .default))
                .focused($isSearchFocused)
                .disabled(isSubmitting)

            if let error {
                Text(error.safeRussianMessage)
                    .font(.system(size: 9, weight: .medium, design: .default))
                    .foregroundStyle(Color.signalCoral)
                    .fixedSize(horizontal: false, vertical: true)
            }

            if isLoading, visibleUsers.isEmpty {
                HStack(spacing: 8) {
                    ProgressView().controlSize(.small)
                    Text("Ищу доступных пользователей…")
                        .font(.system(size: 9, weight: .medium, design: .default))
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, minHeight: 44, alignment: .center)
            } else if visibleUsers.isEmpty {
                Text(query.isEmpty ? "Доступных пользователей нет" : "Ничего не найдено")
                    .font(.system(size: 9, weight: .medium, design: .default))
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, minHeight: 44, alignment: .center)
            } else {
                ScrollView {
                    LazyVStack(spacing: 5) {
                        ForEach(visibleUsers) { user in
                            userButton(user)
                        }
                    }
                }
                .frame(maxHeight: 400)
                .overlay(alignment: .topTrailing) {
                    if isLoading {
                        ProgressView()
                            .controlSize(.mini)
                            .padding(5)
                    }
                }
            }
        }
        .padding(12)
        .frame(width: 300)
        .onAppear {
            scheduleSearch(immediate: true)
            isSearchFocused = true
        }
        .onChange(of: query) { _, _ in
            scheduleSearch(immediate: false)
        }
        .onDisappear {
            searchTask?.cancel()
        }
    }

    private func quickAction(
        title: String,
        icon: String,
        selection: JiraAssigneeSelection,
        disabled: Bool
    ) -> some View {
        Button {
            submit(selection)
        } label: {
            Label(title, systemImage: icon)
                .font(.system(size: 9, weight: .semibold, design: .default))
                .frame(maxWidth: .infinity, minHeight: 40)
                .background(
                    NotchPalette.text.opacity(0.07),
                    in: RoundedRectangle(cornerRadius: 9, style: .continuous)
                )
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(disabled || isSubmitting)
        .opacity(disabled ? 0.4 : 1)
    }

    private func userButton(_ user: JiraAssignee) -> some View {
        let isCurrent = issue.assignee?.username == user.username
        return Button {
            submit(.user(user))
        } label: {
            HStack(spacing: 8) {
                Image(systemName: isCurrent ? "checkmark.circle.fill" : "person.crop.circle")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(isCurrent ? NotchPalette.accent : Color.signalCyan)

                Text(user.displayName)
                    .font(.system(size: 10, weight: .semibold, design: .default))
                    .lineLimit(1)

                Spacer(minLength: 4)
            }
            .foregroundStyle(.primary)
            .frame(maxWidth: .infinity, minHeight: 40, alignment: .leading)
            .padding(.horizontal, 9)
            .background(
                NotchPalette.text.opacity(isCurrent ? 0.09 : 0.055),
                in: RoundedRectangle(cornerRadius: 9, style: .continuous)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(isCurrent || isSubmitting)
        .opacity(isSubmitting ? 0.55 : 1)
    }

    private func scheduleSearch(immediate: Bool) {
        searchTask?.cancel()
        let requestedQuery = query
        searchTask = Task { @MainActor in
            if immediate == false {
                try? await Task.sleep(for: .milliseconds(250))
            }
            guard Task.isCancelled == false else { return }
            await model.searchJiraAssignees(
                issueKey: issue.key,
                projectKey: issue.projectKey,
                query: requestedQuery
            )
        }
    }

    private func submit(_ selection: JiraAssigneeSelection) {
        guard isSubmitting == false else { return }
        searchTask?.cancel()
        Task { @MainActor in
            if case .success = await model.assignJiraIssue(
                issueKey: issue.key,
                selection: selection
            ) {
                dismiss()
            }
        }
    }
}
