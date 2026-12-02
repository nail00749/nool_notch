import SwiftUI

struct AISessionJiraAccessory: View {
    @ObservedObject var model: NotchViewModel
    let session: AISession
    let issueKey: String

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var isShowingTransitions = false
    @State private var isShowingAssignee = false
    @State private var isShowingWorklog = false
    @State private var isSubmittingWorklog = false
    @State private var didAddWorklog = false

    private var issue: JiraIssue? {
        model.linkedJiraIssue(for: session)
    }

    private var transitionState: JiraTransitionState {
        model.jiraState.transitionsByIssueKey[issueKey] ?? .idle
    }

    private var assigneeState: JiraAssigneeState {
        model.jiraState.assigneesByIssueKey[issueKey] ?? .idle
    }

    private var suggestedWorklog: JiraWorklogDraft? {
        AISessionJiraLink.suggestedWorklog(for: session)
    }

    private var worklogPresentation: Binding<Bool> {
        Binding(
            get: { isShowingWorklog },
            set: { isPresented in
                var transaction = Transaction()
                transaction.disablesAnimations =
                    JiraWorklogPopoverAnimationPolicy.disablesAnimations(
                        isPresented: isPresented
                    )
                withTransaction(transaction) {
                    isShowingWorklog = isPresented
                }
            }
        )
    }

    var body: some View {
        VStack(spacing: 4) {
            HStack(spacing: 3) {
                Text("JIRA")
                    .foregroundStyle(NotchPalette.text.opacity(0.3))
                Text(issueKey)
                    .fontDesign(.monospaced)
                    .foregroundStyle(Color.signalCyan)
                    .lineLimit(1)
                Spacer(minLength: 1)
                if let issue {
                    Circle()
                        .fill(JiraStatusVisuals.color(for: issue.status))
                        .frame(width: 5, height: 5)
                        .help(issue.status.name)
                        .accessibilityLabel("Статус Jira: \(issue.status.name)")
                }
            }
            .font(.system(size: 7, weight: .bold, design: .default))
            .frame(width: 82)

            jiraContent
        }
        .padding(5)
        .frame(width: 94, alignment: .top)
        .frame(minHeight: 108, alignment: .top)
        .background(
            LinearGradient(
                colors: [Color.signalCyan.opacity(0.09), NotchPalette.text.opacity(0.03)],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            ),
            in: RoundedRectangle(cornerRadius: 10, style: .continuous)
        )
        .overlay {
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .stroke(Color.signalCyan.opacity(0.13), lineWidth: 1)
        }
        .padding(.vertical, 6)
        .help(issue?.summary ?? "Jira \(issueKey)")
        .animation(
            reduceMotion ? nil : .easeOut(duration: 0.18),
            value: issue?.id
        )
        .onChange(of: model.transientSurfaceDismissalRequest) { _, _ in
            isShowingTransitions = false
            isShowingAssignee = false
            worklogPresentation.wrappedValue = false
        }
    }

