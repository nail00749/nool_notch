import Foundation

struct MacCleanerStaticTarget: Sendable {
    let category: MacCleanerCategory
    let title: String
    let subtitle: String
    let relativePath: String
    let safety: MacCleanerSafetyLevel
    let cleanContentsOnly: Bool
    let appliesMessengerRetention: Bool
}

enum MacCleanerJunkCatalog {
    static let developerTargets: [MacCleanerStaticTarget] = [
        .init(category: .developerXcode, title: "Xcode Previews", subtitle: "Кэш превью SwiftUI",
              relativePath: "Library/Developer/Xcode/UserData/Previews", safety: .safe, cleanContentsOnly: true, appliesMessengerRetention: false),
        .init(category: .developerXcode, title: "CoreSimulator Caches", subtitle: "Временные файлы iOS-симуляторов",
              relativePath: "Library/Developer/CoreSimulator/Caches", safety: .safe, cleanContentsOnly: true, appliesMessengerRetention: false),
        .init(category: .developerPackages, title: "Homebrew Cache", subtitle: "Скачанные пакеты и бутылки brew",
              relativePath: "Library/Caches/Homebrew", safety: .safe, cleanContentsOnly: true, appliesMessengerRetention: false),
        .init(category: .developerPackages, title: "SwiftPM Cache", subtitle: "Кэш пакетов Swift Package Manager",
              relativePath: "Library/Caches/org.swift.swiftpm", safety: .safe, cleanContentsOnly: true, appliesMessengerRetention: false),
        .init(category: .developerPackages, title: "CocoaPods Cache", subtitle: "Кэш подов CocoaPods",
              relativePath: "Library/Caches/CocoaPods", safety: .safe, cleanContentsOnly: true, appliesMessengerRetention: false),
        .init(category: .developerPackages, title: "npm Cache", subtitle: "~/.npm/_cacache",
              relativePath: ".npm/_cacache", safety: .safe, cleanContentsOnly: true, appliesMessengerRetention: false),
        .init(category: .developerPackages, title: "Yarn Cache", subtitle: "Кэш пакетов Yarn",
              relativePath: "Library/Caches/Yarn", safety: .safe, cleanContentsOnly: true, appliesMessengerRetention: false),
        .init(category: .developerPackages, title: "pnpm Store", subtitle: "Локальное хранилище pnpm",
              relativePath: "Library/pnpm/store", safety: .review, cleanContentsOnly: true, appliesMessengerRetention: false),
        .init(category: .developerPackages, title: "Bun Cache", subtitle: "~/.bun/install/cache",
              relativePath: ".bun/install/cache", safety: .safe, cleanContentsOnly: true, appliesMessengerRetention: false),
        .init(category: .developerPackages, title: "pip Cache", subtitle: "Кэш пакетов Python pip",
              relativePath: "Library/Caches/pip", safety: .safe, cleanContentsOnly: true, appliesMessengerRetention: false),
        .init(category: .developerPackages, title: "uv Cache", subtitle: "Кэш пакетов Python uv",
              relativePath: "Library/Caches/uv", safety: .safe, cleanContentsOnly: true, appliesMessengerRetention: false),
        .init(category: .developerPackages, title: "Cargo Registry Cache", subtitle: "~/.cargo/registry/cache",
              relativePath: ".cargo/registry/cache", safety: .safe, cleanContentsOnly: true, appliesMessengerRetention: false),
        .init(category: .developerPackages, title: "Go Build Cache", subtitle: "Кэш сборки Go",
              relativePath: "Library/Caches/go-build", safety: .safe, cleanContentsOnly: true, appliesMessengerRetention: false),
        .init(category: .developerPackages, title: "Gradle Caches", subtitle: "~/.gradle/caches",
              relativePath: ".gradle/caches", safety: .review, cleanContentsOnly: true, appliesMessengerRetention: false),
    ]

