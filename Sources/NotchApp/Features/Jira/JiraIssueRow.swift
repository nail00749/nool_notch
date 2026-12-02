import AppKit
import SwiftUI

struct JiraIssueRow: View {
    @ObservedObject var model: NotchViewModel
    let issue: JiraIssue

    @State private var isShowingTransitions = false
    @State private var isShowingWorklog = false
    @State private var isShowingAssignee = false
    @State private var didCopyKey = false
    @State private var didAddWorklog = false
    @State private var isSubmittingWorklog = false

    private var transitionState: JiraTransitionState {
        model.jiraState.transitionsByIssueKey[issue.key] ?? .idle
    }

    private var isTransitionBusy: Bool {
        switch transitionState {
        case .loading, .submitting:
            true
        default:
            false
        }
    }

    private var assigneeState: JiraAssigneeState {
        model.jiraState.assigneesByIssueKey[issue.key] ?? .idle
    }

    private var isAssigneeBusy: Bool {
        if case .submitting = assigneeState { return true }
        return false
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
        HStack(spacing: 10) {
            RoundedRectangle(cornerRadius: 2, style: .continuous)
                .fill(categoryColor)
                .frame(width: 4)

            Button(action: openIssue) {
                VStack(alignment: .leading, spacing: 5) {
                    HStack(spacing: 7) {
                        Text(issue.key)
                            .font(.system(size: 10, weight: .bold, design: .monospaced))
                            .foregroundStyle(Color.signalCyan)

                        JiraStatusBadge(status: issue.status)
                    }

                    Text(issue.summary)
                        .font(.system(size: 11, weight: .semibold, design: .default))
                        .foregroundStyle(NotchPalette.text)
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)

                    HStack(spacing: 8) {
                        Label(
                            issue.assignee?.displayName ?? "Без исполнителя",
                            systemImage: issue.assignee == nil ? "person.slash" : "person.fill"
                        )
                        .foregroundStyle(NotchPalette.text.opacity(0.48))

                        if let priority = issue.priorityName {
                            Label(priority, systemImage: "flag.fill")
                                .foregroundStyle(priorityColor(for: priority))
                        }
                        if let dueDate = issue.dueDate {
                            Label(
                                JiraIssuePresentation.dueDateText(dueDate),
                                systemImage: "calendar"
                            )
                            .foregroundStyle(
                                JiraIssuePresentation.isOverdue(dueDate)
                                    ? Color.signalCoral
                                    : NotchPalette.text.opacity(0.4)
                            )
                        }
                    }
                    .font(.system(size: 9, weight: .medium, design: .default))
                    .lineLimit(1)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(NotchButtonStyle())
            .accessibilityLabel(
                "Открыть \(issue.key): \(issue.summary). Статус: \(issue.status.name)"
            )

            Grid(horizontalSpacing: 2, verticalSpacing: 2) {
                GridRow {
                    Button(action: copyIssueKey) {
                        Image(systemName: didCopyKey ? "checkmark" : "doc.on.doc")
                            .font(.system(size: 9, weight: .semibold))
                            .foregroundStyle(didCopyKey ? NotchPalette.accent : NotchPalette.text.opacity(0.58))
                            .frame(width: 30, height: 30)
                            .background(
                                NotchPalette.text.opacity(0.07),
                                in: RoundedRectangle(cornerRadius: 8, style: .continuous)
                            )
                            .padding(5)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(NotchButtonStyle())
                    .help(didCopyKey ? "Ключ скопирован" : "Скопировать \(issue.key)")
                    .accessibilityLabel("Скопировать ключ \(issue.key)")

                    Button {
                        guard !isAssigneeBusy else { return }
                        model.transientSurfaceDidPresent(.jiraAssignee(issue.key))
                        isShowingAssignee = true
                    } label: {
                        Group {
                            if isAssigneeBusy {
                                ProgressView()
                                    .controlSize(.small)
                            } else {
                                Image(systemName: issue.assignee == nil ? "person.badge.plus" : "person.crop.circle")
                                    .font(.system(size: 10, weight: .semibold))
                            }
                        }
                        .foregroundStyle(Color.signalCyan)
                        .frame(width: 30, height: 30)
                        .background(
                            NotchPalette.text.opacity(0.07),
                            in: RoundedRectangle(cornerRadius: 8, style: .continuous)
                        )
                        .padding(5)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(NotchButtonStyle())
                    .disabled(isAssigneeBusy)
                    .help("Изменить исполнителя \(issue.key)")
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
                    .accessibilityLabel(
                        "Изменить исполнителя \(issue.key). Сейчас: \(issue.assignee?.displayName ?? "без исполнителя")"
                    )
                }

                GridRow {
                    Button {
                        guard !isSubmittingWorklog else { return }
                        model.transientSurfaceDidPresent(.jiraWorklog(issue.key))
                        isShowingWorklog = true
                    } label: {
                        Group {
                            if isSubmittingWorklog {
                                ProgressView()
                                    .controlSize(.small)
                            } else if didAddWorklog {
                                Image(systemName: "checkmark")
                                    .font(.system(size: 10, weight: .semibold))
                            } else {
                                JiraWorklogIcon(size: 10)
                            }
                        }
                        .foregroundStyle(
                            didAddWorklog ? NotchPalette.accent : NotchPalette.text.opacity(0.58)
                        )
                        .frame(width: 30, height: 30)
                        .background(
                            NotchPalette.text.opacity(0.07),
                            in: RoundedRectangle(cornerRadius: 8, style: .continuous)
                        )
                        .padding(5)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(NotchButtonStyle())
                    .disabled(isSubmittingWorklog)
                    .help(
                        isSubmittingWorklog
                            ? "Списание времени в \(issue.key)…"
                            : "Списать время в \(issue.key)"
                    )
                    .popover(isPresented: worklogPresentation, arrowEdge: .bottom) {
                        JiraWorklogPopover(
                            model: model,
                            issue: issue,
                            isSubmitting: $isSubmittingWorklog
                        ) {
                            isSubmittingWorklog = false
                            worklogPresentation.wrappedValue = false
                            didAddWorklog = true
                            Task { @MainActor in
                                try? await Task.sleep(for: .seconds(1.2))
                                didAddWorklog = false
                            }
                        }
                        .onDisappear {
                            model.transientSurfaceDidDisappear(.jiraWorklog(issue.key))
                        }
                    }
                    .accessibilityLabel("Списать время в задачу \(issue.key)")

                    Button {
                        model.transientSurfaceDidPresent(.jiraTransitions(issue.key))
                        isShowingTransitions = true
                        Task { await model.loadJiraTransitions(for: issue.key) }
                    } label: {
                        Group {
                            if isTransitionBusy {
                                ProgressView()
                                    .controlSize(.small)
                            } else {
                                Image(systemName: "arrow.triangle.2.circlepath")
                                    .font(.system(size: 10, weight: .semibold))
                            }
                        }
                        .foregroundStyle(statusCategoryColor)
                        .frame(width: 30, height: 30)
                        .background(
                            NotchPalette.text.opacity(0.08),
                            in: RoundedRectangle(cornerRadius: 8, style: .continuous)
                        )
                        .padding(5)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(NotchButtonStyle())
                    .disabled(isTransitionBusy)
                    .help("Текущий статус: \(issue.status.name)")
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
                    .accessibilityLabel(
                        "Изменить статус \(issue.key). Текущий статус: \(issue.status.name)"
                    )
                }
            }
        }
        .padding(10)
        .background(
            NotchPalette.text.opacity(0.055),
            in: RoundedRectangle(cornerRadius: 15, style: .continuous)
        )
        .onChange(of: model.transientSurfaceDismissalRequest) { _, _ in
            worklogPresentation.wrappedValue = false
            isShowingTransitions = false
            isShowingAssignee = false
        }
    }

    private var categoryColor: Color {
        if isOverdue { return Color.signalCoral }
        return statusCategoryColor
    }

    private var statusCategoryColor: Color {
        JiraStatusVisuals.color(for: issue.status)
    }

    private var isOverdue: Bool {
        guard let dueDate = issue.dueDate else { return false }
        return JiraIssuePresentation.isOverdue(dueDate)
    }

    private func priorityColor(for priority: String) -> Color {
        switch priority.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() {
        case "critical", "highest": Color.signalCoral
        case "high": Color.signalAmber
        case "medium": Color.signalCyan
        case "low", "lowest": NotchPalette.text.opacity(0.34)
        default: NotchPalette.text.opacity(0.44)
        }
    }

    private func openIssue() {
        guard let baseURL = model.configuredJiraBaseURLString,
              let url = issue.browserURL(baseURL: baseURL) else { return }
        NSWorkspace.shared.open(url)
    }

    private func copyIssueKey() {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(issue.key, forType: .string)
        didCopyKey = true
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(1.2))
            didCopyKey = false
        }
    }
}