    @ViewBuilder
    private var jiraContent: some View {
        if let issue {
            LazyVGrid(
                columns: [GridItem(.fixed(40)), GridItem(.fixed(40))],
                spacing: 2
            ) {
                jiraActionButton(
                    title: "Jira",
                    icon: "arrow.up.forward.app",
                    tint: .signalCyan,
                    help: "Открыть \(issue.key)"
                ) {
                    model.openJiraIssue(issue)
                }

                jiraActionButton(
                    title: "Статус",
                    icon: "arrow.triangle.2.circlepath",
                    tint: JiraStatusVisuals.color(for: issue.status),
                    help: "Изменить статус"
                ) {
                    model.transientSurfaceDidPresent(.jiraTransitions(issue.key))
                    isShowingTransitions = true
                    Task { await model.loadJiraTransitions(for: issue.key) }
                }
                .popover(isPresented: $isShowingTransitions, arrowEdge: .bottom) {
                    JiraTransitionPopover(
                        model: model,
                        issue: issue,
                        state: transitionState,
                        dismiss: { isShowingTransitions = false }
                    )
                    .onDisappear {
                        model.transientSurfaceDidDisappear(.jiraTransitions(issue.key))
                    }
                }

                jiraActionButton(
                    title: "Исп.",
                    icon: "person.crop.circle",
                    tint: NotchPalette.text.opacity(0.64),
                    help: "Изменить исполнителя"
                ) {
                    model.transientSurfaceDidPresent(.jiraAssignee(issue.key))
                    isShowingAssignee = true
                }
                .popover(isPresented: $isShowingAssignee, arrowEdge: .bottom) {
                    JiraAssigneePopover(
                        model: model,
                        issue: issue,
                        state: assigneeState,
                        dismiss: { isShowingAssignee = false }
                    )
                    .onDisappear {
                        model.transientSurfaceDidDisappear(.jiraAssignee(issue.key))
                    }
                }

                if session.status == .completed, let suggestedWorklog {
                    worklogButton(issue: issue, draft: suggestedWorklog)
                }
            }
        } else if model.isLinkedJiraIssueLoading(for: session) {
            ProgressView()
                .controlSize(.mini)
                .tint(NotchPalette.text.opacity(0.46))
                .frame(width: 82, height: 82)
                .accessibilityLabel("Загружаю задачу Jira")
        } else if let error = model.linkedJiraError(for: session) {
            Button { model.retryLinkedJiraIssue(for: session) } label: {
                Image(systemName: "arrow.clockwise")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(Color.signalAmber)
                    .frame(width: 28, height: 28)
                    .background(Color.signalAmber.opacity(0.10), in: RoundedRectangle(cornerRadius: 8))
                    .frame(width: 40, height: 40)
                    .contentShape(Rectangle())
            }
            .buttonStyle(NotchButtonStyle())
            .help(error == .notConfigured ? "Подключи Jira в настройках" : error.safeRussianMessage)
            .accessibilityLabel("Повторить загрузку Jira")
            .frame(width: 82, height: 82)
        }
    }

    private func worklogButton(
        issue: JiraIssue,
        draft: JiraWorklogDraft
    ) -> some View {
        Button {
            model.transientSurfaceDidPresent(.jiraWorklog(issue.key))
            isShowingWorklog = true
        } label: {
            JiraWorklogIcon(size: 10)
                .foregroundStyle(didAddWorklog ? Color.signalMint : Color.black.opacity(0.82))
                .frame(width: 28, height: 28)
            .background(
                didAddWorklog ? Color.signalMint.opacity(0.12) : Color.signalMint,
                in: RoundedRectangle(cornerRadius: 8, style: .continuous)
            )
            .frame(width: 40, height: 40)
            .contentShape(Rectangle())
        }
        .buttonStyle(NotchButtonStyle())
        .disabled(isSubmittingWorklog || didAddWorklog)
        .help(didAddWorklog ? "Worklog добавлен" : "Добавить worklog")
        .accessibilityLabel(didAddWorklog ? "Worklog добавлен" : "Добавить worklog")
        .popover(isPresented: worklogPresentation, arrowEdge: .bottom) {
            JiraWorklogPopover(
                model: model,
                issue: issue,
                isSubmitting: $isSubmittingWorklog,
                initialDraft: draft
            ) {
                isSubmittingWorklog = false
                worklogPresentation.wrappedValue = false
                didAddWorklog = true
            }
            .onDisappear {
                model.transientSurfaceDidDisappear(.jiraWorklog(issue.key))
            }
        }
    }

    private func jiraActionButton(
        title: String,
        icon: String,
        tint: Color,
        help: String,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(tint)
                .frame(width: 28, height: 28)
                .background(tint.opacity(0.10), in: RoundedRectangle(cornerRadius: 8))
                .frame(width: 40, height: 40)
            .contentShape(Rectangle())
        }
        .buttonStyle(NotchButtonStyle())
        .help(help)
        .accessibilityLabel(title)
    }
}
