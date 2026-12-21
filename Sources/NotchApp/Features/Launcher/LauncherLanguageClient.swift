import CoreServices
import Foundation

struct LauncherLanguageCardData: Hashable, Sendable {
    enum Kind: String, Hashable, Sendable {
        case translation
        case definition
    }

    let kind: Kind
    let badge: String
    let queryText: String
    let primaryText: String
    let phonetic: String?
    let details: [String]
    let sourceLabel: String
}

protocol LauncherLanguageLookup: Sendable {
    func lookup(_ query: LauncherLanguageQuery) async throws -> [LauncherLanguageCardData]
}

enum LauncherLanguageError: LocalizedError {
    case notFound
    case networkUnavailable

    var errorDescription: String? {
        switch self {
        case .notFound: "Ничего не найдено в словаре."
        case .networkUnavailable: "Не удалось выполнить перевод."
        }
    }
}

struct DefaultLauncherLanguageClient: LauncherLanguageLookup, @unchecked Sendable {
    private let session: URLSession

    init(session: URLSession? = nil) {
        if let session {
            self.session = session
            return
        }
        let configuration = URLSessionConfiguration.ephemeral
        configuration.httpCookieStorage = nil
        configuration.urlCredentialStorage = nil
        configuration.waitsForConnectivity = false
        configuration.timeoutIntervalForRequest = 6
        configuration.timeoutIntervalForResource = 8
        self.session = URLSession(configuration: configuration)
    }

    func lookup(_ query: LauncherLanguageQuery) async throws -> [LauncherLanguageCardData] {
        switch query.mode {
        case let .translate(source, target):
            return try await lookupTranslation(
                text: query.text,
                source: source,
                target: target,
                includeDefinition: query.isSingleWord,
                isExplicit: query.isExplicit
            )
        case .define:
            return try await lookupDefinition(text: query.text)
        }
    }

    private func lookupTranslation(
        text: String,
        source: LauncherLanguageCode,
        target: LauncherLanguageCode,
        includeDefinition: Bool,
        isExplicit: Bool
    ) async throws -> [LauncherLanguageCardData] {
        async let translationTask: LauncherLanguageCardData? = {
            if isExplicit {
                return try await fetchTranslation(text: text, source: source, target: target)
            }
            return try? await fetchTranslation(text: text, source: source, target: target)
        }()
        async let definitionTask: LauncherLanguageCardData? = includeDefinition
            ? fetchBestDefinition(word: text)
            : nil

        let translation = try await translationTask
        let definition = await definitionTask

        var cards: [LauncherLanguageCardData] = []
        if let translation {
            let isIdentical = translation.primaryText.caseInsensitiveCompare(text) == .orderedSame
            if isExplicit || !isIdentical {
                cards.append(translation)
            }
        }
        if let definition {
            cards.append(definition)
        }
        return cards
    }

    private func lookupDefinition(text: String) async throws -> [LauncherLanguageCardData] {
        async let definitionTask = fetchBestDefinition(word: text)
        let autoTarget: LauncherLanguageCode = LauncherLanguageQuery.containsCyrillic(text) ? .en : .ru
        async let translationTask: LauncherLanguageCardData? = try? fetchTranslation(
            text: text,
            source: .auto,
            target: autoTarget
        )

        var cards: [LauncherLanguageCardData] = []
        if let definition = await definitionTask {
            cards.append(definition)
        }
        if let translation = await translationTask,
           translation.primaryText.caseInsensitiveCompare(text) != .orderedSame {
            cards.append(translation)
        }
        guard !cards.isEmpty else { throw LauncherLanguageError.notFound }
        return cards
    }

    private func fetchTranslation(
        text: String,
        source: LauncherLanguageCode,
        target: LauncherLanguageCode
    ) async throws -> LauncherLanguageCardData {
        if let card = try? await fetchGoogleTranslation(text: text, source: source, target: target) {
            return card
        }
        if let card = try? await fetchMyMemoryTranslation(text: text, source: source, target: target) {
            return card
        }
        throw LauncherLanguageError.networkUnavailable
    }

