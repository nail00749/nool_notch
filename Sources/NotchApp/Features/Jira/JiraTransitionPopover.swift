import SwiftUI

struct JiraTransitionPopover: View {
    @ObservedObject var model: NotchViewModel
    let issue: JiraIssue
    let state: JiraTransitionState
    let dismiss: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(issue.key)
                .font(.system(size: 10, weight: .bold, design: .monospaced))
                .foregroundStyle(.secondary)

            VStack(alignment: .leading, spacing: 5) {
                Text("Текущий статус")
                    .font(.system(size: 9, weight: .medium, design: .default))
                    .foregroundStyle(.secondary)

                JiraStatusBadge(status: issue.status, showsCurrentMark: true)
            }

            Divider()
                .overlay(NotchPalette.text.opacity(0.08))

            switch state {
            case .idle, .loading:
                progress("Загружаю переходы…")
            case .loaded(let transitions):
                transitionButtons(transitions)
            case .submitting(let transitions):
                progress("Применяю статус…")
                transitionButtons(transitions, disabled: true)
            case .failed(let error, let previous):
                Text(error.safeRussianMessage)
                    .font(.system(size: 10, weight: .medium, design: .default))
                    .foregroundStyle(.red)
                    .fixedSize(horizontal: false, vertical: true)
                if let previous {
                    transitionButtons(previous)
                }
            }
        }
        .padding(12)
        .frame(width: 230)
    }

    private func progress(_ text: String) -> some View {
        HStack(spacing: 8) {
            ProgressView().controlSize(.small)
            Text(text)
                .font(.system(size: 10, weight: .medium, design: .default))
        }
    }

    @ViewBuilder
    private func transitionButtons(
        _ transitions: [JiraTransition],
        disabled: Bool = false
    ) -> some View {
        let presentation = JiraStatusSelectionPresentation(
            currentStatus: issue.status,
            transitions: transitions
        )

        if presentation.availableTransitions.isEmpty {
            Text("Других доступных статусов нет")
                .font(.system(size: 10, weight: .medium, design: .default))
                .foregroundStyle(.secondary)
        } else {
            Text("Перевести в")
                .font(.system(size: 9, weight: .medium, design: .default))
                .foregroundStyle(.secondary)

            ForEach(presentation.availableTransitions) { transition in
                Button {
                    dismiss()
                    Task {
                        await model.submitJiraTransition(
                            issueKey: issue.key,
                            transition: transition
                        )
                    }
                } label: {
                    HStack(spacing: 8) {
                        Circle()
                            .fill(JiraStatusVisuals.color(for: transition.toStatus))
                            .frame(width: 6, height: 6)

                        VStack(alignment: .leading, spacing: 1) {
                            Text(transition.toStatus.name)
                                .font(.system(size: 11, weight: .semibold, design: .default))

                            if transition.name != transition.toStatus.name {
                                Text(transition.name)
                                    .font(.system(size: 8, weight: .medium, design: .default))
                                    .foregroundStyle(.secondary)
                            }
                        }

                        Spacer(minLength: 4)

                        Image(systemName: "chevron.right")
                            .font(.system(size: 8, weight: .bold))
                            .foregroundStyle(.secondary)
                    }
                    .foregroundStyle(.primary)
                    .frame(maxWidth: .infinity, minHeight: 40, alignment: .leading)
                    .padding(.horizontal, 9)
                    .background(
                        NotchPalette.text.opacity(0.06),
                        in: RoundedRectangle(cornerRadius: 9, style: .continuous)
                    )
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disabled(disabled)
                .opacity(disabled ? 0.55 : 1)
            }
        }
    }
}
