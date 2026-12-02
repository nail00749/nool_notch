import SwiftUI

struct LauncherActionsView: View {
    @ObservedObject var model: LauncherModel
    let perform: (LauncherResultAction, LauncherResult) -> Void

    var body: some View {
        if let result = model.actionResult {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Действия").font(.headline)
                        Text(result.title).font(.caption).foregroundStyle(NotchPalette.secondary).lineLimit(1)
                    }
                    Spacer()
                    Button("Esc  Назад", action: model.closeActions).buttonStyle(.plain)
                }.padding(.horizontal, 14).padding(.top, 12)
                ScrollViewReader { proxy in
                    ScrollView {
                        VStack(spacing: 4) {
                            ForEach(Array(model.resultActions(for: result).enumerated()), id: \.element) { index, action in
                                Button { perform(action, result) } label: {
                                    HStack(spacing: 12) {
                                        RoundedRectangle(cornerRadius: 2)
                                            .fill(index == model.selectedActionIndex ? ObsidianTheme.mint : .clear)
                                            .frame(width: 3, height: 20)
                                        Image(systemName: action.symbol)
                                            .foregroundStyle(index == model.selectedActionIndex ? ObsidianTheme.mint : ObsidianTheme.textSecondary)
                                            .frame(width: 22)
                                        Text(action.title)
                                            .foregroundStyle(ObsidianTheme.textPrimary)
                                        Spacer()
                                        if index == model.selectedActionIndex {
                                            ObsidianKeycap(text: "↵", accented: true)
                                        }
                                    }
                                    .font(.system(size: 13, weight: .medium))
                                    .padding(.leading, 8).padding(.trailing, 14).frame(minHeight: 38)
                                    .background(index == model.selectedActionIndex ? LauncherSelectionStyle.background : .clear,
                                                in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                                    .overlay {
                                        if index == model.selectedActionIndex {
                                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                                .strokeBorder(ObsidianTheme.mint.opacity(0.28), lineWidth: 0.8)
                                        }
                                    }
                                    .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                                .accessibilityAddTraits(index == model.selectedActionIndex ? [.isSelected] : [])
                                .id(index)
                            }
                        }.padding(10)
                    }
                    .onChange(of: model.selectedActionIndex) { _, index in proxy.scrollTo(index) }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
    }
}

struct LauncherJiraActionView: View {
    @ObservedObject var source: NotchViewModel
    let destination: LauncherJiraDestination
    let close: () -> Void
    @State private var isSubmitting = false

    private var transitionState: JiraTransitionState { source.jiraState.transitionsByIssueKey[destination.issue.key] ?? .idle }
    private var isTransitionSubmitting: Bool {
        if case .submitting = transitionState { return true }
        return false
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text(destination.issue.summary).lineLimit(1)
                Spacer()
                Button("Esc  Назад", action: close).disabled(isSubmitting)
            }.font(.caption).padding(12)
            ScrollView {
                if destination.action == .jiraWorklog {
                    JiraWorklogPopover(model: source, issue: destination.issue, isSubmitting: $isSubmitting, onSuccess: close)
                } else {
                    JiraTransitionPopover(model: source, issue: destination.issue,
                                          state: transitionState,
                                          dismiss: {})
                }
            }
        }
        .task(id: destination.id) {
            if destination.action == .jiraStatus { await source.loadJiraTransitions(for: destination.issue.key) }
        }
        .onChange(of: isTransitionSubmitting) { wasSubmitting, submitting in
            if wasSubmitting, !submitting, case .idle = transitionState { close() }
        }
    }
}
