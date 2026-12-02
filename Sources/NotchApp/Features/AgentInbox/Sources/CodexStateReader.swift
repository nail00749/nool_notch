import Foundation
import SQLite3

enum CodexStateReaderError: Error, Equatable, Sendable {
    case databaseUnavailable
    case unsupportedSchema
    case queryFailed
}

struct CodexStateReader: Sendable {
    static let sourceID = "codex-desktop"

    let databaseURL: URL
    let maximumCandidateCount: Int
    let rolloutTailByteLimit: UInt64
    let sessionSourceID: String
    let acceptedThreadSources: [String]
    let agentName: String
    let sessionIDPrefix: String
    private let statusCache = RolloutStatusCache()
    private let queryCache = DatabaseQueryCache()

    init(
        databaseURL: URL = CodexStateReader.defaultDatabaseURL(),
        maximumCandidateCount: Int = 50,
        rolloutTailByteLimit: UInt64 = 256 * 1_024,
        sessionSourceID: String = CodexStateReader.sourceID,
        acceptedThreadSources: [String] = ["vscode", "appServer"],
        agentName: String = "Codex",
        sessionIDPrefix: String = ""
    ) {
        self.databaseURL = databaseURL
        self.maximumCandidateCount = maximumCandidateCount
        self.rolloutTailByteLimit = rolloutTailByteLimit
        self.sessionSourceID = sessionSourceID
        self.acceptedThreadSources = acceptedThreadSources
        self.agentName = agentName
        self.sessionIDPrefix = sessionIDPrefix
    }

    func loadSessions(now: Date = .now) throws -> [AISession] {
        guard FileManager.default.fileExists(atPath: databaseURL.path) else {
            queryCache.clear()
            throw CodexStateReaderError.databaseUnavailable
        }

        let dbVersion = DatabaseQueryCache.Version.capture(databasePath: databaseURL.path)
        if let dbVersion, let cachedRows = queryCache.rows(for: dbVersion) {
            return buildSessions(from: cachedRows, now: now)
        }

        var database: OpaquePointer?
        let openResult = sqlite3_open_v2(
            databaseURL.path,
            &database,
            SQLITE_OPEN_READONLY | SQLITE_OPEN_FULLMUTEX,
            nil
        )
        guard openResult == SQLITE_OK, let database else {
            if let database { sqlite3_close(database) }
            throw CodexStateReaderError.databaseUnavailable
        }
        defer { sqlite3_close(database) }
        // The eligibility guard and selected rows must share one read snapshot:
        // Codex may update timestamps or migrate indexes between statements.
        guard sqlite3_exec(database, "BEGIN DEFERRED TRANSACTION;", nil, nil, nil) == SQLITE_OK else {
            throw CodexStateReaderError.queryFailed
        }
        defer { sqlite3_exec(database, "ROLLBACK;", nil, nil, nil) }

        let columns = tableColumns(database: database, table: "threads")
        guard columns.contains("id"),
              columns.contains("archived"),
              columns.contains("source") else {
            throw CodexStateReaderError.unsupportedSchema
        }

        guard let timestampExpression = timestampExpression(columns: columns) else {
            throw CodexStateReaderError.unsupportedSchema
        }
        let createdExpression = createdTimestampExpression(columns: columns) ?? "NULL"

        let cwdExpression = columns.contains("cwd") ? "cwd" : "NULL"
        let modelExpression = columns.contains("model") ? "model" : "NULL"
        let rolloutExpression = columns.contains("rollout_path") ? "rollout_path" : "NULL"

        guard acceptedThreadSources.isEmpty == false else { return [] }
        let sourcePlaceholders = Array(
            repeating: "?",
            count: acceptedThreadSources.count
        ).joined(separator: ", ")
        let indexedOrder = Self.indexedTimestampOrder(database: database, columns: columns)
        let indexClause = indexedOrder.map { " INDEXED BY \(Self.quotedIdentifier($0.index))" } ?? ""
        let orderExpression = indexedOrder.map { Self.quotedIdentifier($0.column) } ?? timestampExpression
        func query(indexClause: String, orderExpression: String) -> String { """
            SELECT id, \(cwdExpression), \(modelExpression),
                   \(rolloutExpression), \(timestampExpression), \(createdExpression)
            FROM threads\(indexClause)
            WHERE archived = 0
              AND source IN (\(sourcePlaceholders))
            ORDER BY \(orderExpression) DESC
            LIMIT ?;
            """ }
        let sql = query(indexClause: indexClause, orderExpression: orderExpression)

        var statement: OpaquePointer?
        var prepared = sqlite3_prepare_v2(database, sql, -1, &statement, nil)
        if prepared != SQLITE_OK, indexedOrder != nil {
            if let statement { sqlite3_finalize(statement) }
            statement = nil
            prepared = sqlite3_prepare_v2(database, query(indexClause: "", orderExpression: timestampExpression), -1, &statement, nil)
        }
        guard prepared == SQLITE_OK,
              let statement else {
            throw CodexStateReaderError.queryFailed
        }
        defer { sqlite3_finalize(statement) }
        for (index, source) in acceptedThreadSources.enumerated() {
            sqlite3_bind_text(
                statement,
                Int32(index + 1),
                source,
                -1,
                unsafeBitCast(-1, to: sqlite3_destructor_type.self)
            )
        }
        sqlite3_bind_int(
            statement,
            Int32(acceptedThreadSources.count + 1),
            Int32(max(1, maximumCandidateCount))
        )

        var rows: [DatabaseQueryCache.ThreadRow] = []
        while sqlite3_step(statement) == SQLITE_ROW {
            guard let threadID = columnString(statement, index: 0),
                  threadID.isEmpty == false else { continue }
            rows.append(DatabaseQueryCache.ThreadRow(
                threadID: threadID,
                workspace: columnString(statement, index: 1),
                model: columnString(statement, index: 2),
                rolloutPath: columnString(statement, index: 3),
                timestamp: sqlite3_column_double(statement, 4),
                createdTimestamp: sqlite3_column_double(statement, 5)
            ))
        }

        guard sqlite3_errcode(database) == SQLITE_DONE || sqlite3_errcode(database) == SQLITE_OK else {
            throw CodexStateReaderError.queryFailed
        }
        if let dbVersion {
            queryCache.store(rows, for: dbVersion)
        }
        return buildSessions(from: rows, now: now)
    }

