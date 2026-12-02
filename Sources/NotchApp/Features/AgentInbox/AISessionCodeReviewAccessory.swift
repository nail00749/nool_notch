import SwiftUI

struct AISessionCodeReviewAccessory: View {
    let state: CodeReviewLoadState
    let newActivityCount: Int
    let onOpen: (CodeReviewRequest) -> Void

    @ViewBuilder
    var body: some View {
        if let request = state.snapshot?.request {
            HStack(spacing: 2) {
                statusIcon(
                    ciIcon(request.ciState),
                    color: ciColor(request.ciState),
                    help: ciHelp(request)
                )
                statusIcon(
                    mergeIcon(request.mergeState),
                    color: mergeColor(request.mergeState),
                    help: mergeHelp(request.mergeState)
                )
                statusIcon(
                    "text.bubble",
                    color: newActivityCount > 0 ? .signalAmber : NotchPalette.text.opacity(0.38),
                    help: newActivityCount > 0
                        ? "Новая reviewer activity"
                        : "Нет новой reviewer activity",
                    showsBadge: newActivityCount > 0
                )
                actionButton(
                    "arrow.up.right.square",
                    help: request.provider == .github ? "Открыть PR" : "Открыть MR"
                ) {
                    onOpen(request)
                }
            }
        } else {
            switch state {
            case .idle:
                EmptyView()
            case .loading:
                ProgressView()
                    .controlSize(.mini)
                    .tint(NotchPalette.text.opacity(0.46))
                    .frame(width: 40, height: 40)
                    .accessibilityLabel("Загружаю PR или MR")
            case .loaded(let snapshot):
                statusIcon(
                    "arrow.triangle.branch",
                    color: NotchPalette.text.opacity(0.3),
                    help: "Для ветки \(snapshot.repository.branch) нет открытого PR или MR"
                )
                .frame(width: 40, height: 40)
            case .failed(let error, _):
                statusIcon(
                    "exclamationmark.circle",
                    color: .signalAmber,
                    help: error.userMessage
                )
                .frame(width: 40, height: 40)
            }
        }
    }

    private func statusIcon(
        _ name: String,
        color: Color,
        help: String,
        showsBadge: Bool = false
    ) -> some View {
        Image(systemName: name)
            .font(.system(size: 10, weight: .semibold))
            .foregroundStyle(color)
            .frame(width: 22, height: 22)
            .background(color.opacity(0.09), in: RoundedRectangle(cornerRadius: 6, style: .continuous))
            .overlay(alignment: .topTrailing) {
                if showsBadge {
                    Circle()
                        .fill(Color.signalAmber)
                        .frame(width: 5, height: 5)
                }
            }
            .help(help)
            .accessibilityLabel(help)
    }

    private func actionButton(
        _ name: String,
        help: String,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Image(systemName: name)
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(NotchPalette.text.opacity(0.7))
                .frame(width: 26, height: 26)
                .background(
                    NotchPalette.text.opacity(0.065),
                    in: RoundedRectangle(cornerRadius: 8, style: .continuous)
                )
                .frame(width: 40, height: 40)
                .contentShape(Rectangle())
        }
        .buttonStyle(NotchButtonStyle())
        .help(help)
        .accessibilityLabel(help)
    }

    private func ciIcon(_ state: CodeCICheckState) -> String {
        switch state {
        case .none: "minus.circle"
        case .pending: "clock"
        case .passed: "checkmark.circle.fill"
        case .failed: "xmark.circle.fill"
        }
    }

    private func ciColor(_ state: CodeCICheckState) -> Color {
        switch state {
        case .none: NotchPalette.text.opacity(0.32)
        case .pending: .signalAmber
        case .passed: .signalMint
        case .failed: .signalCoral
        }
    }

    private func ciHelp(_ request: CodeReviewRequest) -> String {
        switch request.ciState {
        case .none: "Нет CI"
        case .pending: "CI выполняется"
        case .passed: "CI пройден"
        case .failed: "CI упал"
        }
    }

    private func mergeIcon(_ state: CodeMergeState) -> String {
        switch state {
        case .unknown: "questionmark.circle"
        case .ready: "arrow.triangle.merge"
        case .conflicting: "exclamationmark.triangle.fill"
        }
    }

    private func mergeColor(_ state: CodeMergeState) -> Color {
        switch state {
        case .unknown: NotchPalette.text.opacity(0.32)
        case .ready: .signalMint
        case .conflicting: .signalCoral
        }
    }

    private func mergeHelp(_ state: CodeMergeState) -> String {
        switch state {
        case .unknown: "Статус конфликтов неизвестен"
        case .ready: "Без конфликтов"
        case .conflicting: "Есть конфликты"
        }
    }
}
