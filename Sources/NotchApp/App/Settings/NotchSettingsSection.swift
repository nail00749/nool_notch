import Foundation

enum NotchSettingsGroup: String, CaseIterable, Identifiable {
    case core
    case notchAndDisplay
    case workspace
    case integrations

    var id: String { rawValue }

    var title: String {
        switch self {
        case .core: "Основное"
        case .notchAndDisplay: "Чёлка и экран"
        case .workspace: "Инструменты"
        case .integrations: "Сервисы"
        }
    }
}

enum NotchSettingsSection: String, CaseIterable, Identifiable {
    case general
    case notch
    case modules
    case permissions
    case gestures
    case lidEffect
    case liveWallpaper
    case systemMonitor
    case macCleaner
    case launcher
    case dock
    case fileConversion
    case displays
    case updates
    case limits
    case integrations
    case calendar
    case music
    case jira
    case homeAssistant
    case nooLLink

    var id: String { rawValue }

    var group: NotchSettingsGroup {
        switch self {
        case .general, .modules, .permissions, .updates:
            .core
        case .notch, .gestures, .displays, .lidEffect, .liveWallpaper:
            .notchAndDisplay
        case .launcher, .dock, .systemMonitor, .macCleaner, .fileConversion, .nooLLink:
            .workspace
        case .limits, .integrations, .calendar, .jira, .music, .homeAssistant:
            .integrations
        }
    }

    var title: String {
        switch self {
        case .general: "Основные"
        case .notch: "Чёлка"
        case .modules: "Модули"
        case .permissions: "Разрешения"
        case .gestures: "Жесты"
        case .lidEffect: "Крышка MacBook"
        case .liveWallpaper: "Живые обои"
        case .systemMonitor: "Мониторинг"
        case .macCleaner: "Очистка Mac"
        case .launcher: "Launcher"
        case .dock: "NooL Dock"
        case .fileConversion: "Конвертация"
        case .displays: "Дисплеи"
        case .updates: "Обновления"
        case .limits: "Лимиты"
        case .integrations: "Интеграции"
        case .calendar: "Календарь"
        case .music: "Музыка"
        case .jira: "Jira"
        case .homeAssistant: "Умный дом"
        case .nooLLink: "NooL Link"
        }
    }

    var subtitle: String {
        switch self {
        case .general: "Поведение, тема и запуск при входе"
        case .notch: "Макет, панели и быстрые действия"
        case .modules: "Включение и отключение функций"
        case .permissions: "Статус и запрос системных доступов"
        case .gestures: "Громкость и действия на чёлке"
        case .lidEffect: "Размытие и затемнение экрана"
        case .liveWallpaper: "Видео и сцены на рабочем столе"
        case .systemMonitor: "CPU, память, диск и сеть"
        case .macCleaner: "Кэши, мусор разработчика, крупные файлы и деинсталлятор"
        case .launcher: "Поиск, AI-чат и буфер обмена"
        case .dock: "Приложения, профили и виджеты"
        case .fileConversion: "Радиальное меню в Finder"
        case .displays: "Режимы мониторов и расположение чёлки"
        case .updates: "Версия и Homebrew"
        case .limits: "Источники квот и компактный индикатор"
        case .integrations: "GitHub, GitLab и PR/CI"
        case .calendar: "ICS-подписки, Яндекс и файлы .ics"
        case .music: "Источник текущего трека"
        case .jira: "Подключение, проекты и доски"
        case .homeAssistant: "Home Assistant: устройства, комнаты и избранное"
        case .nooLLink: "Общий буфер Mac и Windows"
        }
    }

