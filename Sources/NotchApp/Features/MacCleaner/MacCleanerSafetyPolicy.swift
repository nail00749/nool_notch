import Foundation

enum MacCleanerSafetyDecision: Equatable, Sendable {
    case allowed
    case blocked(reason: String)

    var isAllowed: Bool {
        if case .allowed = self { return true }
        return false
    }
}

/// Centralized guardrails preventing deletion of system directories, user roots,
/// credentials, backups, symlinks (leaf or intermediate), NooL App's own data, or user exclusions.
enum MacCleanerSafetyPolicy {
    static let ownBundleIdentifier = "com.nailuyltyev.NotchApp"

    static let protectedBundlePrefixes: [String] = [
        "com.apple.",
        "apple.",
        "group.com.apple.",
        "com.nailuyltyev.notchapp",
        "org.swift.",
    ]

    static let protectedCacheFolderNames: Set<String> = [
        "CloudKit",
        "FamilyCircle",
        "GeoServices",
        "PassKit",
        "com.apple.bird",
        "com.apple.cloudd",
        "com.apple.HomeKit",
        "com.apple.icloud.fmfd",
        "com.apple.nsurlsessiond",
        "com.apple.proactive.eventtracker",
        "com.apple.TCC",
        "com.apple.touristd",
        "com.nailuyltyev.NotchApp",
        "NotchApp",
        "NooL App",
    ]

    private static let systemPrefixes = [
        "/System",
        "/usr",
        "/bin",
        "/sbin",
        "/private/etc",
        "/private/var/db",
        "/Library/System",
        "/Library/Apple",
    ]

    private static let sensitiveHomeSubpaths = [
        ".ssh",
        ".gnupg",
        ".aws",
        ".kube",
        ".config",
        "Library/Keychains",
        "Library/Mail",
        "Library/Messages",
        "Library/Calendars",
        "Library/Contacts",
        "Library/Cookies",
        "Library/Accounts",
        "Library/Safari",
        "Library/Application Support/MobileSync",
        "Library/Application Support/com.apple.TCC",
        "Library/Application Support/NooL App",
        "Library/Caches/com.nailuyltyev.NotchApp",
        "Library/Preferences/com.nailuyltyev.NotchApp.plist",
        "Library/Saved Application State/com.nailuyltyev.NotchApp.savedState",
        "Pictures/Photos Library.photoslibrary",
    ]