    private func fetchGoogleTranslation(
        text: String,
        source: LauncherLanguageCode,
        target: LauncherLanguageCode
    ) async throws -> LauncherLanguageCardData {
        var components = URLComponents(string: "https://translate.googleapis.com/translate_a/single")!
        components.queryItems = [
            URLQueryItem(name: "client", value: "gtx"),
            URLQueryItem(name: "sl", value: source.apiCode),
            URLQueryItem(name: "tl", value: target.apiCode),
            URLQueryItem(name: "dt", value: "t"),
            URLQueryItem(name: "dt", value: "bd"),
            URLQueryItem(name: "q", value: text)
        ]
        guard let url = components.url else { throw LauncherLanguageError.networkUnavailable }
        let (data, response) = try await session.data(from: url)
        guard let http = response as? HTTPURLResponse, http.statusCode == 200, data.count <= 500_000 else {
            throw LauncherLanguageError.networkUnavailable
        }
        guard let card = Self.decodeGoogleTranslate(data, queryText: text, requestedSource: source, target: target) else {
            throw LauncherLanguageError.notFound
        }
        return card
    }

    private func fetchMyMemoryTranslation(
        text: String,
        source: LauncherLanguageCode,
        target: LauncherLanguageCode
    ) async throws -> LauncherLanguageCardData {
        let effectiveSource: LauncherLanguageCode = source == .auto
            ? (LauncherLanguageQuery.containsCyrillic(text) ? .ru : .en)
            : source
        var components = URLComponents(string: "https://api.mymemory.translated.net/get")!
        components.queryItems = [
            URLQueryItem(name: "q", value: text),
            URLQueryItem(name: "langpair", value: "\(effectiveSource.apiCode)|\(target.apiCode)")
        ]
        guard let url = components.url else { throw LauncherLanguageError.networkUnavailable }
        let (data, response) = try await session.data(from: url)
        guard let http = response as? HTTPURLResponse, http.statusCode == 200, data.count <= 500_000 else {
            throw LauncherLanguageError.networkUnavailable
        }
        guard let card = Self.decodeMyMemory(data, queryText: text, source: effectiveSource, target: target) else {
            throw LauncherLanguageError.notFound
        }
        return card
    }

    private func fetchBestDefinition(word: String) async -> LauncherLanguageCardData? {
        if !LauncherLanguageQuery.containsCyrillic(word),
           let apiCard = try? await fetchFreeDictionary(word: word) {
            return apiCard
        }
        if let systemCard = Self.systemDictionaryDefinition(for: word) {
            return systemCard
        }
        if LauncherLanguageQuery.containsCyrillic(word),
           let wikiCard = try? await fetchWikiSummary(word: word, host: "ru.wikipedia.org", sourceLabel: "Википедия") {
            return wikiCard
        }
        return nil
    }

