import Foundation

struct MacCleanerAppIdentity: Sendable {
    let displayName: String
    let bundleFileName: String
    let bundleID: String?
    let executableName: String?
    let version: String?
    let isAppStore: Bool

    var normalizedBundleID: String? {
        guard let bundleID, !bundleID.isEmpty else { return nil }
        return bundleID.lowercased()
    }

    var nameTokens: [String] {
        var tokens: [String] = []
        let candidates = [displayName, bundleFileName, executableName].compactMap { $0 }
        for raw in candidates {
            let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            guard trimmed.count >= 3 else { continue }
            let lower = trimmed.lowercased()
            guard !Self.genericNames.contains(lower) else { continue }
            if !tokens.contains(lower) { tokens.append(lower) }
            let compact = lower.replacingOccurrences(of: " ", with: "")
            if compact.count >= 4, compact != lower, !Self.genericNames.contains(compact), !tokens.contains(compact) {
                tokens.append(compact)
            }
        }
        if let bundleID = normalizedBundleID {
            if let aliases = Self.knownAliases[bundleID] {
                for alias in aliases where !tokens.contains(alias.lowercased()) {
                    tokens.append(alias.lowercased())
                }
            }
            let segments = bundleID.split(separator: ".").map(String.init)
            if let last = segments.last, last.count >= 4, !Self.genericNames.contains(last), !tokens.contains(last) {
                tokens.append(last)
            }
        }
        return tokens
    }

    var knownRelativeSubpaths: [String] {
        guard let bundleID = normalizedBundleID else { return [] }
        return Self.knownVendorSubpaths[bundleID] ?? []
    }

    private static let genericNames: Set<String> = [
        "app", "application", "browser", "client", "desktop", "editor", "electron",
        "helper", "installer", "launcher", "mac", "macos", "main", "manager",
        "player", "run", "service", "start", "studio", "tool", "tools",
        "uninstaller", "updater", "utility", "viewer", "wrapper", "agent", "daemon",
    ]

    private static let knownAliases: [String: [String]] = [
        "com.microsoft.vscode": ["Code", "Visual Studio Code", "vscode"],
        "com.microsoft.vscodeinsiders": ["Code - Insiders"],
        "com.todesktop.230313mzl4w4u92": ["Cursor"],
        "com.tinyspeck.slackmacgap": ["Slack"],
        "com.hnc.discord": ["discord"],
        "com.google.chrome": ["Chrome"],
        "com.brave.browser": ["Brave-Browser"],
        "com.microsoft.edgemac": ["Microsoft Edge"],
        "company.thebrowser.browser": ["Arc"],
        "org.mozilla.firefox": ["Firefox"],
        "ru.keepcoder.telegram": ["Telegram"],
        "net.whatsapp.whatsapp": ["WhatsApp"],
        "com.spotify.client": ["Spotify"],
        "com.figma.desktop": ["Figma"],
        "notion.id": ["Notion"],
        "com.sublimetext.4": ["Sublime Text"],
        "com.sublimetext.3": ["Sublime Text 3"],
    ]

    private static let knownVendorSubpaths: [String: [String]] = [
        "com.google.chrome": ["Google/Chrome"],
        "com.brave.browser": ["BraveSoftware/Brave-Browser"],
        "ru.yandex.desktop.yandex-browser": ["Yandex/YandexBrowser"],
    ]
}

/// Deeply discovers caches, preferences, containers, group containers, launch agents,
/// logs, vendor subpaths, and read-only /Library items belonging to an application.
struct MacCleanerAppRelatedFinder: Sendable {
    let homeDirectory: URL
    let systemLibraryDirectory: URL
    let customExclusions: [String]

    private struct SearchLocation {
        let relativePath: String
        let kindLabel: String
        let category: MacCleanerAssociatedCategory
        let allowNameMatch: Bool
        let allowPrefixMatch: Bool
        let inspectVendorSubfolders: Bool
    }

