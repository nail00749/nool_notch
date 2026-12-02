import SwiftUI

struct AISessionRow: View {
    @ObservedObject var model: NotchViewModel
    let session: AISession
    let sourceName: String
    let isResponding: Bool
    let responseError: String?
    let onOpen: () -> Void
    let onRespond: (AISessionResponse) -> Void

    @State private var answers: [String: String] = [:]
    @State private var showsIntegrationDetails = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(spacing: 0) {
            HStack(alignment: .top, spacing: 6) {
                Button(action: onOpen) {
                    HStack(alignment: .top, spacing: 7) {
                        Image(systemName: sourceIcon)
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(statusColor.opacity(0.7))
                            .frame(width: 16, height: 16)
                        VStack(alignment: .leading, spacing: 3) {
                            HStack(spacing: 6) {
                                Text(session.title)
                                    .font(.system(size: 11, weight: .semibold))
                                    .foregroundStyle(NotchPalette.text.opacity(0.85))
                                    .lineLimit(1)
                                statusBadge
                                if session.isStale { staleBadge }
                            }

                            HStack(spacing: 5) {
                                Text(sourceName)
                                if let workspace = session.workspaceName {
                                    Text("·")
                                    Text(workspace)
                                }
                                if let modelName = session.modelName, modelName.isEmpty == false {
                                    Text("·")
                                    Text(modelName)
                                }
                            }
                            .font(.system(size: 9, weight: .medium, design: .default))
                            .foregroundStyle(NotchPalette.text.opacity(0.36))
                            .lineLimit(1)
                        }
                    }
                    .padding(.vertical, 5)
                    .frame(
                        maxWidth: .infinity,
                        minHeight: 40,
                        alignment: .topLeading
                    )
                    .contentShape(Rectangle())
                }
                .buttonStyle(NotchButtonStyle())
                .accessibilityLabel(sessionAccessibilityLabel)
                .accessibilityHint("Открыть сессию в \(sourceName)")

                sessionDuration
                    .padding(.top, 7)
            }

            if hasIntegrationDetails {
                integrationDetails
            }

            if let request = session.attentionRequest {
                Divider()
                    .overlay(NotchPalette.text.opacity(0.06))
                    .padding(.horizontal, 10)
                AISessionAttentionControls(
                    request: request,
                    statusColor: statusColor,
                    isResponding: isResponding,
                    answers: $answers,
                    onRespond: onRespond
                )
                .padding(8)
            } else if session.status.needsAttention {
                HStack(spacing: 6) {
                    Image(systemName: "arrow.up.forward.app")
                    Text("Открой \(sourceName), чтобы ответить")
                    Spacer(minLength: 0)
                }
                .font(.system(size: 9, weight: .medium, design: .default))
                .foregroundStyle(NotchPalette.text.opacity(0.38))
                .padding(.horizontal, 11)
                .padding(.bottom, 9)
            }

            if let responseError {
                Text(responseError)
                    .font(.system(size: 8, weight: .medium, design: .default))
                    .foregroundStyle(Color.signalCoral)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 11)
                    .padding(.bottom, 8)
            }
        }
        .animation(
            reduceMotion ? .linear(duration: 0.01) : .easeOut(duration: 0.18),
            value: session.status
        )
    }

    private var sourceIcon: String {
        let source = sourceName.lowercased()
        if source.contains("codex") { return "chevron.left.forwardslash.chevron.right" }
        if source.contains("claude") { return "sparkles" }
        return "terminal.fill"
    }

    private var sessionAccessibilityLabel: String {
        var context = [sourceName, statusLabel, session.title]
        if session.isStale { context.append("Данные неактуальны") }
        if let workspace = session.workspaceName { context.append("Проект: \(workspace)") }
        if let modelName = session.modelName, !modelName.isEmpty {
            context.append("Модель: \(modelName)")
        }
        return context.joined(separator: ", ")
    }

    private var statusBadge: some View {
        Text(statusLabel)
            .font(.system(size: 8, weight: .medium))
            .foregroundStyle(session.status.needsAttention ? Color.signalAmber : NotchPalette.text.opacity(0.35))
            .lineLimit(1)
    }

    private var staleBadge: some View {
        Image(systemName: "clock.badge.exclamationmark")
            .font(.system(size: 8, weight: .medium))
            .foregroundStyle(Color.signalAmber.opacity(0.7))
            .help("Данные неактуальны")
    }

    private var sessionActivityColumn: some View {
        VStack(spacing: 3) {
            HStack(spacing: 3) {
                Text(codeReviewLabel)
                    .font(.system(size: 7, weight: .bold, design: .default))
                    .foregroundStyle(NotchPalette.text.opacity(0.3))
                Spacer(minLength: 2)
            }

            if showsCodeReviewAccessory {
                AISessionCodeReviewAccessory(
                    state: model.codeReviewState(for: session),
                    newActivityCount: model.newReviewActivityCount(for: session),
                    onOpen: { request in model.openCodeReview(request, for: session) }
                )
            }
        }
        .padding(4)
        .frame(width: 118, alignment: .top)
        .frame(minHeight: 60, alignment: .top)
        .background(NotchPalette.text.opacity(0.035), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .stroke(NotchPalette.text.opacity(0.055), lineWidth: 1)
        }
        .padding(.vertical, 6)
    }

    @ViewBuilder
    private var sessionDuration: some View {
        if session.accumulatedActiveDuration != nil {
            TimelineView(.animation(minimumInterval: 1, paused: session.status != .running)) { context in
                let seconds = Int(max(0, session.activeDuration(at: context.date) ?? 0))
                let formattedDuration = seconds >= 3600
                    ? String(format: "%d:%02d:%02d", seconds / 3600, (seconds / 60) % 60, seconds % 60)
                    : String(format: "%02d:%02d", seconds / 60, seconds % 60)
                Text(formattedDuration)
                    .font(.system(size: 10, weight: .medium, design: .monospaced))
                    .monospacedDigit()
                    .foregroundStyle(NotchPalette.text.opacity(0.5))
                    .help("Время активной работы")
                    .accessibilityLabel("Время активной работы")
                    .accessibilityValue(formattedDuration)
            }
        } else {
            Text(session.lastActivity, style: .relative)
                .font(.system(size: 9, weight: .medium))
                .monospacedDigit()
                .foregroundStyle(NotchPalette.text.opacity(0.36))
                .help("Последняя активность")
        }
    }

    private var hasIntegrationDetails: Bool {
        showsCodeReviewAccessory || model.jiraIssueKey(for: session) != nil
    }

    private var integrationDetails: some View {
        VStack(alignment: .leading, spacing: 0) {
            Button {
                withAnimation(reduceMotion ? nil : .easeOut(duration: 0.18)) {
                    showsIntegrationDetails.toggle()
                }
            } label: {
                HStack(spacing: 6) {
                    if showsCodeReviewAccessory {
                        Image(systemName: "arrow.triangle.branch")
                        Text(codeReviewLabel)
                        if model.newReviewActivityCount(for: session) > 0 {
                            Circle().fill(Color.signalAmber).frame(width: 5, height: 5)
                        }
                    }
                    if let issueKey = model.jiraIssueKey(for: session) {
                        if showsCodeReviewAccessory { Text("·") }
                        Image(systemName: "link")
                        Text(issueKey).foregroundStyle(Color.signalCyan)
                    }
                    Spacer(minLength: 0)
                    Image(systemName: showsIntegrationDetails ? "chevron.up" : "chevron.down")
                }
                .font(.system(size: 9, weight: .semibold))
                .foregroundStyle(NotchPalette.text.opacity(0.55))
                .padding(.leading, 23)
                .padding(.trailing, 2)
                .frame(maxWidth: .infinity, minHeight: 40)
                .contentShape(Rectangle())
            }
            .buttonStyle(NotchButtonStyle())
            .disabled(model.isTransientSurfaceVisible)
            .accessibilityHint("Показать или скрыть действия Git и Jira")
            .accessibilityValue(showsIntegrationDetails ? "Развёрнуто" : "Свёрнуто")

            if showsIntegrationDetails {
                VStack(alignment: .leading, spacing: 3) {
                    if let jiraTitle = model.linkedJiraIssue(for: session)?.summary {
                        Text(jiraTitle)
                            .font(.system(size: 10, weight: .medium))
                            .foregroundStyle(NotchPalette.secondary)
                            .lineLimit(2)
                    }
                    HStack(alignment: .top, spacing: 10) {
                        if showsCodeReviewAccessory { sessionActivityColumn }
                        if let issueKey = model.jiraIssueKey(for: session) {
                            AISessionJiraAccessory(model: model, session: session, issueKey: issueKey)
                        }
                        Spacer(minLength: 0)
                    }
                }
                .padding(.horizontal, 12)
                .padding(.bottom, 6)
            }
        }
    }

    private var codeReviewLabel: String {
        switch model.codeReviewState(for: session).snapshot?.request?.provider {
        case .github: "GITHUB"
        case .gitlab: "GITLAB"
        case nil: "GIT"
        }
    }

    private var showsCodeReviewAccessory: Bool {
        guard session.workspacePath?.isEmpty == false else { return false }
        if case .idle = model.codeReviewState(for: session) { return false }
        return true
    }

    private var statusLabel: String {
        switch session.status {
        case .running: "Работает"
        case .waitingForApproval: "Ждёт подтверждения"
        case .waitingForInput: "Ждёт ответа"
        case .completed: "Готово"
        case .failed: "Ошибка"
        case .unknown: "Неизвестно"
        }
    }

    private var statusColor: Color {
        switch session.status {
        case .running: .signalMint
        case .waitingForApproval: .signalAmber
        case .waitingForInput: .signalCyan
        case .completed: NotchPalette.text.opacity(0.42)
        case .failed: .signalCoral
        case .unknown: NotchPalette.text.opacity(0.28)
        }
    }
}