    private func fetchFreeDictionary(word: String) async throws -> LauncherLanguageCardData {
        let trimmed = word.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let encoded = trimmed.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed),
              let url = URL(string: "https://api.dictionaryapi.dev/api/v2/entries/en/\(encoded)") else {
            throw LauncherLanguageError.notFound
        }
        let (data, response) = try await session.data(from: url)
        guard let http = response as? HTTPURLResponse, http.statusCode == 200, data.count <= 500_000 else {
            throw LauncherLanguageError.notFound
        }
        guard let card = Self.decodeFreeDictionary(data, queryText: trimmed) else {
            throw LauncherLanguageError.notFound
        }
        return card
    }

    private func fetchWikiSummary(word: String, host: String, sourceLabel: String) async throws -> LauncherLanguageCardData {
        let trimmed = word.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let encoded = trimmed.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed),
              let url = URL(string: "https://\(host)/api/rest_v1/page/summary/\(encoded)") else {
            throw LauncherLanguageError.notFound
        }
        var request = URLRequest(url: url)
        request.setValue("NooLApp/1.0", forHTTPHeaderField: "User-Agent")
        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse, http.statusCode == 200, data.count <= 500_000 else {
            throw LauncherLanguageError.notFound
        }
        guard let card = Self.decodeWikiSummary(data, queryText: trimmed, sourceLabel: sourceLabel) else {
            throw LauncherLanguageError.notFound
        }
        return card
    }

    static func systemDictionaryDefinition(for word: String) -> LauncherLanguageCardData? {
        let trimmed = word.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let range = CFRange(location: 0, length: trimmed.utf16.count)
        guard let raw = DCSCopyTextDefinition(nil, trimmed as CFString, range)?.takeRetainedValue() as String? else {
            return nil
        }
        let normalized = raw
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\n+", with: " ", options: .regularExpression)
            .replacingOccurrences(of: #"\s{2,}"#, with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !normalized.isEmpty else { return nil }
        let clipped = normalized.count > 260 ? String(normalized.prefix(257)) + "…" : normalized
        return LauncherLanguageCardData(
            kind: .definition,
            badge: "СЛОВАРЬ",
            queryText: trimmed,
            primaryText: clipped,
            phonetic: nil,
            details: [],
            sourceLabel: "Словарь macOS"
        )
    }

    static func decodeGoogleTranslate(
        _ data: Data,
        queryText: String,
        requestedSource: LauncherLanguageCode,
        target: LauncherLanguageCode
    ) -> LauncherLanguageCardData? {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [Any],
              let segments = root.first as? [Any] else { return nil }

        let translated = segments.compactMap { segment -> String? in
            (segment as? [Any])?.first as? String
        }.joined().trimmingCharacters(in: .whitespacesAndNewlines)
        guard !translated.isEmpty else { return nil }

        let detectedRaw = (root.count > 2 ? root[2] as? String : nil)?.lowercased()
        let sourceLabel = detectedRaw.map { $0.uppercased() } ?? requestedSource.shortTitle

        var details: [String] = []
        if root.count > 1, let dictGroups = root[1] as? [Any] {
            for group in dictGroups.prefix(3) {
                guard let parts = group as? [Any],
                      let pos = parts.first as? String,
                      parts.count > 1,
                      let terms = parts[1] as? [String],
                      !terms.isEmpty else { continue }
                let joined = terms.prefix(4).joined(separator: ", ")
                details.append("\(pos): \(joined)")
            }
        }

        return LauncherLanguageCardData(
            kind: .translation,
            badge: "\(sourceLabel) → \(target.shortTitle)",
            queryText: queryText,
            primaryText: translated,
            phonetic: nil,
            details: details,
            sourceLabel: "Google Translate"
        )
    }

    static func decodeMyMemory(
        _ data: Data,
        queryText: String,
        source: LauncherLanguageCode,
        target: LauncherLanguageCode
    ) -> LauncherLanguageCardData? {
        struct Payload: Decodable {
            struct ResponseData: Decodable { let translatedText: String? }
            let responseData: ResponseData?
        }
        guard let decoded = try? JSONDecoder().decode(Payload.self, from: data),
              let translated = decoded.responseData?.translatedText?.trimmingCharacters(in: .whitespacesAndNewlines),
              !translated.isEmpty else { return nil }
        return LauncherLanguageCardData(
            kind: .translation,
            badge: "\(source.shortTitle) → \(target.shortTitle)",
            queryText: queryText,
            primaryText: translated,
            phonetic: nil,
            details: [],
            sourceLabel: "MyMemory"
        )
    }

    static func decodeFreeDictionary(_ data: Data, queryText: String) -> LauncherLanguageCardData? {
        struct Entry: Decodable {
            struct Phonetic: Decodable { let text: String? }
            struct Meaning: Decodable {
                struct Definition: Decodable {
                    let definition: String
                    let example: String?
                }
                let partOfSpeech: String?
                let definitions: [Definition]
            }
            let word: String?
            let phonetic: String?
            let phonetics: [Phonetic]?
            let meanings: [Meaning]
        }
        guard let entries = try? JSONDecoder().decode([Entry].self, from: data),
              let first = entries.first else { return nil }

        let phonetic = first.phonetic ?? first.phonetics?.compactMap(\.text).first(where: { !$0.isEmpty })
        var lines: [String] = []
        for meaning in first.meanings {
            let pos = meaning.partOfSpeech.map { "(\($0)) " } ?? ""
            for def in meaning.definitions.prefix(2) {
                lines.append("\(pos)\(def.definition)")
                if lines.count >= 4 { break }
            }
            if lines.count >= 4 { break }
        }
        guard let primary = lines.first else { return nil }
        return LauncherLanguageCardData(
            kind: .definition,
            badge: "ЗНАЧЕНИЕ · EN",
            queryText: first.word ?? queryText,
            primaryText: primary,
            phonetic: phonetic,
            details: Array(lines.dropFirst().prefix(2)),
            sourceLabel: "Dictionary"
        )
    }

    static func decodeWikiSummary(_ data: Data, queryText: String, sourceLabel: String) -> LauncherLanguageCardData? {
        struct Summary: Decodable {
            let title: String?
            let description: String?
            let extract: String?
        }
        guard let summary = try? JSONDecoder().decode(Summary.self, from: data),
              let extract = summary.extract?.trimmingCharacters(in: .whitespacesAndNewlines),
              !extract.isEmpty else { return nil }
        let clipped = extract.count > 260 ? String(extract.prefix(257)) + "…" : extract
        let details = summary.description.flatMap { $0.isEmpty ? nil : [$0] } ?? []
        return LauncherLanguageCardData(
            kind: .definition,
            badge: "ЗНАЧЕНИЕ · RU",
            queryText: summary.title ?? queryText,
            primaryText: clipped,
            phonetic: nil,
            details: details,
            sourceLabel: sourceLabel
        )
    }
}
