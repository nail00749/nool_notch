import Darwin
import Foundation

enum DataDocumentFormat: String, CaseIterable, Sendable, Equatable {
    case json
    case ndjson
    case yaml
    case xml
    case toml
    case csv
    case tsv

    var displayName: String {
        switch self {
        case .json: "JSON"
        case .ndjson: "NDJSON"
        case .yaml: "YAML"
        case .xml: "XML"
        case .toml: "TOML"
        case .csv: "CSV"
        case .tsv: "TSV"
        }
    }

    var badgeSymbol: String {
        switch self {
        case .json, .ndjson: "curlybraces"
        case .yaml, .toml: "list.bullet.indent"
        case .xml: "chevron.left.forwardslash.chevron.right"
        case .csv, .tsv: "tablecells"
        }
    }
}

struct DataDocumentPayload: Sendable, Equatable {
    let title: String
    let sourceURL: URL?
    let remoteURL: URL?
    let format: DataDocumentFormat
    let isOpenAPI: Bool
    let text: String
    let byteCount: Int

    var kindLabel: String {
        isOpenAPI ? "Swagger / OpenAPI" : format.displayName
    }
}

enum DataViewerError: LocalizedError, Sendable, Equatable {
    case unsupportedFile
    case tooLarge
    case unreadable
    case invalidEncoding
    case emptyContent
    case invalidURL
    case networkFailure(String)
    case missingViewerResources

    var errorDescription: String? {
        switch self {
        case .unsupportedFile:
            "Поддерживаются локальные файлы JSON, YAML, XML, TOML, CSV, TSV и спецификации Swagger/OpenAPI."
        case .tooLarge:
            "Файл слишком большой для безопасного просмотра (максимум 16 МБ)."
        case .unreadable:
            "Не удалось прочитать файл."
        case .invalidEncoding:
            "Файл должен быть в текстовой кодировке UTF-8."
        case .emptyContent:
            "Содержимое пустое."
        case .invalidURL:
            "Введите корректный HTTP или HTTPS URL спецификации."
        case let .networkFailure(message):
            "Не удалось загрузить спецификацию: \(message)"
        case .missingViewerResources:
            "Не найдены встроенные ресурсы просмотра данных."
        }
    }
}

enum DataDocumentLoader {
    static let maximumBytes = 16 * 1_024 * 1_024

    private static let extensionMap: [String: DataDocumentFormat] = [
        "json": .json,
        "geojson": .json,
        "webmanifest": .json,
        "har": .json,
        "arb": .json,
        "swagger": .json,
        "openapi": .yaml,
        "jsonl": .ndjson,
        "ndjson": .ndjson,
        "yaml": .yaml,
        "yml": .yaml,
        "xml": .xml,
        "plist": .xml,
        "xhtml": .xml,
        "rss": .xml,
        "atom": .xml,
        "xsd": .xml,
        "wsdl": .xml,
        "toml": .toml,
        "csv": .csv,
        "tsv": .tsv
    ]

    nonisolated static var supportedExtensions: Set<String> {
        Set(extensionMap.keys)
    }

    nonisolated static func format(for url: URL) -> DataDocumentFormat? {
        guard url.isFileURL else { return nil }
        return extensionMap[url.pathExtension.lowercased()]
    }

    nonisolated static func supports(url: URL) -> Bool {
        format(for: url) != nil
    }

    nonisolated static func previewButtonTitle(for url: URL) -> String {
        let name = url.lastPathComponent.lowercased()
        if name.contains("swagger") || name.contains("openapi") {
            return "Просмотр Swagger"
        }
        guard let fmt = format(for: url) else { return "Просмотр" }
        return "Просмотр \(fmt.displayName)"
    }

    nonisolated static func load(from url: URL) throws -> DataDocumentPayload {
        guard let detectedFormat = format(for: url) else { throw DataViewerError.unsupportedFile }
        let descriptor = open(url.path, O_RDONLY | O_NOFOLLOW | O_NONBLOCK)
        guard descriptor >= 0 else { throw DataViewerError.unreadable }
        let handle = FileHandle(fileDescriptor: descriptor, closeOnDealloc: true)
        defer { try? handle.close() }

        var info = stat()
        guard fstat(descriptor, &info) == 0, (info.st_mode & S_IFMT) == S_IFREG else {
            throw DataViewerError.unsupportedFile
        }
        guard info.st_size > 0 else { throw DataViewerError.emptyContent }
        guard info.st_size <= maximumBytes else { throw DataViewerError.tooLarge }

        let data = (try? handle.read(upToCount: maximumBytes + 1)) ?? Data()
        guard !data.isEmpty else { throw DataViewerError.emptyContent }
        guard data.count <= maximumBytes else { throw DataViewerError.tooLarge }
        guard let text = String(data: data, encoding: .utf8) else {
            throw DataViewerError.invalidEncoding
        }

        let resolvedFormat = refineFormat(initial: detectedFormat, text: text)
        let isOpenAPI = detectOpenAPI(text: text, format: resolvedFormat)
        return DataDocumentPayload(
            title: url.lastPathComponent,
            sourceURL: url,
            remoteURL: nil,
            format: resolvedFormat,
            isOpenAPI: isOpenAPI,
            text: text,
            byteCount: data.count
        )
    }

