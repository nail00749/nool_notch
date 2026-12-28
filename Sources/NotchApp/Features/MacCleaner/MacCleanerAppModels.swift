import Foundation

enum MacCleanerAssociatedCategory: String, CaseIterable, Identifiable, Codable, Sendable {
    case bundle
    case caches
    case preferences
    case appData
    case logsAndState
    case backgroundItems
    case systemShared

    var id: String { rawValue }

    var title: String {
        switch self {
        case .bundle: "Пакет приложения"
        case .caches: "Кэши и веб-данные"
        case .preferences: "Настройки (Preferences)"
        case .appData: "Данные и контейнеры"
        case .logsAndState: "Логи и состояния окон"
        case .backgroundItems: "Фоновые агенты и плагины"
        case .systemShared: "Системные файлы (/Library)"
        }
    }

    var iconName: String {
        switch self {
        case .bundle: "app.badge"
        case .caches: "archivebox"
        case .preferences: "slider.horizontal.3"
        case .appData: "externaldrive"
        case .logsAndState: "doc.text"
        case .backgroundItems: "gearshape.2"
        case .systemShared: "lock.shield"
        }
    }

    var isCacheCategory: Bool {
        self == .caches || self == .logsAndState
    }
}

enum MacCleanerAppFilter: String, CaseIterable, Identifiable, Sendable {
    case all
    case large
    case unused
    case withLeftovers

    var id: String { rawValue }

    var title: String {
        switch self {
        case .all: "Все"
        case .large: "> 250 МБ"
        case .unused: "Давно не открывались"
        case .withLeftovers: "С данными"
        }
    }
}

enum MacCleanerAppSort: String, CaseIterable, Identifiable, Sendable {
    case size
    case name
    case lastUsed

    var id: String { rawValue }

    var title: String {
        switch self {
        case .size: "По размеру"
        case .name: "По имени"
        case .lastUsed: "По использованию"
        }
    }
}

struct MacCleanerAssociatedFile: Identifiable, Hashable, Sendable {
    let id: String
    let url: URL
    let kindLabel: String
    let relativePath: String
    let category: MacCleanerAssociatedCategory
    let sizeBytes: UInt64
    let isSystemProtected: Bool
    let isExtraMatch: Bool

    init(
        url: URL,
        kindLabel: String,
        relativePath: String? = nil,
        category: MacCleanerAssociatedCategory = .appData,
        sizeBytes: UInt64,
        isSystemProtected: Bool = false,
        isExtraMatch: Bool = false
    ) {
        self.id = url.standardizedFileURL.path
        self.url = url
        self.kindLabel = kindLabel
        self.relativePath = relativePath ?? url.path
        self.category = category
        self.sizeBytes = sizeBytes
        self.isSystemProtected = isSystemProtected
        self.isExtraMatch = isExtraMatch
    }
}

struct MacCleanerAppInfo: Identifiable, Hashable, Sendable {
    let id: String
    let name: String
    let bundleIdentifier: String?
    let version: String?
    let bundleURL: URL
    let bundleSizeBytes: UInt64
    let associatedFiles: [MacCleanerAssociatedFile]
    let lastUsedAt: Date?
    let isAppStore: Bool

    init(
        id: String,
        name: String,
        bundleIdentifier: String?,
        version: String?,
        bundleURL: URL,
        bundleSizeBytes: UInt64,
        associatedFiles: [MacCleanerAssociatedFile],
        lastUsedAt: Date?,
        isAppStore: Bool = false
    ) {
        self.id = id
        self.name = name
        self.bundleIdentifier = bundleIdentifier
        self.version = version
        self.bundleURL = bundleURL
        self.bundleSizeBytes = bundleSizeBytes
        self.associatedFiles = associatedFiles
        self.lastUsedAt = lastUsedAt
        self.isAppStore = isAppStore
    }

    var totalSizeBytes: UInt64 {
        bundleSizeBytes &+ associatedFiles.reduce(0) { $0 &+ $1.sizeBytes }
    }

    var removableAssociatedFiles: [MacCleanerAssociatedFile] {
        associatedFiles.filter { !$0.isSystemProtected }
    }

    var cacheFiles: [MacCleanerAssociatedFile] {
        removableAssociatedFiles.filter { $0.category.isCacheCategory }
    }

    var cacheSizeBytes: UInt64 {
        cacheFiles.reduce(0) { $0 &+ $1.sizeBytes }
    }
}

struct MacCleanerOrphanGroup: Identifiable, Hashable, Sendable {
    let id: String
    let title: String
    let items: [MacCleanerItem]

    var totalSizeBytes: UInt64 {
        items.reduce(0) { $0 &+ $1.sizeBytes }
    }
}
