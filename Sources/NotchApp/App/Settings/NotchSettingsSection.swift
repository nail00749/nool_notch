import Foundation

enum NotchSettingsSection: String, CaseIterable, Identifiable {
    case general
    case notch
    case modules
    case permissions
    case gestures
    case lidEffect
    case liveWallpaper
    case systemMonitor
    case launcher
    case dock
    case fileConversion
    case displays
    case updates
    case limits
    case integrations
    case music
    case jira
    case nooLLink

    var id: String { rawValue }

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
        case .launcher: "Launcher"
        case .dock: "NooL Dock"
        case .fileConversion: "Конвертация"
        case .displays: "Дисплеи"
        case .updates: "Обновления"
        case .limits: "Лимиты"
        case .integrations: "Интеграции"
        case .music: "Музыка"
        case .jira: "Jira"
        case .nooLLink: "NooL Link"
        }
    }

    var subtitle: String {
        switch self {
        case .general: "Поведение и оформление"
        case .notch: "Макет, панели и активности"
        case .modules: "Выберите нужные функции"
        case .permissions: "Статус и запрос системных доступов"
        case .gestures: "Громкость и действия на чёлке"
        case .lidEffect: "Размытие и затемнение экрана"
        case .liveWallpaper: "Видео на рабочем столе"
        case .systemMonitor: "CPU, память, диск и сеть"
        case .launcher: "Поиск и буфер обмена"
        case .dock: "Приложения и виджеты"
        case .fileConversion: "Радиальное меню в Finder"
        case .displays: "Режимы мониторов и расположение чёлки"
        case .updates: "Версия и Homebrew"
        case .limits: "Источники и компактный индикатор"
        case .integrations: "GitHub, GitLab и PR/CI"
        case .music: "Источник текущего трека"
        case .jira: "Подключение и проекты"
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
        case .launcher: "magnifyingglass"
        case .dock: "dock.rectangle"
        case .fileConversion: "arrow.triangle.2.circlepath"
        case .displays: "display.2"
        case .updates: "arrow.triangle.2.circlepath"
        case .limits: "gauge.with.dots.needle.67percent"
        case .integrations: "point.3.connected.trianglepath.dotted"
        case .music: "waveform"
        case .jira: "checkmark.square"
        case .nooLLink: "point.3.connected.trianglepath.dotted"
        }
    }

    var moduleID: AppModuleID? {
        switch self {
        case .gestures: .gestures
        case .lidEffect: .lidEffect
        case .liveWallpaper: .liveWallpaper
        case .systemMonitor: .systemMonitor
        case .dock: .dock
        case .fileConversion: .fileShelf
        case .limits: .quotas
        case .integrations: .agentInbox
        case .music: .music
        case .jira: .jira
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
        case .dock: .dock
        case .lidEffect: .lidEffect
        case .liveWallpaper: .liveWallpaper
        case .displays: .displays
        case .gestures: .gestures
        case .fileShelf: .fileConversion
        case .calendar, .liveActivities, .textRecognition,
             .networkTools, .windowManagement, .scratchpad, .recentCaptures: nil
        }
    }
}
