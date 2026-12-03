import Darwin
import Foundation

enum DocxViewerError: LocalizedError, Sendable, Equatable {
    case unsupportedFile
    case tooLarge
    case unreadable
    case invalidArchive
    case missingViewerResources

    var errorDescription: String? {
        switch self {
        case .unsupportedFile: "Поддерживаются только локальные файлы DOCX (без папок и символических ссылок)."
        case .tooLarge: "Документ слишком большой для безопасного просмотра (максимум 64 МБ)."
        case .unreadable: "Не удалось прочитать файл DOCX."
        case .invalidArchive: "Файл повреждён или не является корректным документом DOCX."
        case .missingViewerResources: "Не найдены встроенные ресурсы просмотра DOCX."
        }
    }
}

enum DocxDocumentLoader {
    static let maximumBytes = 64 * 1_024 * 1_024

    nonisolated static func supports(url: URL) -> Bool {
        url.isFileURL && url.pathExtension.lowercased() == "docx"
    }

    nonisolated static func loadValidatedData(from url: URL) throws -> Data {
        guard supports(url: url) else { throw DocxViewerError.unsupportedFile }
        let descriptor = open(url.path, O_RDONLY | O_NOFOLLOW | O_NONBLOCK)
        guard descriptor >= 0 else { throw DocxViewerError.unreadable }
        let handle = FileHandle(fileDescriptor: descriptor, closeOnDealloc: true)
        defer { try? handle.close() }

        var info = stat()
        guard fstat(descriptor, &info) == 0, (info.st_mode & S_IFMT) == S_IFREG else {
            throw DocxViewerError.unsupportedFile
        }
        guard info.st_size > 0 else { throw DocxViewerError.invalidArchive }
        guard info.st_size <= maximumBytes else { throw DocxViewerError.tooLarge }

        let data = (try? handle.read(upToCount: maximumBytes + 1)) ?? Data()
        guard data.count <= maximumBytes else { throw DocxViewerError.tooLarge }
        guard data.count >= 4, data[0] == 0x50, data[1] == 0x4B else {
            throw DocxViewerError.invalidArchive
        }
        do {
            try FileConversionDocument.validateOfficeArchive(data)
        } catch {
            throw DocxViewerError.invalidArchive
        }
        return data
    }

    nonisolated static func resourceData(named name: String, extension ext: String) -> Data? {
        let url = Bundle.module.url(forResource: name, withExtension: ext, subdirectory: "DocxViewer")
            ?? Bundle.module.url(forResource: name, withExtension: ext)
        guard let url else { return nil }
        return try? Data(contentsOf: url)
    }
}