    nonisolated static func loadFromText(_ rawText: String, title: String = "Буфер обмена") throws -> DataDocumentPayload {
        let trimmed = rawText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { throw DataViewerError.emptyContent }
        let byteCount = rawText.utf8.count
        guard byteCount <= maximumBytes else { throw DataViewerError.tooLarge }
        let format = inferFormat(from: trimmed)
        let isOpenAPI = detectOpenAPI(text: trimmed, format: format)
        return DataDocumentPayload(
            title: title,
            sourceURL: nil,
            remoteURL: nil,
            format: format,
            isOpenAPI: isOpenAPI,
            text: rawText,
            byteCount: byteCount
        )
    }

    nonisolated static func loadFromRemoteURL(_ urlString: String) async throws -> DataDocumentPayload {
        let trimmed = urlString.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let url = URL(string: trimmed),
              let scheme = url.scheme?.lowercased(),
              scheme == "http" || scheme == "https",
              url.host != nil else {
            throw DataViewerError.invalidURL
        }

        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 15)
        request.setValue("application/json, application/yaml, text/yaml, text/plain, */*", forHTTPHeaderField: "Accept")

        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await URLSession.shared.data(for: request)
        } catch {
            throw DataViewerError.networkFailure(error.localizedDescription)
        }

        if let http = response as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
            throw DataViewerError.networkFailure("HTTP \(http.statusCode)")
        }
        guard !data.isEmpty else { throw DataViewerError.emptyContent }
        guard data.count <= maximumBytes else { throw DataViewerError.tooLarge }
        guard let text = String(data: data, encoding: .utf8) else {
            throw DataViewerError.invalidEncoding
        }

        let hintedFormat = extensionMap[url.pathExtension.lowercased()]
        let format = hintedFormat.map { refineFormat(initial: $0, text: text) } ?? inferFormat(from: text)
        let isOpenAPI = detectOpenAPI(text: text, format: format)
        let title = url.lastPathComponent.isEmpty || url.lastPathComponent == "/"
            ? (url.host ?? "OpenAPI")
            : url.lastPathComponent
        return DataDocumentPayload(
            title: title,
            sourceURL: nil,
            remoteURL: url,
            format: format,
            isOpenAPI: isOpenAPI,
            text: text,
            byteCount: data.count
        )
    }

    nonisolated static func detectOpenAPI(text: String, format: DataDocumentFormat) -> Bool {
        guard format == .json || format == .yaml else { return false }
        let prefix = String(text.prefix(16_384))
        if format == .json {
            let hasVersion = prefix.range(
                of: #""(?:openapi|swagger)"\s*:\s*"[23]\.\d"#,
                options: .regularExpression
            ) != nil
            return hasVersion
        }
        // YAML root-level openapi: 3.x or swagger: "2.0"
        let hasYamlVersion = prefix.range(
            of: #"(?m)^(?:openapi|swagger)\s*:\s*['"]?[23]\.\d"#,
            options: .regularExpression
        ) != nil
        return hasYamlVersion
    }

    nonisolated static func inferFormat(from text: String) -> DataDocumentFormat {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.range(of: #"(?m)^\[[^\]]+\]\s*$"#, options: .regularExpression) != nil,
           trimmed.range(of: #"(?m)^[A-Za-z0-9_.-]+\s*=\s*.+"#, options: .regularExpression) != nil {
            return .toml
        }
        if trimmed.hasPrefix("{") || trimmed.hasPrefix("[") {
            // Check NDJSON (multiple lines each starting with {)
            let lines = trimmed.split(whereSeparator: \.isNewline).prefix(3)
            if lines.count >= 2,
               lines.allSatisfy({ $0.trimmingCharacters(in: .whitespaces).hasPrefix("{") && $0.trimmingCharacters(in: .whitespaces).hasSuffix("}") }) {
                if let firstData = trimmed.data(using: .utf8),
                   (try? JSONSerialization.jsonObject(with: firstData)) == nil {
                    return .ndjson
                }
            }
            return .json
        }
        if trimmed.hasPrefix("<") {
            return .xml
        }
        let sampleLines = trimmed.split(whereSeparator: \.isNewline).prefix(5)
        if sampleLines.count >= 2 {
            let tabCounts = sampleLines.map { $0.filter { $0 == "\t" }.count }
            if let first = tabCounts.first, first >= 1, tabCounts.allSatisfy({ $0 == first }) {
                return .tsv
            }
            let commaCounts = sampleLines.map { $0.filter { $0 == "," }.count }
            if let first = commaCounts.first, first >= 1, commaCounts.allSatisfy({ $0 == first }),
               !trimmed.contains(": ") {
                return .csv
            }
        }
        return .yaml
    }

    private nonisolated static func refineFormat(initial: DataDocumentFormat, text: String) -> DataDocumentFormat {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if initial == .yaml && (trimmed.hasPrefix("{") || trimmed.hasPrefix("[")) {
            return .json
        }
        if initial == .json && !trimmed.hasPrefix("{") && !trimmed.hasPrefix("[") && trimmed.contains(":") {
            return .yaml
        }
        return initial
    }

    nonisolated static func resourceData(named name: String, extension ext: String) -> Data? {
        let url = Bundle.module.url(forResource: name, withExtension: ext, subdirectory: "DataViewer")
            ?? Bundle.module.url(forResource: name, withExtension: ext)
        guard let url else { return nil }
        return try? Data(contentsOf: url)
    }
}