    private static let userLocations: [SearchLocation] = [
        .init(relativePath: "Library/Caches", kindLabel: "Кэш", category: .caches,
              allowNameMatch: true, allowPrefixMatch: false, inspectVendorSubfolders: true),
        .init(relativePath: "Library/WebKit", kindLabel: "WebKit", category: .caches,
              allowNameMatch: false, allowPrefixMatch: false, inspectVendorSubfolders: false),
        .init(relativePath: "Library/HTTPStorages", kindLabel: "HTTP-хранилище", category: .caches,
              allowNameMatch: false, allowPrefixMatch: false, inspectVendorSubfolders: false),
        .init(relativePath: "Library/Preferences", kindLabel: "Настройки", category: .preferences,
              allowNameMatch: false, allowPrefixMatch: false, inspectVendorSubfolders: false),
        .init(relativePath: "Library/Preferences/ByHost", kindLabel: "Настройки ByHost", category: .preferences,
              allowNameMatch: false, allowPrefixMatch: true, inspectVendorSubfolders: false),
        .init(relativePath: "Library/Application Support", kindLabel: "Application Support", category: .appData,
              allowNameMatch: true, allowPrefixMatch: false, inspectVendorSubfolders: true),
        .init(relativePath: "Library/Containers", kindLabel: "Контейнер", category: .appData,
              allowNameMatch: false, allowPrefixMatch: false, inspectVendorSubfolders: false),
        .init(relativePath: "Library/Group Containers", kindLabel: "Group Container", category: .appData,
              allowNameMatch: false, allowPrefixMatch: true, inspectVendorSubfolders: false),
        .init(relativePath: "Library/Application Scripts", kindLabel: "Скрипты", category: .appData,
              allowNameMatch: false, allowPrefixMatch: false, inspectVendorSubfolders: false),
        .init(relativePath: "Library/Autosave Information", kindLabel: "Автосохранение", category: .appData,
              allowNameMatch: false, allowPrefixMatch: false, inspectVendorSubfolders: false),
        .init(relativePath: "Library/Logs", kindLabel: "Логи", category: .logsAndState,
              allowNameMatch: true, allowPrefixMatch: false, inspectVendorSubfolders: false),
        .init(relativePath: "Library/Logs/DiagnosticReports", kindLabel: "Отчёт сбоя", category: .logsAndState,
              allowNameMatch: true, allowPrefixMatch: true, inspectVendorSubfolders: false),
        .init(relativePath: "Library/Saved Application State", kindLabel: "Состояние окна", category: .logsAndState,
              allowNameMatch: false, allowPrefixMatch: false, inspectVendorSubfolders: false),
        .init(relativePath: "Library/Application Support/CrashReporter", kindLabel: "CrashReporter", category: .logsAndState,
              allowNameMatch: true, allowPrefixMatch: true, inspectVendorSubfolders: false),
        .init(relativePath: "Library/LaunchAgents", kindLabel: "LaunchAgent", category: .backgroundItems,
              allowNameMatch: false, allowPrefixMatch: true, inspectVendorSubfolders: false),
        .init(relativePath: "Library/QuickLook", kindLabel: "Плагин QuickLook", category: .backgroundItems,
              allowNameMatch: true, allowPrefixMatch: false, inspectVendorSubfolders: false),
        .init(relativePath: "Library/Services", kindLabel: "Служба macOS", category: .backgroundItems,
              allowNameMatch: true, allowPrefixMatch: false, inspectVendorSubfolders: false),
        .init(relativePath: "Library/Internet Plug-Ins", kindLabel: "Плагин", category: .backgroundItems,
              allowNameMatch: true, allowPrefixMatch: false, inspectVendorSubfolders: false),
    ]

    private static let systemLocations: [(subpath: String, kindLabel: String)] = [
        ("Application Support", "Системный Application Support"),
        ("Caches", "Системный кэш"),
        ("Preferences", "Системные настройки"),
        ("LaunchAgents", "Системный LaunchAgent"),
        ("LaunchDaemons", "Системный LaunchDaemon"),
        ("PrivilegedHelperTools", "Privileged Helper"),
    ]

    private static let vendorContainers: Set<String> = [
        "google", "microsoft", "adobe", "jetbrains", "bravesoftware",
        "yandex", "mozilla", "oracle", "valve", "epic", "autodesk",
    ]

    init(
        homeDirectory: URL = FileManager.default.homeDirectoryForCurrentUser,
        systemLibraryDirectory: URL = URL(fileURLWithPath: "/Library", isDirectory: true),
        customExclusions: [String] = []
    ) {
        self.homeDirectory = homeDirectory
        self.systemLibraryDirectory = systemLibraryDirectory
        self.customExclusions = customExclusions
    }