    static func validateDeletion(
        url: URL,
        homeDirectory: URL = FileManager.default.homeDirectoryForCurrentUser,
        customExclusions: [String] = [],
        allowApplicationsBundle: Bool = false,
        allowSymlinkLeaf: Bool = false,
        fileManager: FileManager = .default
    ) -> MacCleanerSafetyDecision {
        guard url.isFileURL else {
            return .blocked(reason: "Некорректный файловый путь.")
        }

        let normalizedPath = normalize(url.path)
        let homePath = normalize(homeDirectory.path)
        let resolvedHome = normalize(homeDirectory.resolvingSymlinksInPath().path)

        guard !normalizedPath.isEmpty, normalizedPath != "/" else {
            return .blocked(reason: "Корневой каталог защищён от удаления.")
        }

        // Protect NooL App's own bundle before any /Applications or home branch.
        let currentAppPath = normalize(Bundle.main.bundleURL.path)
        if !currentAppPath.isEmpty,
           currentAppPath.hasSuffix(".app"),
           (normalizedPath == currentAppPath || normalizedPath.hasPrefix(currentAppPath + "/")) {
            return .blocked(reason: "NooL App не может удалить сам себя.")
        }

        // Check leaf symlink unless explicitly allowed (used strictly when emptying ~/.Trash).
        let isLeafSymlink = (try? url.resourceValues(forKeys: [.isSymbolicLinkKey]).isSymbolicLink) == true
        if isLeafSymlink && !allowSymlinkLeaf {
            return .blocked(reason: "Символическая ссылка пропущена ради безопасности.")
        }

        // Validate the lexical path against system prefixes and protected roots.
        if let blocked = checkSystemAndRoots(path: normalizedPath, homePath: homePath) {
            return blocked
        }

        // Allow /Applications/<App>.app (or 1-level vendor folder) only when uninstalling.
        if normalizedPath.hasPrefix("/Applications/") {
            guard allowApplicationsBundle,
                  url.pathExtension.lowercased() == "app",
                  !normalizedPath.hasPrefix("/Applications/Utilities/") else {
                return .blocked(reason: "Удаление системных или вложенных объектов в /Applications запрещено.")
            }
            let relative = String(normalizedPath.dropFirst("/Applications/".count))
            let depth = relative.split(separator: "/").count
            guard depth <= 2, !relative.contains(".app/") else {
                return .blocked(reason: "Удаление системных или вложенных объектов в /Applications запрещено.")
            }
            if fileManager.fileExists(atPath: normalizedPath) {
                let resolved = normalize(url.resolvingSymlinksInPath().path)
                if !currentAppPath.isEmpty, currentAppPath.hasSuffix(".app"),
                   (resolved == currentAppPath || resolved.hasPrefix(currentAppPath + "/")) {
                    return .blocked(reason: "NooL App не может удалить сам себя.")
                }
                guard resolved.hasPrefix("/Applications/") else {
                    return .blocked(reason: "Путь в /Applications указывает за его пределы.")
                }
            }
            return checkCustomExclusions(paths: [normalizedPath], customExclusions: customExclusions)
        }

        // Everything else must live inside the current user's home directory.
        guard normalizedPath.hasPrefix(homePath + "/") else {
            return .blocked(reason: "Очистка ограничена домашней папкой текущего пользователя.")
        }

        if let blocked = checkSensitiveHomePaths(path: normalizedPath, homePath: homePath) {
            return blocked
        }

        // Reject intermediate symlinks between homeDirectory and the target parent,
        // and re-check resolved paths against all sensitive/root protections.
        let parentURL = url.deletingLastPathComponent()
        if hasIntermediateSymlink(from: homeDirectory, to: parentURL) {
            return .blocked(reason: "Промежуточная папка пути является символической ссылкой.")
        }

        var pathsToCheck = [normalizedPath]
        if !isLeafSymlink, fileManager.fileExists(atPath: normalizedPath) {
            let resolved = normalize(url.resolvingSymlinksInPath().path)
            guard resolved != resolvedHome, resolved.hasPrefix(resolvedHome + "/") else {
                return .blocked(reason: "Путь указывает за пределы домашней папки.")
            }
            if let blocked = checkSystemAndRoots(path: resolved, homePath: resolvedHome) {
                return blocked
            }
            if let blocked = checkSensitiveHomePaths(path: resolved, homePath: resolvedHome) {
                return blocked
            }
            pathsToCheck.append(resolved)
        }

        return checkCustomExclusions(paths: pathsToCheck, customExclusions: customExclusions)
    }

    static func isExcluded(url: URL, customExclusions: [String]) -> Bool {
        !checkCustomExclusions(paths: [normalize(url.path)], customExclusions: customExclusions).isAllowed
    }

    static func isProtectedBundleID(_ identifier: String) -> Bool {
        let lower = identifier.lowercased()
        if let runtimeID = currentAppBundleIdentifier?.lowercased(),
           lower == runtimeID || lower.hasPrefix(runtimeID + ".") {
            return true
        }
        return protectedBundlePrefixes.contains { lower.hasPrefix($0) }
    }

    static func isProtectedCacheName(_ name: String) -> Bool {
        if protectedCacheFolderNames.contains(name) { return true }
        let lower = name.lowercased()
        if let runtimeID = currentAppBundleIdentifier?.lowercased(),
           lower == runtimeID || lower.hasPrefix(runtimeID + ".") {
            return true
        }
        return lower.hasPrefix("com.apple.") || lower.hasPrefix("com.nailuyltyev.notchapp")
    }

    static func normalize(_ path: String) -> String {
        let standardized = URL(fileURLWithPath: path).standardizedFileURL.path
        if standardized.count > 1, standardized.hasSuffix("/") {
            return String(standardized.dropLast())
        }
        return standardized
    }

