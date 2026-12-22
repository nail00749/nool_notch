import Foundation

struct ICSCalendarSource: Identifiable, Codable, Equatable, Sendable {
    enum Kind: Codable, Equatable, Sendable {
        case subscription(urlString: String)
        case importedFile(fileName: String)
    }

    let id: UUID
    var name: String
    let kind: Kind
    var isEnabled: Bool
    var lastSyncedAt: Date?
    var lastError: String?
    var cachedEventCount: Int

    var isSubscription: Bool {
        if case .subscription = kind { return true }
        return false
    }

    var subscriptionURL: URL? {
        guard case .subscription(let raw) = kind else { return nil }
        return URL(string: raw)
    }

    /// Safe display label that never exposes query parameters or private tokens.
    var displayLocation: String {
        switch kind {
        case .subscription(let raw):
            guard let components = URLComponents(string: raw),
                  let host = components.host, !host.isEmpty else {
                return "Подписка ICS"
            }
            let path = components.path.isEmpty ? "" : components.path
            return "\(host)\(path)"
        case .importedFile(let fileName):
            return fileName
        }
    }
}

enum ICSCalendarStoreError: LocalizedError, Equatable {
    case invalidURL
    case unsupportedScheme
    case downloadFailed(String)
    case fileTooLarge
    case unreadableFile
    case parseFailed(String)

    var errorDescription: String? {
        switch self {
        case .invalidURL:
            "Введите корректную ссылку на ICS-календарь."
        case .unsupportedScheme:
            "Поддерживаются только ссылки https://, http:// и webcal://."
        case .downloadFailed(let detail):
            "Не удалось загрузить календарь: \(detail)"
        case .fileTooLarge:
            "Файл слишком большой (максимум 15 МБ)."
        case .unreadableFile:
            "Не удалось прочитать выбранный .ics файл."
        case .parseFailed(let detail):
            detail
        }
    }
}

struct ICSCalendarEventRequest: Sendable {
    let sourceID: UUID
    let title: String
    let fileURL: URL
}

/// Thread-safe in-memory cache of parsed ICS calendars keyed by source ID and file modification date.
final class ICSParsedCalendarCache: @unchecked Sendable {
    private struct Entry {
        let modifiedAt: Date?
        let parsed: ICSParsedCalendar
    }

    private let lock = NSLock()
    private var entries: [UUID: Entry] = [:]

    func parsedCalendar(for request: ICSCalendarEventRequest) -> ICSParsedCalendar? {
        let modifiedAt = (try? FileManager.default.attributesOfItem(atPath: request.fileURL.path))?[.modificationDate] as? Date

        lock.lock()
        if let cached = entries[request.sourceID], cached.modifiedAt == modifiedAt {
            lock.unlock()
            return cached.parsed
        }
        lock.unlock()

        guard let data = try? Data(contentsOf: request.fileURL),
              let parsed = try? ICSCalendarParser.parse(data: data) else {
            return nil
        }

        lock.lock()
        entries[request.sourceID] = Entry(modifiedAt: modifiedAt, parsed: parsed)
        lock.unlock()
        return parsed
    }

    func store(_ parsed: ICSParsedCalendar, for sourceID: UUID, fileURL: URL) {
        let modifiedAt = (try? FileManager.default.attributesOfItem(atPath: fileURL.path))?[.modificationDate] as? Date
        lock.lock()
        entries[sourceID] = Entry(modifiedAt: modifiedAt, parsed: parsed)
        lock.unlock()
    }

    func remove(sourceID: UUID) {
        lock.lock()
        entries.removeValue(forKey: sourceID)
        lock.unlock()
    }
}

@MainActor
final class ICSCalendarStore: ObservableObject {
    typealias DataFetcher = @Sendable (URL) async throws -> Data

    static let shared = ICSCalendarStore()
    nonisolated static let didChangeNotification = Notification.Name("nool.calendar.icsDidChange")
    static let syncTTL: TimeInterval = 15 * 60
    nonisolated static let maxFileSizeBytes = 15 * 1024 * 1024

    @Published private(set) var sources: [ICSCalendarSource] = []
    @Published private(set) var refreshingSourceIDs: Set<UUID> = []

    private let directoryURL: URL
    private let fetcher: DataFetcher
    private let cache = ICSParsedCalendarCache()

    init(
        directoryURL: URL? = nil,
        fetcher: DataFetcher? = nil
    ) {
        self.directoryURL = directoryURL ?? Self.defaultDirectoryURL()
        self.fetcher = fetcher ?? Self.defaultFetchData
        loadSourcesFromDisk()
    }

    var hasEnabledSources: Bool {
        sources.contains(where: \.isEnabled)
    }

    var isRefreshingAny: Bool {
        !refreshingSourceIDs.isEmpty
    }

