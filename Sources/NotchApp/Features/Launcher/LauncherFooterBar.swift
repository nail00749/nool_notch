import SwiftUI

struct LauncherFooterBar: View {
    @ObservedObject var model: LauncherModel
    let activate: (LauncherResult, Bool) -> Void
    let focusInput: () -> Void

    var body: some View {
        HStack(spacing: 10) {
            Text("NOOL")
                .font(.system(size: 10, weight: .bold))
                .tracking(2.2)
                .foregroundStyle(ObsidianTheme.mint.opacity(0.85))
            Text(model.showsQuickAI ? "Быстрый ответ AI" : (model.results.isEmpty ? "Launcher" : "\(model.results.count) рез."))
                .font(.system(size: 11))
                .foregroundStyle(ObsidianTheme.textMuted)
                .monospacedDigit()
            Spacer()
            trailingHints
            if model.modules.isEnabled(.aiChat), model.category == .all, model.selectedNoolEvent == nil,
               model.actionResult == nil, model.jiraActionDestination == nil {
                LauncherQuickAIButton(model: model, store: model.aiChat)
            }
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 6)
    }

    @ViewBuilder
    private var trailingHints: some View {
        if model.actionResult != nil {
            HStack(spacing: 6) {
                ObsidianKeycap(text: "↑↓")
                Text("Выбрать").font(.system(size: 11)).foregroundStyle(ObsidianTheme.textSecondary)
                ObsidianKeycap(text: "↵", accented: true)
                Text("Выполнить").font(.system(size: 11)).foregroundStyle(ObsidianTheme.textSecondary)
                ObsidianKeycap(text: "Esc")
            }
        } else if model.jiraActionDestination != nil {
            Text("Действие с задачей Jira")
                .font(.system(size: 11))
                .foregroundStyle(ObsidianTheme.textSecondary)
        } else if model.showsQuickAI {
            Button { model.closeQuickAI(); focusInput() } label: {
                HStack(spacing: 5) {
                    ObsidianKeycap(text: "Esc")
                    Text("К поиску").font(.system(size: 11)).foregroundStyle(ObsidianTheme.textSecondary)
                }.frame(minHeight: 30)
            }.buttonStyle(.plain)
        } else if model.selectedNoolEvent != nil {
            Button { model.selectedNoolEvent = nil } label: {
                HStack(spacing: 5) {
                    ObsidianKeycap(text: "Esc")
                    Text("Назад").font(.system(size: 11)).foregroundStyle(ObsidianTheme.textSecondary)
                }.frame(minHeight: 30)
            }.buttonStyle(.plain)
        } else if let selected = model.selectedResult {
            HStack(spacing: 10) {
                ObsidianKeycap(text: "↑↓")
                Button(action: model.toggleActions) {
                    HStack(spacing: 5) {
                        ObsidianKeycap(text: "⌘K")
                        Text("Действия").font(.system(size: 11)).foregroundStyle(ObsidianTheme.textSecondary)
                    }.frame(minHeight: 30)
                }.buttonStyle(.plain)
                if case .clipboard = selected.payload {
                    Button { activate(selected, true) } label: {
                        HStack(spacing: 5) {
                            ObsidianKeycap(text: "⌘↵")
                            Text("Вставить").font(.system(size: 11)).foregroundStyle(ObsidianTheme.textSecondary)
                        }.frame(minHeight: 30)
                    }.buttonStyle(.plain)
                }
                Button { activate(selected, false) } label: {
                    HStack(spacing: 5) {
                        Text(Self.primaryTitle(selected))
                            .font(.system(size: 11.5, weight: .semibold))
                            .foregroundStyle(ObsidianTheme.textPrimary)
                        ObsidianKeycap(text: "↵", accented: true)
                    }.frame(minHeight: 30)
                }.buttonStyle(.plain)
                ObsidianKeycap(text: "Esc")
            }
        }
    }

    private static func primaryTitle(_ result: LauncherResult) -> String {
        switch result.payload {
        case .application, .file, .nool, .windowLayoutManager, .workspaceManager, .speedTest, .networkDiagnostics, .screenTextCapture, .mirror, .macCleaner, .macCleanerUninstaller: "Открыть"
        case .cleaningMode: "Включить"
        case .windowAction, .windowLayout, .displayMode, .displayMain: "Применить"
        case .workspace: "Запустить"
        case .clipboard, .snippet, .calculation, .language: "Скопировать"
        }
    }
}
