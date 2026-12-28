import Foundation

enum MacCleanerSection: String, CaseIterable, Identifiable, Sendable {
    case overview
    case systemJunk
    case developerJunk
    case messengersAndBrowsers
    case largeFiles
    case uninstaller

    var id: String { rawValue }

    var title: String {
        switch self {
        case .overview: "Обзор"
        case .systemJunk: "Системный мусор"
        case .developerJunk: "Разработчик"
        case .messengersAndBrowsers: "Браузеры и чаты"
        case .largeFiles: "Крупные файлы"
        case .uninstaller: "Приложения"
        }
    }

    var subtitle: String {
        switch self {
        case .overview: "Быстрое сканирование, состояние диска и сводка очистки"
        case .systemJunk: "Кэши, логи, отчёты сбоев, установщики и Корзина"
        case .developerJunk: "Xcode, симуляторы, SwiftPM, npm, Homebrew, Cargo и др."
        case .messengersAndBrowsers: "Кэши браузеров и медиа-загрузки мессенджеров"
        case .largeFiles: "Тяжёлые и давно не открывавшиеся файлы пользователя"
        case .uninstaller: "Полное удаление программ и хвосты удалённых приложений"
        }
    }

    var iconName: String {
        switch self {
        case .overview: "bubbles.and.sparkles"
        case .systemJunk: "trash"
        case .developerJunk: "hammer"
        case .messengersAndBrowsers: "bubble.left.and.bubble.right"
        case .largeFiles: "doc.zipper"
        case .uninstaller: "square.stack.3d.up"
        }
    }
}

enum MacCleanerCategory: String, CaseIterable, Identifiable, Codable, Sendable {
    case userCaches
    case systemLogs
    case savedAppStates
    case installers
    case trash
    case developerXcode
    case developerPackages
    case browserCaches
    case messengerMedia
    case largeFiles
    case appLeftovers

    var id: String { rawValue }

    var section: MacCleanerSection {
        switch self {
        case .userCaches, .systemLogs, .savedAppStates, .installers, .trash:
            .systemJunk
        case .developerXcode, .developerPackages:
            .developerJunk
        case .browserCaches, .messengerMedia:
            .messengersAndBrowsers
        case .largeFiles:
            .largeFiles
        case .appLeftovers:
            .uninstaller
        }
    }

    var title: String {
        switch self {
        case .userCaches: "Кэш приложений"
        case .systemLogs: "Логи и отчёты сбоев"
        case .savedAppStates: "Состояния окон"
        case .installers: "Установщики в Загрузках"
        case .trash: "Корзина"
        case .developerXcode: "Xcode и симуляторы"
        case .developerPackages: "Кэши менеджеров пакетов"
        case .browserCaches: "Кэши браузеров"
        case .messengerMedia: "Медиа и кэш мессенджеров"
        case .largeFiles: "Крупные и старые файлы"
        case .appLeftovers: "Хвосты удалённых программ"
        }
    }

    var iconName: String {
        switch self {
        case .userCaches: "archivebox"
        case .systemLogs: "doc.text"
        case .savedAppStates: "macwindow"
        case .installers: "arrow.down.doc"
        case .trash: "trash"
        case .developerXcode: "hammer"
        case .developerPackages: "shippingbox"
        case .browserCaches: "globe"
        case .messengerMedia: "bubble.left.and.bubble.right"
        case .largeFiles: "doc.zipper"
        case .appLeftovers: "folder.badge.minus"
        }
    }
}

enum MacCleanerSafetyLevel: String, Codable, Sendable {
    /// Safe to recreate automatically (caches, logs, derived data). Preselected by Smart Scan.
    case safe
    /// Review recommended (archives, old installers, messenger downloads, leftovers). Not auto-selected.
    case review

    var title: String {
        switch self {
        case .safe: "Безопасно"
        case .review: "Проверить"
        }
    }
}

enum MacCleanerDeletionMode: String, CaseIterable, Identifiable, Codable, Sendable {
    case moveToTrash
    case permanent

    var id: String { rawValue }

    var title: String {
        switch self {
        case .moveToTrash: "В Корзину"
        case .permanent: "Удалить навсегда"
        }
    }

    var description: String {
        switch self {
        case .moveToTrash: "Файлы перемещаются в Корзину — их можно вернуть до её очистки."
        case .permanent: "Файлы удаляются сразу с диска без возможности восстановления."
        }
    }
}

enum MacCleanerRetentionPeriod: Int, CaseIterable, Identifiable, Codable, Sendable {
    case all = 0
    case days7 = 7
    case days30 = 30
    case days90 = 90

    var id: Int { rawValue }

    var title: String {
        switch self {
        case .all: "Все файлы"
        case .days7: "Старше 7 дней"
        case .days30: "Старше 30 дней"
        case .days90: "Старше 90 дней"
        }
    }

    var cutoffInterval: TimeInterval? {
        rawValue > 0 ? TimeInterval(rawValue) * 86_400 : nil
    }
}

