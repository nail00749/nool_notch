import Foundation

enum LauncherCategory: String, CaseIterable, Identifiable, Sendable {
    case all
    case applications
    case files
    case clipboard
    case ai

    var id: String { rawValue }

    var title: String {
        switch self {
        case .all: "Все"
        case .applications: "Приложения"
        case .files: "Файлы"
        case .clipboard: "Буфер обмена"
        case .ai: "AI"
        }
    }
}

struct LauncherResult: Identifiable, Hashable, Sendable {
    let id: String
    let title: String
    let subtitle: String
    let payload: LauncherPayload
}

enum LauncherPayload: Hashable, Sendable {
    case application(URL)
    case file(URL)
    case clipboard(UUID)
    case snippet(UUID)
    case calculation(String)
    case language(LauncherLanguageCardData)
    case nool(id: String, kind: LauncherNoolKind)
    case windowAction(WindowLayoutAction)
    case windowLayout(UUID)
    case windowLayoutManager
    case workspace(UUID)
    case workspaceManager
    case speedTest
    case networkDiagnostics
    case screenTextCapture
    case mirror
    case cleaningMode
    case macCleaner
    case macCleanerUninstaller
    case displayMode(displayUUID: String, modeID: UInt32)
    case displayMain(displayUUID: String)
}

enum LauncherNoolKind: String, Hashable, Sendable {
    case jira, session, event
    var title: String {
        switch self { case .jira: "Jira"; case .session: "AI-сессия"; case .event: "Встреча" }
    }
    var symbol: String {
        switch self { case .jira: "checkmark.square"; case .session: "sparkles"; case .event: "calendar" }
    }
}

extension LauncherResult {
    static func displayCommands(displays: [DisplayInfo], query: String,
                                category: LauncherCategory) -> [LauncherResult] {
        guard category == .all, !query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return [] }
        return displays.filter(\.isEnabled).flatMap { display in
            let main = display.isMain ? [] : [LauncherResult(
                id: "display:main:\(display.id)", title: "Главный дисплей: \(display.name)",
                subtitle: "Сделать основным · монитор · display main",
                payload: .displayMain(displayUUID: display.id)
            )]
            return main + display.modes.filter { $0.id != display.currentMode?.id }.map { mode in
                LauncherResult(id: "display:mode:\(display.id):\(mode.id)",
                               title: "Разрешение \(mode.label)",
                               subtitle: "\(display.name) · \(mode.width)x\(mode.height) · монитор · display resolution",
                               payload: .displayMode(displayUUID: display.id, modeID: mode.id))
            }
        }
    }

    static func screenTextCommands(query: String, category: LauncherCategory) -> [LauncherResult] {
        guard category == .all, !query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return [] }
        return [LauncherResult(id: "screen:text", title: "Текст с экрана",
                               subtitle: "Выделить область · скриншот · распознать · OCR · screen capture · перевод · AI",
                               payload: .screenTextCapture)]
    }

    static func mirrorCommands(query: String, category: LauncherCategory) -> [LauncherResult] {
        guard category == .all, !query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return [] }
        return [LauncherResult(id: "mirror:open", title: "Зеркало — вебкамера",
                               subtitle: "Быстро посмотреть в вебку · камера · mirror · webcam · camera",
                               payload: .mirror)]
    }

    static func cleaningModeCommands(query: String, category: LauncherCategory) -> [LauncherResult] {
        guard category == .all, !query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return [] }
        return [LauncherResult(
            id: "cleaning:open",
            title: "Режим чистки — экран и клавиатура",
            subtitle: "Заблокировать клавиатуру и затемнить экран · замок · clean · lock · keyboard · screen",
            payload: .cleaningMode
        )]
    }

    static func macCleanerCommands(query: String, category: LauncherCategory) -> [LauncherResult] {
        guard category == .all, !query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return [] }
        return [
            LauncherResult(
                id: "maccleaner:open",
                title: "Очистка Mac — кэш, мусор и диск",
                subtitle: "Очистить кэши, логи, Xcode, мессенджеры, крупные файлы · cleanmymac · vorssaint · cleaner",
                payload: .macCleaner
            ),
            LauncherResult(
                id: "maccleaner:uninstaller",
                title: "Деинсталлятор приложений — удаление и хвосты",
                subtitle: "Удалить программу полностью с кэшами и настройками · uninstaller · leftovers · app cleaner",
                payload: .macCleanerUninstaller
            )
        ]
    }

    static func speedTestCommands(query: String, category: LauncherCategory) -> [LauncherResult] {
        guard category == .all, !query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return [] }
        return [LauncherResult(id: "speedtest:open", title: "Speedtest — проверка скорости",
                               subtitle: "Интернет · сеть · Москва · Германия · Франкфурт · пинг · speed test",
                               payload: .speedTest),
                LauncherResult(id: "network:diagnostics", title: "Диагностика интернета",
                               subtitle: "Шлюз · роутер · DNS · задержка · потери · ping · network diagnostics",
                               payload: .networkDiagnostics)]
    }

    static func windowCommands(layouts: [SavedWindowLayout], query: String,
                               category: LauncherCategory) -> [LauncherResult] {
        guard category == .all, !query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return [] }
        return WindowLayoutAction.allCases.map { action in
            LauncherResult(id: "window:\(action.rawValue)", title: "Окно: \(action.title)",
                           subtitle: "Управление окнами · window \(action.rawValue)", payload: .windowAction(action))
        } + [LauncherResult(id: "window:manager", title: "Окна и раскладки",
                            subtitle: "Сохранить и восстановить расположение окон · layouts",
                            payload: .windowLayoutManager)]
          + layouts.map { layout in
              LauncherResult(id: "layout:\(layout.id)", title: "Раскладка: \(layout.name)",
                             subtitle: "Восстановить открытые окна · layout", payload: .windowLayout(layout.id))
          }
    }

    static func workspaceCommands(workspaces: [SavedWorkspace], query: String,
                                  category: LauncherCategory) -> [LauncherResult] {
        guard category == .all, !query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return [] }
        let manager = LauncherResult(id: "workspace:manager", title: "Рабочие пространства",
                                     subtitle: "Создать или изменить набор приложений, папок и сайтов · workspaces",
                                     payload: .workspaceManager)
        return [manager] + workspaces.map { workspace in
            let contents = workspace.entries.map(\.title).joined(separator: " · ")
            return LauncherResult(id: "workspace:\(workspace.id)",
                                  title: "Пространство: \(workspace.name)",
                                  subtitle: "Запустить всё вместе · \(contents)",
                                  payload: .workspace(workspace.id))
        }
    }

    init(nool result: UnifiedSearchResult) {
        let kind: LauncherNoolKind
        switch result { case .issue: kind = .jira; case .session: kind = .session; case .event: kind = .event }
        self.init(id: "nool:\(result.id)", title: result.title, subtitle: result.subtitle,
                  payload: .nool(id: result.id, kind: kind))
    }
}