    private static var currentAppBundleIdentifier: String? {
        guard let id = Bundle.main.bundleIdentifier,
              !id.isEmpty,
              !id.hasPrefix("com.apple.dt.") else { return nil }
        return id
    }

    private static func checkSystemAndRoots(path: String, homePath: String) -> MacCleanerSafetyDecision? {
        for prefix in systemPrefixes where path == prefix || path.hasPrefix(prefix + "/") {
            return .blocked(reason: "Системный путь macOS защищён от удаления.")
        }

        let exactBlockedRoots: Set<String> = [
            "/Applications",
            "/Users",
            "/Library",
            "/Volumes",
            homePath,
            "\(homePath)/Applications",
            "\(homePath)/Desktop",
            "\(homePath)/Documents",
            "\(homePath)/Downloads",
            "\(homePath)/Library",
            "\(homePath)/Movies",
            "\(homePath)/Music",
            "\(homePath)/Pictures",
            "\(homePath)/Library/Application Support",
            "\(homePath)/Library/Application Scripts",
            "\(homePath)/Library/Autosave Information",
            "\(homePath)/Library/Caches",
            "\(homePath)/Library/Containers",
            "\(homePath)/Library/Group Containers",
            "\(homePath)/Library/HTTPStorages",
            "\(homePath)/Library/Internet Plug-Ins",
            "\(homePath)/Library/LaunchAgents",
            "\(homePath)/Library/Logs",
            "\(homePath)/Library/Logs/DiagnosticReports",
            "\(homePath)/Library/Preferences",
            "\(homePath)/Library/Preferences/ByHost",
            "\(homePath)/Library/QuickLook",
            "\(homePath)/Library/Saved Application State",
            "\(homePath)/Library/Services",
            "\(homePath)/Library/WebKit",
            "\(homePath)/Library/Developer",
            "\(homePath)/Library/Developer/Xcode",
        ]
        if exactBlockedRoots.contains(path) {
            return .blocked(reason: "Базовая папка пользователя защищена от удаления.")
        }
        return nil
    }

    private static func checkSensitiveHomePaths(path: String, homePath: String) -> MacCleanerSafetyDecision? {
        var subpaths = sensitiveHomeSubpaths
        if let runtimeID = currentAppBundleIdentifier, runtimeID != ownBundleIdentifier {
            subpaths.append("Library/Caches/\(runtimeID)")
            subpaths.append("Library/Preferences/\(runtimeID).plist")
            subpaths.append("Library/Saved Application State/\(runtimeID).savedState")
        }
        for subpath in subpaths {
            let blocked = "\(homePath)/\(subpath)"
            if path == blocked || path.hasPrefix(blocked + "/") {
                return .blocked(reason: "Защищённые личные данные пользователя: \(subpath).")
            }
        }
        return nil
    }

    private static func hasIntermediateSymlink(from homeDirectory: URL, to directory: URL) -> Bool {
        let homePath = normalize(homeDirectory.path)
        let dirPath = normalize(directory.path)
        guard dirPath.hasPrefix(homePath + "/") else { return false }
        let relative = String(dirPath.dropFirst(homePath.count + 1))
        var cursor = homeDirectory
        for component in relative.split(separator: "/") {
            cursor.appendPathComponent(String(component), isDirectory: true)
            if (try? cursor.resourceValues(forKeys: [.isSymbolicLinkKey]).isSymbolicLink) == true {
                return true
            }
        }
        return false
    }

    private static func checkCustomExclusions(
        paths: [String],
        customExclusions: [String]
    ) -> MacCleanerSafetyDecision {
        for raw in customExclusions {
            let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { continue }
            let expanded = NSString(string: trimmed).expandingTildeInPath
            let excluded = normalize(expanded)
            for path in paths where path == excluded || path.hasPrefix(excluded + "/") {
                return .blocked(reason: "Путь добавлен в список исключений.")
            }
        }
        return .allowed
    }
}