    func findRelatedFiles(
        for identity: MacCleanerAppIdentity,
        installedBundleIDs: Set<String> = [],
        fm: FileManager = .default
    ) throws -> [MacCleanerAssociatedFile] {
        var results: [MacCleanerAssociatedFile] = []
        var seen: Set<String> = []
        let bundleID = identity.normalizedBundleID
        let otherInstalled = Set(installedBundleIDs.map { $0.lowercased() }.filter { $0 != bundleID })
        let tokens = identity.nameTokens

        // Check known vendor subpaths first (e.g. Google/Chrome).
        for subpath in identity.knownRelativeSubpaths {
            for base in [("Library/Application Support", "Application Support", MacCleanerAssociatedCategory.appData),
                         ("Library/Caches", "Кэш", MacCleanerAssociatedCategory.caches)] {
                let candidate = homeDirectory.appendingPathComponent("\(base.0)/\(subpath)")
                try appendIfValid(candidate, kindLabel: base.1, category: base.2, isSystem: false, isExtra: false,
                                  fm: fm, seen: &seen, into: &results)
            }
        }

        for location in Self.userLocations {
            try Task.checkCancellation()
            let root = homeDirectory.appendingPathComponent(location.relativePath, isDirectory: true)
            guard let entries = try? fm.contentsOfDirectory(
                at: root,
                includingPropertiesForKeys: [.isDirectoryKey, .isSymbolicLinkKey],
                options: [.skipsHiddenFiles]
            ) else { continue }

            for entry in entries {
                let name = entry.lastPathComponent
                let lower = name.lowercased()

                if location.inspectVendorSubfolders, Self.vendorContainers.contains(lower) {
                    try scanVendorFolder(entry, location: location, bundleID: bundleID, otherInstalled: otherInstalled,
                                         tokens: tokens, fm: fm, seen: &seen, results: &results)
                    continue
                }

                if matchesEntry(lower: lower, bundleID: bundleID, otherInstalled: otherInstalled,
                                tokens: tokens, location: location) {
                    try appendIfValid(entry, kindLabel: location.kindLabel, category: location.category,
                                      isSystem: false, isExtra: false, fm: fm, seen: &seen, into: &results)
                }
            }
        }

        // Discover read-only /Library shared items so the user sees every system-level remnant.
        if let bundleID {
            for location in Self.systemLocations {
                let root = systemLibraryDirectory.appendingPathComponent(location.subpath, isDirectory: true)
                guard let entries = try? fm.contentsOfDirectory(
                    at: root,
                    includingPropertiesForKeys: [.isSymbolicLinkKey],
                    options: [.skipsHiddenFiles]
                ) else { continue }

                for entry in entries {
                    let lower = entry.lastPathComponent.lowercased()
                    guard matchesBundleID(lower: lower, bundleID: bundleID, otherInstalled: otherInstalled, allowSubstring: false) else { continue }
                    try appendIfValid(entry, kindLabel: location.kindLabel, category: .systemShared,
                                      isSystem: true, isExtra: false, fm: fm, seen: &seen, into: &results)
                }
            }
        }

        return results.sorted { lhs, rhs in
            if lhs.category != rhs.category {
                return lhs.category.rawValue < rhs.category.rawValue
            }
            return lhs.sizeBytes > rhs.sizeBytes
        }
    }

    /// Flexible keyword search across ~/Library for non-standard leftover folders.
    func searchExtraMatches(
        query: String,
        excludingPaths: Set<String>,
        fm: FileManager = .default
    ) throws -> [MacCleanerAssociatedFile] {
        let needle = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard needle.count >= 3 else { return [] }
        var seen = excludingPaths
        var results: [MacCleanerAssociatedFile] = []

        for location in Self.userLocations {
            try Task.checkCancellation()
            let root = homeDirectory.appendingPathComponent(location.relativePath, isDirectory: true)
            guard let entries = try? fm.contentsOfDirectory(
                at: root,
                includingPropertiesForKeys: [.isDirectoryKey, .isSymbolicLinkKey],
                options: [.skipsHiddenFiles]
            ) else { continue }

            for entry in entries {
                let lower = entry.lastPathComponent.lowercased()
                if MacCleanerSafetyPolicy.isProtectedCacheName(entry.lastPathComponent)
                    || MacCleanerSafetyPolicy.isProtectedBundleID(entry.lastPathComponent) {
                    continue
                }
                // Always inspect vendor container children instead of returning the entire vendor directory.
                if location.inspectVendorSubfolders, Self.vendorContainers.contains(lower) {
                    if let nested = try? fm.contentsOfDirectory(
                        at: entry,
                        includingPropertiesForKeys: [.isSymbolicLinkKey],
                        options: [.skipsHiddenFiles]
                    ) {
                        let vendorMatches = lower.contains(needle)
                        for child in nested where vendorMatches || child.lastPathComponent.lowercased().contains(needle) {
                            try appendIfValid(child, kindLabel: "\(location.kindLabel) · доп. поиск",
                                              category: location.category, isSystem: false, isExtra: true,
                                              fm: fm, seen: &seen, into: &results)
                        }
                    }
                    continue
                }
                if lower.contains(needle) {
                    try appendIfValid(entry, kindLabel: "\(location.kindLabel) · доп. поиск",
                                      category: location.category, isSystem: false, isExtra: true,
                                      fm: fm, seen: &seen, into: &results)
                }
            }
        }

        return results.sorted { $0.sizeBytes > $1.sizeBytes }
    }