    private func buildSessions(from rows: [DatabaseQueryCache.ThreadRow], now: Date) -> [AISession] {
        var sessions: [AISession] = []
        sessions.reserveCapacity(rows.count)
        var rolloutPaths = Set<String>()
        defer { statusCache.retain(only: rolloutPaths) }
        for row in rows {
            let updatedAt = row.timestamp > 0 ? Date(timeIntervalSince1970: row.timestamp) : now
            let startedAt = row.createdTimestamp > 0
                ? Date(timeIntervalSince1970: row.createdTimestamp)
                : nil
            if let rolloutPath = row.rolloutPath { rolloutPaths.insert(rolloutPath) }
            let status = row.rolloutPath.map { cachedStatus(rolloutPath: $0) } ?? .unknown
            let title = row.workspace.flatMap { path -> String? in
                let name = URL(fileURLWithPath: path).lastPathComponent
                return name.isEmpty ? nil : name
            } ?? "\(agentName) session"

            sessions.append(AISession(
                id: AISessionID(
                    sourceID: sessionSourceID,
                    sessionID: sessionIDPrefix + row.threadID
                ),
                agentName: agentName,
                title: title,
                workspacePath: row.workspace,
                modelName: row.model,
                status: status,
                startedAt: startedAt,
                lastActivity: updatedAt,
                isStale: false
            ))
        }
        return sessions
    }

    /// Polling re-reads every candidate rollout; parse a file again only when it changed.
    func cachedStatus(rolloutPath: String) -> AISessionStatus {
        guard let attributes = try? FileManager.default.attributesOfItem(atPath: rolloutPath),
              let size = (attributes[.size] as? NSNumber)?.uint64Value,
              let modifiedAt = attributes[.modificationDate] as? Date else {
            return latestStatus(rolloutPath: rolloutPath)
        }
        let version = RolloutStatusCache.Version(size: size, modifiedAt: modifiedAt)
        if let status = statusCache.status(for: rolloutPath, version: version) { return status }
        let status = latestStatus(rolloutPath: rolloutPath)
        statusCache.store(status, for: rolloutPath, version: version)
        return status
    }