    var iconName: String {
        switch self {
        case .general: "slider.horizontal.3"
        case .notch: "rectangle.topthird.inset.filled"
        case .modules: "square.grid.2x2"
        case .permissions: "lock.shield"
        case .gestures: "hand.draw"
        case .lidEffect: "laptopcomputer"
        case .liveWallpaper: "play.rectangle"
        case .systemMonitor: "chart.xyaxis.line"
        case .macCleaner: "bubbles.and.sparkles"
        case .launcher: "magnifyingglass"
        case .dock: "dock.rectangle"
        case .fileConversion: "doc.badge.gearshape"
        case .displays: "display.2"
        case .updates: "arrow.down.circle"
        case .limits: "gauge.with.dots.needle.67percent"
        case .integrations: "point.3.connected.trianglepath.dotted"
        case .calendar: "calendar"
        case .music: "waveform"
        case .jira: "checkmark.square"
        case .homeAssistant: "house.fill"
        case .nooLLink: "link.circle"
        }
    }

    var searchKeywords: String {
        switch self {
        case .general: "тема theme autostart автозапуск маскот линия hover"
        case .notch: "челка notch размер ширина высота кнопки панели"
        case .modules: "модули plugins функции включить выключить"
        case .permissions: "accessibility доступ экран уведомления календарь"
        case .gestures: "жесты свайп громкость volume клик"
        case .lidEffect: "крышка lid blur размытие"
        case .liveWallpaper: "обои wallpaper видео сцены"
        case .systemMonitor: "cpu gpu память ram диск сеть охлаждение вентиляторы"
        case .macCleaner: "очистка чистка cleaner cleanmymac vorssaint кэш мусор диск xcode деинсталлятор удаление uninstaller корзина"
        case .launcher: "лаунчер поиск clipboard буфер ai чат хоткей"
        case .dock: "док dock панель приложения виджеты"
        case .fileConversion: "конвертация файлы finder ocr pdf"
        case .displays: "дисплеи монитор экран расположение"
        case .updates: "обновления версия brew homebrew"
        case .limits: "лимиты квоты claude codex cursor usage"
        case .integrations: "github gitlab pr ci mr agents hooks"
        case .calendar: "календарь calendar ics яндекс yandex webcal ical события встречи"
        case .music: "музыка spotify apple music now playing плеер"
        case .jira: "джира jira задачи доски worklog token"
        case .homeAssistant: "дом умный дом home assistant свет розетки сенсоры шторы вентилятор ha"
        case .nooLLink: "link windows буфер синхронизация"
        }
    }

    func matches(query: String) -> Bool {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return true }
        let terms = trimmed.lowercased().split(separator: " ")
        let haystack = "\(title) \(subtitle) \(searchKeywords)".lowercased()
        return terms.allSatisfy { haystack.contains($0) }
    }

    var moduleID: AppModuleID? {
        switch self {
        case .gestures: .gestures
        case .lidEffect: .lidEffect
        case .liveWallpaper: .liveWallpaper
        case .systemMonitor: .systemMonitor
        case .macCleaner: .macCleaner
        case .dock: .dock
        case .fileConversion: .fileShelf
        case .limits: .quotas
        case .integrations: .agentInbox
        case .calendar: .calendar
        case .music: .music
        case .jira: .jira
        case .homeAssistant: .homeAssistant
        case .general, .notch, .modules, .permissions, .launcher, .displays, .updates, .nooLLink: nil
        }
    }

    static func settingsSection(for module: AppModuleID) -> NotchSettingsSection? {
        switch module {
        case .aiChat, .clipboard: .launcher
        case .agentInbox: .integrations
        case .quotas: .limits
        case .music: .music
        case .jira: .jira
        case .systemMonitor: .systemMonitor
        case .macCleaner: .macCleaner
        case .dock: .dock
        case .lidEffect: .lidEffect
        case .liveWallpaper: .liveWallpaper
        case .displays: .displays
        case .gestures: .gestures
        case .fileShelf: .fileConversion
        case .calendar: .calendar
        case .homeAssistant: .homeAssistant
        case .liveActivities, .textRecognition,
             .networkTools, .windowManagement, .scratchpad, .recentCaptures: nil
        }
    }
}