    private func scanVendorFolder(
        _ vendorDir: URL,
        location: SearchLocation,
        bundleID: String?,
        otherInstalled: Set<String>,
        tokens: [String],
        fm: FileManager,
        seen: inout Set<String>,
        results: inout [MacCleanerAssociatedFile]
    ) throws {
        guard let children = try? fm.contentsOfDirectory(
            at: vendorDir,
            includingPropertiesForKeys: [.isSymbolicLinkKey],
            options: [.skipsHiddenFiles]
        ) else { return }
        for child in children {
            let lower = child.lastPathComponent.lowercased()
            if matchesEntry(lower: lower, bundleID: bundleID, otherInstalled: otherInstalled,
                            tokens: tokens, location: location) {
                try appendIfValid(child, kindLabel: location.kindLabel, category: location.category,
                                  isSystem: false, isExtra: false, fm: fm, seen: &seen, into: &results)
            }
        }
    }

    private func matchesEntry(
        lower: String,
        bundleID: String?,
        otherInstalled: Set<String>,
        tokens: [String],
        location: SearchLocation
    ) -> Bool {
        if let bundleID {
            let allowSubstring = location.relativePath == "Library/Group Containers"
            if matchesBundleID(lower: lower, bundleID: bundleID, otherInstalled: otherInstalled, allowSubstring: allowSubstring) {
                return true
            }
        }
        guard location.allowNameMatch else { return false }
        for token in tokens {
            if lower == token { return true }
            if location.allowPrefixMatch,
               (lower.hasPrefix(token + "-") || lower.hasPrefix(token + "_") || lower.hasPrefix(token + ".")) {
                return true
            }
        }
        return false
    }

    private func matchesBundleID(
        lower: String,
        bundleID: String,
        otherInstalled: Set<String>,
        allowSubstring: Bool
    ) -> Bool {
        let matchesSelf = lower == bundleID
            || lower == "\(bundleID).plist"
            || lower == "\(bundleID).savedstate"
            || lower.hasPrefix("\(bundleID).")
            || (allowSubstring && (lower.hasSuffix(".\(bundleID)") || lower.contains(".\(bundleID).")))
        guard matchesSelf else { return false }

        // Prevent a shorter bundle ID (e.g. com.jetbrains.intellij) from claiming files
        // owned by a more specific installed sibling (e.g. com.jetbrains.intellij.ce).
        let stem = stripKnownSuffixes(lower)
        for other in otherInstalled where other.count > bundleID.count {
            if stem == other || stem.hasPrefix("\(other).") {
                return false
            }
            if allowSubstring && (stem.hasSuffix(".\(other)") || stem.contains(".\(other).")) {
                return false
            }
        }
        return true
    }

    private func stripKnownSuffixes(_ name: String) -> String {
        for suffix in [".plist.lockfile", ".plist", ".savedstate", ".binarycookies"] where name.hasSuffix(suffix) {
            return String(name.dropLast(suffix.count))
        }
        return name
    }

    private func appendIfValid(
        _ url: URL,
        kindLabel: String,
        category: MacCleanerAssociatedCategory,
        isSystem: Bool,
        isExtra: Bool,
        fm: FileManager,
        seen: inout Set<String>,
        into results: inout [MacCleanerAssociatedFile]
    ) throws {
        guard fm.fileExists(atPath: url.path) else { return }
        let normalized = MacCleanerSafetyPolicy.normalize(url.path)
        guard seen.insert(normalized).inserted else { return }

        if !isSystem {
            guard MacCleanerSafetyPolicy.validateDeletion(
                url: url,
                homeDirectory: homeDirectory,
                customExclusions: customExclusions,
                fileManager: fm
            ).isAllowed else { return }
        }

        let size = (try? MacCleanerFileSizer.measure(url: url, fileManager: fm).bytes) ?? 0
        let homePrefix = MacCleanerSafetyPolicy.normalize(homeDirectory.path)
        let displayPath = normalized.hasPrefix(homePrefix)
            ? "~" + normalized.dropFirst(homePrefix.count)
            : normalized

        results.append(MacCleanerAssociatedFile(
            url: url,
            kindLabel: kindLabel,
            relativePath: displayPath,
            category: category,
            sizeBytes: size,
            isSystemProtected: isSystem,
            isExtraMatch: isExtra
        ))
    }
}