    func latestStatus(rolloutPath: String) -> AISessionStatus {
        guard FileManager.default.fileExists(atPath: rolloutPath),
              let handle = try? FileHandle(forReadingFrom: URL(fileURLWithPath: rolloutPath)) else {
            return .unknown
        }
        defer { try? handle.close() }

        let end = (try? handle.seekToEnd()) ?? 0
        let start = end > rolloutTailByteLimit ? end - rolloutTailByteLimit : 0
        try? handle.seek(toOffset: start)
        guard var data = try? handle.readToEnd(), data.isEmpty == false else { return .unknown }

        if start > 0, let newline = data.firstIndex(of: 0x0A) {
            data.removeSubrange(data.startIndex...newline)
        }

        for line in data.split(separator: 0x0A).reversed() {
            guard let object = try? JSONSerialization.jsonObject(with: Data(line)) as? [String: Any],
                  object["type"] as? String == "event_msg",
                  let payload = object["payload"] as? [String: Any],
                  let eventType = payload["type"] as? String else { continue }
            switch eventType {
            case "task_started":
                return .running
            case "task_complete", "turn_aborted":
                return .completed
            case "turn_failed":
                return .failed
            default:
                continue
            }
        }
        return .unknown
    }

    static func defaultDatabaseURL(
        environment: [String: String] = ProcessInfo.processInfo.environment,
        homeDirectory: URL = FileManager.default.homeDirectoryForCurrentUser
    ) -> URL {
        let root: URL
        if let configured = environment["CODEX_HOME"], configured.isEmpty == false {
            root = URL(fileURLWithPath: configured, isDirectory: true)
        } else {
            root = homeDirectory.appendingPathComponent(".codex", isDirectory: true)
        }
        return root.appendingPathComponent("state_5.sqlite")
    }

    private func tableColumns(database: OpaquePointer, table: String) -> Set<String> {
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(database, "PRAGMA table_info(\(table));", -1, &statement, nil) == SQLITE_OK,
              let statement else { return [] }
        defer { sqlite3_finalize(statement) }

        var columns = Set<String>()
        while sqlite3_step(statement) == SQLITE_ROW {
            if let name = columnString(statement, index: 1) {
                columns.insert(name)
            }
        }
        return columns
    }

    /// COALESCE/NULLIF and unit conversion prevent SQLite from ordering by its
    /// existing timestamp index. Use that index only when its raw order is
    /// provably identical: every primary timestamp is a unique nonzero integer.
    /// Otherwise retain the original query, including its fallback/tie behavior.
    /// This checks only the small covering index, never writes the Codex database.
    static func indexedTimestampOrder(
        database: OpaquePointer,
        columns: Set<String>
    ) -> (column: String, index: String)? {
        let milliseconds = ["recency_at_ms", "updated_at_ms", "created_at_ms"]
        let preference = milliseconds + ["recency_at", "updated_at", "created_at"]
        guard let column = preference.first(where: columns.contains) else { return nil }

        var indexes: OpaquePointer?
        guard sqlite3_prepare_v2(database, "PRAGMA index_list(threads);", -1, &indexes, nil) == SQLITE_OK,
              let indexes else { return nil }
        defer { sqlite3_finalize(indexes) }

        while sqlite3_step(indexes) == SQLITE_ROW {
            // A partial index cannot cover arbitrary archived/source predicates.
            guard sqlite3_column_int(indexes, 4) == 0,
                  let name = sqlite3_column_text(indexes, 1) else { continue }
            let index = String(cString: name)
            var info: OpaquePointer?
            let pragma = "PRAGMA index_info(\(quotedIdentifier(index)));"
            guard sqlite3_prepare_v2(database, pragma, -1, &info, nil) == SQLITE_OK,
                  let info else { continue }
            let firstMatches = sqlite3_step(info) == SQLITE_ROW
                && sqlite3_column_text(info, 2).map { String(cString: $0) == column } == true
            sqlite3_finalize(info)
            guard firstMatches else { continue }

            let identifier = quotedIdentifier(column)
            // Within ±2^52, distinct integer milliseconds stay distinct after
            // division by 1000.0. Outside it, rounding can introduce legacy ties.
            let range = milliseconds.contains(column)
                ? " OR \(identifier) > 4503599627370496 OR \(identifier) < -4503599627370496"
                : ""
            let guardSQL = """
                SELECT 1 FROM threads INDEXED BY \(quotedIdentifier(index))
                GROUP BY \(identifier)
                HAVING COUNT(*) > 1 OR typeof(\(identifier)) != 'integer'
                    OR \(identifier) = 0\(range)
                LIMIT 1;
                """
            var validation: OpaquePointer?
            guard sqlite3_prepare_v2(database, guardSQL, -1, &validation, nil) == SQLITE_OK,
                  let validation else { return nil }
            let result = sqlite3_step(validation)
            sqlite3_finalize(validation)
            guard result == SQLITE_DONE else { return nil }
            return (column, index)
        }
        return nil
    }