    func activeEventRequests() -> [ICSCalendarEventRequest] {
        sources
            .filter(\.isEnabled)
            .map { source in
                ICSCalendarEventRequest(
                    sourceID: source.id,
                    title: source.name,
                    fileURL: icsFileURL(for: source.id)
                )
            }
    }

    nonisolated func loadEvents(
        requests: [ICSCalendarEventRequest],
        from startDate: Date,
        to endDate: Date,
        conferenceDetailsThrough: Date = .distantFuture
    ) -> [CalendarEvent] {
        guard !requests.isEmpty, startDate < endDate else { return [] }
        let range = DateInterval(start: startDate, end: endDate)
        var allEvents: [CalendarEvent] = []
        for request in requests {
            guard let parsed = cache.parsedCalendar(for: request) else { continue }
            allEvents.append(contentsOf: parsed.events(
                in: range,
                calendarTitle: request.title,
                sourceID: request.sourceID,
                conferenceDetailsThrough: conferenceDetailsThrough
            ))
        }
        return allEvents.sorted { $0.startDate < $1.startDate }
    }

    @discardableResult
    func addSubscription(
        urlString rawURL: String,
        customName: String? = nil
    ) async throws -> ICSCalendarSource {
        let normalizedURL = try Self.normalizeSubscriptionURL(rawURL)
        let data = try await fetchICSData(from: normalizedURL)
        let parsed = try parseICSData(data)

        let id = UUID()
        let fallbackName = parsed.name ?? normalizedURL.host ?? "ICS календарь"
        let trimmedCustom = customName?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let name = trimmedCustom.isEmpty ? fallbackName : trimmedCustom

        try writeICSData(data, for: id)
        cache.store(parsed, for: id, fileURL: icsFileURL(for: id))

        let source = ICSCalendarSource(
            id: id,
            name: name,
            kind: .subscription(urlString: normalizedURL.absoluteString),
            isEnabled: true,
            lastSyncedAt: Date(),
            lastError: nil,
            cachedEventCount: parsed.events.count
        )
        sources.append(source)
        saveSourcesToDisk()
        notifyChange()
        return source
    }

    @discardableResult
    func importFile(
        from fileURL: URL,
        customName: String? = nil
    ) async throws -> ICSCalendarSource {
        let data: Data = try await Task.detached(priority: .userInitiated) {
            let scoped = fileURL.startAccessingSecurityScopedResource()
            defer {
                if scoped { fileURL.stopAccessingSecurityScopedResource() }
            }
            if let values = try? fileURL.resourceValues(forKeys: [.fileSizeKey]),
               let fileSize = values.fileSize,
               fileSize > Self.maxFileSizeBytes {
                throw ICSCalendarStoreError.fileTooLarge
            }
            guard let loaded = try? Data(contentsOf: fileURL) else {
                throw ICSCalendarStoreError.unreadableFile
            }
            guard loaded.count <= Self.maxFileSizeBytes else {
                throw ICSCalendarStoreError.fileTooLarge
            }
            return loaded
        }.value

        let parsed = try parseICSData(data)
        let id = UUID()
        let defaultFileName = fileURL.deletingPathExtension().lastPathComponent
        let fallbackName = parsed.name ?? (defaultFileName.isEmpty ? "Импортированный календарь" : defaultFileName)
        let trimmedCustom = customName?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let name = trimmedCustom.isEmpty ? fallbackName : trimmedCustom

        try writeICSData(data, for: id)
        cache.store(parsed, for: id, fileURL: icsFileURL(for: id))

        let source = ICSCalendarSource(
            id: id,
            name: name,
            kind: .importedFile(fileName: fileURL.lastPathComponent),
            isEnabled: true,
            lastSyncedAt: Date(),
            lastError: nil,
            cachedEventCount: parsed.events.count
        )
        sources.append(source)
        saveSourcesToDisk()
        notifyChange()
        return source
    }

    func refreshSubscriptionsIfNeeded(force: Bool = false) async {
        let now = Date()
        let targets = sources.filter { source in
            guard source.isEnabled, source.isSubscription else { return false }
            if force { return true }
            guard let lastSyncedAt = source.lastSyncedAt else { return true }
            return now.timeIntervalSince(lastSyncedAt) >= Self.syncTTL
        }
        guard !targets.isEmpty else { return }

        for source in targets {
            await refreshSource(id: source.id, notify: false)
        }
        notifyChange()
    }

    func refreshSource(id: UUID, notify: Bool = true) async {
        guard let index = sources.firstIndex(where: { $0.id == id }),
              let url = sources[index].subscriptionURL,
              !refreshingSourceIDs.contains(id) else { return }

        refreshingSourceIDs.insert(id)
        defer { refreshingSourceIDs.remove(id) }

        do {
            let data = try await fetchICSData(from: url)
            let parsed = try parseICSData(data)
            try writeICSData(data, for: id)
            cache.store(parsed, for: id, fileURL: icsFileURL(for: id))

            if let updatedIndex = sources.firstIndex(where: { $0.id == id }) {
                sources[updatedIndex].lastSyncedAt = Date()
                sources[updatedIndex].lastError = nil
                sources[updatedIndex].cachedEventCount = parsed.events.count
                saveSourcesToDisk()
                if notify { notifyChange() }
            }
        } catch {
            if let updatedIndex = sources.firstIndex(where: { $0.id == id }) {
                sources[updatedIndex].lastError = error.localizedDescription
                saveSourcesToDisk()
            }
        }
    }