    static let browserTargets: [MacCleanerStaticTarget] = [
        .init(category: .browserCaches, title: "Safari — кэш", subtitle: "Временные файлы страниц (история и закладки сохранятся)",
              relativePath: "Library/Caches/com.apple.Safari", safety: .safe, cleanContentsOnly: true, appliesMessengerRetention: false),
        .init(category: .browserCaches, title: "Google Chrome — кэш", subtitle: "Медиа и HTTP-кэш профилей",
              relativePath: "Library/Caches/Google/Chrome", safety: .safe, cleanContentsOnly: true, appliesMessengerRetention: false),
        .init(category: .browserCaches, title: "Arc — кэш", subtitle: "Кэш браузера Arc",
              relativePath: "Library/Caches/company.thebrowser.Browser", safety: .safe, cleanContentsOnly: true, appliesMessengerRetention: false),
        .init(category: .browserCaches, title: "Brave — кэш", subtitle: "Кэш браузера Brave",
              relativePath: "Library/Caches/BraveSoftware/Brave-Browser", safety: .safe, cleanContentsOnly: true, appliesMessengerRetention: false),
        .init(category: .browserCaches, title: "Microsoft Edge — кэш", subtitle: "Кэш браузера Edge",
              relativePath: "Library/Caches/Microsoft Edge", safety: .safe, cleanContentsOnly: true, appliesMessengerRetention: false),
        .init(category: .browserCaches, title: "Firefox — кэш", subtitle: "Кэш профилей Firefox",
              relativePath: "Library/Caches/Firefox", safety: .safe, cleanContentsOnly: true, appliesMessengerRetention: false),
        .init(category: .browserCaches, title: "Яндекс Браузер — кэш", subtitle: "Кэш браузера Яндекс",
              relativePath: "Library/Caches/Yandex/YandexBrowser", safety: .safe, cleanContentsOnly: true, appliesMessengerRetention: false),
    ]

    static let messengerTargets: [MacCleanerStaticTarget] = [
        .init(category: .messengerMedia, title: "Telegram — кэш и загрузки", subtitle: "Кэшированные фото, видео и файлы",
              relativePath: "Library/Group Containers/6N38VWS5BX.ru.keepcoder.Telegram/stable/account-cache",
              safety: .safe, cleanContentsOnly: true, appliesMessengerRetention: true),
        .init(category: .messengerMedia, title: "Telegram Desktop — загрузки", subtitle: "Папка загрузок Telegram Desktop",
              relativePath: "Downloads/Telegram Desktop",
              safety: .review, cleanContentsOnly: true, appliesMessengerRetention: true),
        .init(category: .messengerMedia, title: "WhatsApp — кэш медиа", subtitle: "Локальные копии вложений WhatsApp",
              relativePath: "Library/Group Containers/group.net.whatsapp.WhatsApp.shared/Message/Media",
              safety: .review, cleanContentsOnly: true, appliesMessengerRetention: true),
        .init(category: .messengerMedia, title: "Slack — кэш", subtitle: "Кэш ресурсов и вложений Slack",
              relativePath: "Library/Application Support/Slack/Cache",
              safety: .safe, cleanContentsOnly: true, appliesMessengerRetention: true),
        .init(category: .messengerMedia, title: "Slack — Service Worker Cache", subtitle: "Кэш веб-ресурсов Slack",
              relativePath: "Library/Application Support/Slack/Service Worker/CacheStorage",
              safety: .safe, cleanContentsOnly: true, appliesMessengerRetention: false),
        .init(category: .messengerMedia, title: "Discord — кэш", subtitle: "Медиа-кэш Discord",
              relativePath: "Library/Application Support/discord/Cache",
              safety: .safe, cleanContentsOnly: true, appliesMessengerRetention: true),
        .init(category: .messengerMedia, title: "Discord — Code Cache", subtitle: "Кэш скриптов Discord",
              relativePath: "Library/Application Support/discord/Code Cache",
              safety: .safe, cleanContentsOnly: true, appliesMessengerRetention: false),
        .init(category: .messengerMedia, title: "Zoom — кэш", subtitle: "Временные файлы Zoom",
              relativePath: "Library/Caches/us.zoom.xos",
              safety: .safe, cleanContentsOnly: true, appliesMessengerRetention: false),
    ]
}