    private static func quotedIdentifier(_ name: String) -> String {
        "\"" + name.replacingOccurrences(of: "\"", with: "\"\"") + "\""
    }

    private func timestampExpression(columns: Set<String>) -> String? {
        var expressions: [String] = []
        for millisecondColumn in ["recency_at_ms", "updated_at_ms", "created_at_ms"]
        where columns.contains(millisecondColumn) {
            expressions.append("NULLIF(\(millisecondColumn), 0) / 1000.0")
        }
        for secondColumn in ["recency_at", "updated_at", "created_at"]
        where columns.contains(secondColumn) {
            expressions.append("NULLIF(\(secondColumn), 0)")
        }
        guard expressions.isEmpty == false else { return nil }
        return "COALESCE(\(expressions.joined(separator: ", ")), 0)"
    }

    private func createdTimestampExpression(columns: Set<String>) -> String? {
        if columns.contains("created_at_ms") {
            return "NULLIF(created_at_ms, 0) / 1000.0"
        }
        if columns.contains("created_at") {
            return "NULLIF(created_at, 0)"
        }
        return nil
    }

    private func coalesceExpression(
        candidates: [String],
        columns: Set<String>,
        fallback: String
    ) -> String {
        let available = candidates.filter(columns.contains).map { "NULLIF(\($0), '')" }
        return "COALESCE(\((available + [fallback]).joined(separator: ", ")))"
    }

    private func columnString(_ statement: OpaquePointer, index: Int32) -> String? {
        guard sqlite3_column_type(statement, index) != SQLITE_NULL,
              let value = sqlite3_column_text(statement, index) else { return nil }
        return String(cString: value)
    }
}

private final class RolloutStatusCache: @unchecked Sendable {
    struct Version: Equatable {
        let size: UInt64
        let modifiedAt: Date
    }

    private let lock = NSLock()
    private var entries: [String: (version: Version, status: AISessionStatus)] = [:]

    func status(for path: String, version: Version) -> AISessionStatus? {
        lock.withLock {
            guard let entry = entries[path], entry.version == version else { return nil }
            return entry.status
        }
    }

    func store(_ status: AISessionStatus, for path: String, version: Version) {
        lock.withLock { entries[path] = (version, status) }
    }

    func retain(only paths: Set<String>) {
        lock.withLock { entries = entries.filter { paths.contains($0.key) } }
    }
}

private final class DatabaseQueryCache: @unchecked Sendable {
    struct FileStamp: Equatable {
        let inode: UInt64
        let size: UInt64
        let modifiedAt: Date

        static func capture(path: String) -> FileStamp? {
            guard let attrs = try? FileManager.default.attributesOfItem(atPath: path),
                  let inode = (attrs[.systemFileNumber] as? NSNumber)?.uint64Value,
                  let size = (attrs[.size] as? NSNumber)?.uint64Value,
                  let modifiedAt = attrs[.modificationDate] as? Date else {
                return nil
            }
            return FileStamp(inode: inode, size: size, modifiedAt: modifiedAt)
        }
    }

    struct Version: Equatable {
        let db: FileStamp
        let wal: FileStamp?
        let shm: FileStamp?

        static func capture(databasePath: String) -> Version? {
            guard let db = FileStamp.capture(path: databasePath) else { return nil }
            return Version(
                db: db,
                wal: FileStamp.capture(path: databasePath + "-wal"),
                shm: FileStamp.capture(path: databasePath + "-shm")
            )
        }
    }

    struct ThreadRow: Sendable {
        let threadID: String
        let workspace: String?
        let model: String?
        let rolloutPath: String?
        let timestamp: Double
        let createdTimestamp: Double
    }

    private let lock = NSLock()
    private var cached: (version: Version, rows: [ThreadRow])?

    func rows(for version: Version) -> [ThreadRow]? {
        lock.withLock {
            guard let cached, cached.version == version else { return nil }
            return cached.rows
        }
    }

    func store(_ rows: [ThreadRow], for version: Version) {
        lock.withLock { cached = (version, rows) }
    }

    func clear() {
        lock.withLock { cached = nil }
    }
}