    func setEnabled(_ enabled: Bool, for id: UUID) {
        guard let index = sources.firstIndex(where: { $0.id == id }),
              sources[index].isEnabled != enabled else { return }
        sources[index].isEnabled = enabled
        saveSourcesToDisk()
        notifyChange()
    }

    func rename(_ name: String, for id: UUID) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty,
              let index = sources.firstIndex(where: { $0.id == id }),
              sources[index].name != trimmed else { return }
        sources[index].name = trimmed
        saveSourcesToDisk()
        notifyChange()
    }

    func remove(id: UUID) {
        guard let index = sources.firstIndex(where: { $0.id == id }) else { return }
        sources.remove(at: index)
        cache.remove(sourceID: id)
        try? FileManager.default.removeItem(at: icsFileURL(for: id))
        saveSourcesToDisk()
        notifyChange()
    }

    static func normalizeSubscriptionURL(_ raw: String) throws -> URL {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { throw ICSCalendarStoreError.invalidURL }

        let normalizedString: String
        if trimmed.lowercased().hasPrefix("webcal://") {
            normalizedString = "https://" + trimmed.dropFirst("webcal://".count)
        } else if trimmed.lowercased().hasPrefix("webcals://") {
            normalizedString = "https://" + trimmed.dropFirst("webcals://".count)
        } else {
            normalizedString = trimmed
        }

        guard let url = URL(string: normalizedString),
              let scheme = url.scheme?.lowercased(),
              let host = url.host, !host.isEmpty else {
            throw ICSCalendarStoreError.invalidURL
        }
        guard scheme == "https" || scheme == "http" else {
            throw ICSCalendarStoreError.unsupportedScheme
        }
        return url
    }

    private func fetchICSData(from url: URL) async throws -> Data {
        let fetcher = self.fetcher
        do {
            let data = try await fetcher(url)
            guard data.count <= Self.maxFileSizeBytes else {
                throw ICSCalendarStoreError.fileTooLarge
            }
            return data
        } catch let error as ICSCalendarStoreError {
            throw error
        } catch {
            throw ICSCalendarStoreError.downloadFailed(error.localizedDescription)
        }
    }

    private func parseICSData(_ data: Data) throws -> ICSParsedCalendar {
        do {
            return try ICSCalendarParser.parse(data: data)
        } catch {
            throw ICSCalendarStoreError.parseFailed(error.localizedDescription)
        }
    }

    private func notifyChange() {
        NotificationCenter.default.post(name: Self.didChangeNotification, object: self)
    }

    private func ensureDirectoryExists() throws {
        try FileManager.default.createDirectory(
            at: directoryURL,
            withIntermediateDirectories: true,
            attributes: [.posixPermissions: 0o700]
        )
    }

    private var sourcesFileURL: URL {
        directoryURL.appendingPathComponent("sources.json")
    }

    private func icsFileURL(for id: UUID) -> URL {
        directoryURL.appendingPathComponent("\(id.uuidString).ics")
    }

    private func writeICSData(_ data: Data, for id: UUID) throws {
        try ensureDirectoryExists()
        let url = icsFileURL(for: id)
        try data.write(to: url, options: .atomic)
        try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
    }

    private func loadSourcesFromDisk() {
        guard let data = try? Data(contentsOf: sourcesFileURL),
              let decoded = try? JSONDecoder().decode([ICSCalendarSource].self, from: data) else {
            sources = []
            return
        }
        sources = decoded
    }

    private func saveSourcesToDisk() {
        do {
            try ensureDirectoryExists()
            let data = try JSONEncoder().encode(sources)
            try data.write(to: sourcesFileURL, options: .atomic)
            try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: sourcesFileURL.path)
        } catch {
            // Preserve in-memory state if disk write fails.
        }
    }

    private static func defaultDirectoryURL() -> URL {
        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSTemporaryDirectory(), isDirectory: true)
        return appSupport
            .appendingPathComponent("NooL App", isDirectory: true)
            .appendingPathComponent("CalendarICS", isDirectory: true)
    }

    private static func defaultFetchData(from url: URL) async throws -> Data {
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 20)
        request.setValue("text/calendar, text/plain;q=0.9, */*;q=0.1", forHTTPHeaderField: "Accept")
        let (data, response) = try await URLSession.shared.data(for: request)
        if let http = response as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
            throw ICSCalendarStoreError.downloadFailed("HTTP \(http.statusCode)")
        }
        return data
    }
}
