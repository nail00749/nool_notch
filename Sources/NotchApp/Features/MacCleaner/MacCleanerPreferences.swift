import Combine
import Foundation

@MainActor
final class MacCleanerPreferences: ObservableObject {
    static let shared = MacCleanerPreferences()

    private enum Keys {
        static let deletionMode = "nool.macCleaner.deletionMode.v1"
        static let largeFileMinMB = "nool.macCleaner.largeFileMinMB.v1"
        static let largeFileMinAgeDays = "nool.macCleaner.largeFileMinAgeDays.v1"
        static let messengerRetentionDays = "nool.macCleaner.messengerRetentionDays.v1"
        static let customExclusions = "nool.macCleaner.customExclusions.v1"
    }

    @Published var deletionMode: MacCleanerDeletionMode {
        didSet { defaults?.set(deletionMode.rawValue, forKey: Keys.deletionMode) }
    }

    /// Minimum size in MB for Large & Old Files scan (default 100 MB).
    @Published var largeFileMinMB: Int {
        didSet { defaults?.set(largeFileMinMB, forKey: Keys.largeFileMinMB) }
    }

    /// Minimum age in days for Large & Old Files scan (0 = any age).
    @Published var largeFileMinAgeDays: Int {
        didSet { defaults?.set(largeFileMinAgeDays, forKey: Keys.largeFileMinAgeDays) }
    }

    /// Vorssaint-style retention threshold for messaging app media caches.
    @Published var messengerRetention: MacCleanerRetentionPeriod {
        didSet { defaults?.set(messengerRetention.rawValue, forKey: Keys.messengerRetentionDays) }
    }

    /// Paths excluded from scanning and cleaning.
    @Published var customExclusions: [String] {
        didSet { defaults?.set(customExclusions, forKey: Keys.customExclusions) }
    }

    private let defaults: UserDefaults?

    init(defaults: UserDefaults? = .standard) {
        self.defaults = defaults
        let rawMode = defaults?.string(forKey: Keys.deletionMode)
        self.deletionMode = rawMode.flatMap(MacCleanerDeletionMode.init(rawValue:)) ?? .moveToTrash
        let storedMB = defaults?.integer(forKey: Keys.largeFileMinMB) ?? 0
        self.largeFileMinMB = storedMB > 0 ? storedMB : 100
        self.largeFileMinAgeDays = max(0, defaults?.integer(forKey: Keys.largeFileMinAgeDays) ?? 0)
        if let rawRetention = defaults?.object(forKey: Keys.messengerRetentionDays) as? Int,
           let retention = MacCleanerRetentionPeriod(rawValue: rawRetention) {
            self.messengerRetention = retention
        } else {
            self.messengerRetention = .days30
        }
        self.customExclusions = defaults?.stringArray(forKey: Keys.customExclusions) ?? []
    }

    var largeFileMinBytes: UInt64 {
        UInt64(max(10, largeFileMinMB)) * 1_000_000
    }

    func addExclusion(_ path: String) {
        let normalized = MacCleanerSafetyPolicy.normalize(NSString(string: path).expandingTildeInPath)
        guard !normalized.isEmpty, !customExclusions.contains(normalized) else { return }
        customExclusions.append(normalized)
    }

    func removeExclusion(_ path: String) {
        customExclusions.removeAll { $0 == path }
    }
}

/// Lightweight local persistence for cleanup history in Application Support.
enum MacCleanerHistoryPersistence {
    static let maxEntries = 50

    static var defaultURL: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Application Support/NooL App/mac-cleaner-history.json")
    }

    static func load(from url: URL = defaultURL) -> [MacCleanerHistoryEntry] {
        guard let data = try? Data(contentsOf: url) else { return [] }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return (try? decoder.decode([MacCleanerHistoryEntry].self, from: data)) ?? []
    }

    static func save(_ entries: [MacCleanerHistoryEntry], to url: URL = defaultURL) {
        let trimmed = Array(entries.prefix(maxEntries))
        let directory = url.deletingLastPathComponent()
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        guard let data = try? encoder.encode(trimmed) else { return }
        try? data.write(to: url, options: .atomic)
    }
}
