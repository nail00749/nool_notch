import Foundation
import SwiftUI

enum JiraPanelMode: String, CaseIterable, Identifiable {
    case mine
    case pinned

    var id: String { rawValue }

    var title: String {
        switch self {
        case .mine: "Задачи"
        case .pinned: "Закреп."
        }
    }
}

enum JiraIssueSortOption: String, CaseIterable, Identifiable {
    case priority
    case dueDate
    case updated

    var id: String { rawValue }

    var title: String {
        switch self {
        case .priority: "Приоритет"
        case .dueDate: "Срок"
        case .updated: "Обновление"
        }
    }
}

enum JiraIssueQuickFilter: String, CaseIterable, Identifiable {
    case inProgress
    case overdue
    case highPriority

    var id: String { rawValue }

    var title: String {
        switch self {
        case .inProgress: "В работе"
        case .overdue: "Просрочено"
        case .highPriority: "Высокий приоритет"
        }
    }

    var systemImage: String {
        switch self {
        case .inProgress: "clock.arrow.circlepath"
        case .overdue: "calendar.badge.exclamationmark"
        case .highPriority: "flag.fill"
        }
    }
}

enum JiraIssueFilterPolicy {
    static func filteredIssues(
        _ issues: [JiraIssue],
        active filters: Set<JiraIssueQuickFilter>,
        now: Date = .now,
        calendar: Calendar = .current
    ) -> [JiraIssue] {
        guard filters.isEmpty == false else { return issues }

        return issues.filter { issue in
            filters.allSatisfy { filter in
                switch filter {
                case .inProgress:
                    return issue.status.categoryKey.lowercased() == "indeterminate"
                case .overdue:
                    guard let dueDate = issue.dueDate else { return false }
                    return JiraIssuePresentation.isOverdue(
                        dueDate,
                        relativeTo: now,
                        calendar: calendar
                    )
                case .highPriority:
                    return isHighPriority(issue.priorityName)
                }
            }
        }
    }

    static func isHighPriority(_ name: String?) -> Bool {
        guard let name else { return false }
        return ["high", "highest", "critical"].contains(
            name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        )
    }
}

enum JiraIssuePresentation {
    static func dueDateText(
        _ dueDate: Date,
        relativeTo now: Date = .now,
        calendar: Calendar = .current
    ) -> String {
        let today = calendar.startOfDay(for: now)
        let dueDay = calendar.startOfDay(for: dueDate)
        let dayDifference = calendar.dateComponents([.day], from: today, to: dueDay).day ?? 0

        switch dayDifference {
        case ..<0:
            return "Просрочено на \(abs(dayDifference)) д."
        case 0:
            return "Сегодня"
        case 1:
            return "Завтра"
        default:
            return dueDate.formatted(date: .abbreviated, time: .omitted)
        }
    }

    static func isOverdue(
        _ dueDate: Date,
        relativeTo now: Date = .now,
        calendar: Calendar = .current
    ) -> Bool {
        calendar.startOfDay(for: dueDate) < calendar.startOfDay(for: now)
    }
}

enum JiraPanelConnectionIntent: Equatable {
    case openSettings
}

struct JiraPanelConnectionRecoveryPresentation: Equatable {
    let title: String
    let detail: String
    let actionTitle: String
    let intent: JiraPanelConnectionIntent
}

enum JiraPanelConnectionRecoveryPolicy {
    static func presentation(
        for state: JiraConnectionState
    ) -> JiraPanelConnectionRecoveryPresentation? {
        switch state {
        case .notConfigured:
            JiraPanelConnectionRecoveryPresentation(
                title: "Подключите Jira",
                detail: "Откройте Настройки и укажите Base URL и PAT.",
                actionTitle: "Подключить Jira",
                intent: .openSettings
            )
        case .failed(.unauthorized):
            JiraPanelConnectionRecoveryPresentation(
                title: "PAT недействителен",
                detail: "Укажите новый PAT в настройках Jira.",
                actionTitle: "Открыть настройки",
                intent: .openSettings
            )
        default:
            nil
        }
    }
}

enum JiraLoadedIssueNoticePolicy {
    static func text(visibleCount: Int, total: Int) -> String? {
        guard total > visibleCount else { return nil }
        return "Показано \(visibleCount) из \(total) задач"
    }
}

enum JiraWorklogPopoverAnimationPolicy {
    static func disablesAnimations(isPresented: Bool) -> Bool {
        !isPresented
    }
}

enum JiraStatusVisuals {
    static func color(for status: JiraStatus) -> Color {
        switch status.categoryKey.lowercased() {
        case "new": Color.signalCyan
        case "indeterminate": Color.signalAmber
        case "done": NotchPalette.accent
        default: NotchPalette.text.opacity(0.55)
        }
    }

    static func iconName(for status: JiraStatus) -> String {
        switch status.categoryKey.lowercased() {
        case "new": "circle"
        case "indeterminate": "clock.arrow.circlepath"
        case "done": "checkmark.circle.fill"
        default: "arrow.triangle.2.circlepath"
        }
    }
}

extension JiraAPIError {
    var safeRussianMessage: String {
        switch self {
        case .invalidBaseURL: "Проверьте адрес Jira."
        case .invalidWorklog: "Укажите время и описание работы."
        case .notConfigured: "Подключите Jira в Настройках."
        case .unauthorized: "Проверьте PAT."
        case .forbidden: "Недостаточно прав Jira."
        case .rateLimited: "Слишком много запросов. Попробуйте позже."
        case .server: "Jira временно недоступна."
        case .http: "Jira вернула ошибку."
        case .invalidResponse, .decoding: "Не удалось прочитать ответ Jira."
        case .network: "Нет связи с Jira."
        }
    }
}