enum MacCleanerLargeFileKind: String, CaseIterable, Identifiable, Sendable {
    case all
    case archive
    case diskImage
    case video
    case document
    case other

    var id: String { rawValue }

    var title: String {
        switch self {
        case .all: "Все"
        case .archive: "Архивы"
        case .diskImage: "Образы"
        case .video: "Видео"
        case .document: "Документы"
        case .other: "Прочее"
        }
    }

    static func classify(extension ext: String) -> Self {
        switch ext.lowercased() {
        case "zip", "tar", "gz", "tgz", "bz2", "xz", "7z", "rar":
            .archive
        case "dmg", "iso", "img", "pkg", "ipsw", "sparseimage", "sparsebundle":
            .diskImage
        case "mp4", "mov", "mkv", "avi", "webm", "m4v", "prores":
            .video
        case "pdf", "doc", "docx", "xls", "xlsx", "ppt", "pptx", "key", "pages", "numbers", "psd", "sketch", "fig":
            .document
        default:
            .other
        }
    }
}

enum MacCleanerLargeFileFilterOptions {
    static let minSizeMB: [Int] = [50, 100, 250, 500, 1000]

    static let compactAgeDays: [(days: Int, label: String)] = [
        (0, "Любой"),
        (30, "> 30 дн."),
        (90, "> 90 дн."),
        (180, "> 6 мес."),
        (365, "> 1 года"),
    ]

    static let fullAgeDays: [(days: Int, label: String)] = [
        (0, "Любой возраст"),
        (30, "Старше 30 дней"),
        (90, "Старше 90 дней"),
        (180, "Старше 6 месяцев"),
        (365, "Старше 1 года"),
    ]

    static func sizeLabel(_ megabytes: Int) -> String {
        megabytes >= 1000 ? "\(megabytes / 1000) ГБ" : "\(megabytes) МБ"
    }
}

struct MacCleanerItem: Identifiable, Hashable, Sendable {
    let id: String
    let category: MacCleanerCategory
    let title: String
    let subtitle: String
    let url: URL
    let sizeBytes: UInt64
    let fileCount: Int
    let modifiedAt: Date?
    let safety: MacCleanerSafetyLevel
    /// When true, cleaning deletes the directory's children while keeping the container folder itself.
    let cleanContentsOnly: Bool
    /// When set on a directory item with `cleanContentsOnly`, only files older than this date are cleaned.
    let olderThanDate: Date?
    let largeFileKind: MacCleanerLargeFileKind?

    init(
        id: String? = nil,
        category: MacCleanerCategory,
        title: String,
        subtitle: String,
        url: URL,
        sizeBytes: UInt64,
        fileCount: Int = 1,
        modifiedAt: Date? = nil,
        safety: MacCleanerSafetyLevel = .safe,
        cleanContentsOnly: Bool = false,
        olderThanDate: Date? = nil,
        largeFileKind: MacCleanerLargeFileKind? = nil
    ) {
        self.id = id ?? "\(category.rawValue):\(url.standardizedFileURL.path)"
        self.category = category
        self.title = title
        self.subtitle = subtitle
        self.url = url
        self.sizeBytes = sizeBytes
        self.fileCount = fileCount
        self.modifiedAt = modifiedAt
        self.safety = safety
        self.cleanContentsOnly = cleanContentsOnly
        self.olderThanDate = olderThanDate
        self.largeFileKind = largeFileKind
    }
}

struct MacCleanerDiskOverview: Equatable, Sendable {
    let totalBytes: UInt64
    let availableBytes: UInt64
    let importantAvailableBytes: UInt64

    var usedBytes: UInt64 {
        totalBytes > availableBytes ? totalBytes - availableBytes : 0
    }

    var purgeableBytes: UInt64 {
        importantAvailableBytes > availableBytes ? importantAvailableBytes - availableBytes : 0
    }

    var usedFraction: Double {
        guard totalBytes > 0 else { return 0 }
        return min(max(Double(usedBytes) / Double(totalBytes), 0), 1)
    }
}

struct MacCleanerFailure: Identifiable, Hashable, Sendable {
    let id = UUID()
    let title: String
    let path: String
    let reason: String
}

struct MacCleanerCleanReport: Equatable, Sendable {
    let freedBytes: UInt64
    let cleanedItemsCount: Int
    let deletionMode: MacCleanerDeletionMode
    let failures: [MacCleanerFailure]
    let completedAt: Date
}

struct MacCleanerHistoryEntry: Identifiable, Codable, Equatable, Sendable {
    let id: UUID
    let date: Date
    let freedBytes: UInt64
    let itemCount: Int
    let deletionMode: MacCleanerDeletionMode
    let summary: String
}

enum MacCleanerByteFormatter {
    static func string(_ bytes: UInt64) -> String {
        ByteCountFormatter.string(fromByteCount: Int64(clamping: bytes), countStyle: .file)
    }
}
