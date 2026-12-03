import Foundation

enum MediaFileCategory: Equatable, Sendable {
    case image
    case video
    case audio
    case other

    static let imageExtensions = Set(["jpg", "jpeg", "png", "tif", "tiff", "heic", "heif", "gif", "bmp", "webp"])
    static let videoExtensions = Set(["mp4", "m4v", "mov", "avi", "mkv", "webm"])
    static let audioExtensions = Set(["m4a", "mp3", "wav", "aif", "aiff", "caf", "aac", "flac"])

    static func classify(_ url: URL) -> MediaFileCategory {
        let ext = url.pathExtension.lowercased()
        if imageExtensions.contains(ext) { return .image }
        if videoExtensions.contains(ext) { return .video }
        if audioExtensions.contains(ext) { return .audio }
        return .other
    }
}

enum FileActionKind: String, CaseIterable, Identifiable, Sendable {
    case compressImage
    case quickEditImage
    case resizeImage
    case convertPNG
    case convertJPEG
    case imagesToPDF
    case compressVideo
    case quickEditVideo
    case compressAudio
    case rename

    var id: Self { self }

    var title: String {
        switch self {
        case .compressImage: "Сжать изображение"
        case .quickEditImage: "Править изображение"
        case .resizeImage: "Изменить размер"
        case .convertPNG: "Конвертировать в PNG"
        case .convertJPEG: "Конвертировать в JPEG"
        case .imagesToPDF: "Изображения в PDF"
        case .compressVideo: "Сжать видео"
        case .quickEditVideo: "Править видео"
        case .compressAudio: "Сжать / обрезать аудио"
        case .rename: "Переименовать"
        }
    }

    var systemImage: String {
        switch self {
        case .compressImage: "arrow.down.right.and.arrow.up.left"
        case .quickEditImage: "slider.horizontal.3"
        case .resizeImage: "arrow.up.left.and.arrow.down.right"
        case .convertPNG, .convertJPEG: "photo"
        case .imagesToPDF: "doc.richtext"
        case .compressVideo: "film"
        case .quickEditVideo: "scissors"
        case .compressAudio: "waveform"
        case .rename: "textformat"
        }
    }

    var isMediaOperation: Bool {
        switch self {
        case .compressVideo, .quickEditVideo, .compressAudio: true
        default: false
        }
    }

    static func relevant(for urls: [URL]) -> [FileActionKind] {
        guard !urls.isEmpty else { return allCases }
        let categories = Set(urls.map(MediaFileCategory.classify))
        if categories == [.video] {
            return [.compressVideo, .quickEditVideo, .compressAudio, .rename]
        }
        if categories == [.audio] {
            return [.compressAudio, .rename]
        }
        if categories == [.image] {
            return [.compressImage, .quickEditImage, .resizeImage, .convertPNG, .convertJPEG, .imagesToPDF, .rename]
        }
        if categories.isSubset(of: [.video, .audio]) {
            return [.compressAudio, .rename]
        }
        return allCases
    }

    static func defaultKind(for urls: [URL]) -> FileActionKind {
        guard !urls.isEmpty else { return .resizeImage }
        let categories = Set(urls.map(MediaFileCategory.classify))
        if categories == [.video] { return .compressVideo }
        if categories == [.audio] { return .compressAudio }
        if categories == [.image] { return .compressImage }
        if categories.isSubset(of: [.video, .audio]) { return .compressAudio }
        return .rename
    }
}

enum VideoCompressionPreset: String, CaseIterable, Identifiable, Sendable {
    case hevcHigh
    case hd1080
    case hd720
    case compact480
    case passthrough

    var id: Self { self }

    var title: String {
        switch self {
        case .hevcHigh: "HEVC (H.265)"
        case .hd1080: "1080p"
        case .hd720: "720p"
        case .compact480: "Компактное"
        case .passthrough: "Без пересжатия"
        }
    }

    var subtitle: String {
        switch self {
        case .hevcHigh: "Высокое качество, ~2× меньше размер"
        case .hd1080: "Full HD · баланс качества и веса"
        case .hd720: "HD · быстро и заметно легче"
        case .compact480: "Минимальный размер для мессенджеров"
        case .passthrough: "Быстрая обрезка без потери качества"
        }
    }
}

enum VideoOutputFormat: String, CaseIterable, Identifiable, Sendable {
    case mp4
    case mov

    var id: Self { self }
    var title: String { rawValue.uppercased() }
    var fileExtension: String { rawValue }
}

enum AudioBitratePreset: Int, CaseIterable, Identifiable, Sendable {
    case kbps64 = 64_000
    case kbps128 = 128_000
    case kbps192 = 192_000

    var id: Self { self }

    var title: String {
        switch self {
        case .kbps64: "64 кбит/с (голос)"
        case .kbps128: "128 кбит/с (баланс)"
        case .kbps192: "192 кбит/с (высокое)"
        }
    }

    var shortTitle: String {
        switch self {
        case .kbps64: "64k"
        case .kbps128: "128k"
        case .kbps192: "192k"
        }
    }
}

enum ImageCropAspect: String, CaseIterable, Identifiable, Sendable {
    case original
    case square
    case landscape16x9
    case classic4x3
    case portrait9x16

    var id: Self { self }

    var title: String {
        switch self {
        case .original: "Оригинал"
        case .square: "1:1"
        case .landscape16x9: "16:9"
        case .classic4x3: "4:3"
        case .portrait9x16: "9:16"
        }
    }

    var ratio: Double? {
        switch self {
        case .original: nil
        case .square: 1.0
        case .landscape16x9: 16.0 / 9.0
        case .classic4x3: 4.0 / 3.0
        case .portrait9x16: 9.0 / 16.0
        }
    }
}

enum ImageQuickEditFormat: String, CaseIterable, Identifiable, Sendable {
    case jpeg
    case png
    case heic

    var id: Self { self }

    var title: String {
        switch self {
        case .jpeg: "JPEG"
        case .png: "PNG"
        case .heic: "HEIC"
        }
    }

    var fileExtension: String {
        switch self {
        case .jpeg: "jpg"
        case .png: "png"
        case .heic: "heic"
        }
    }

    var utTypeIdentifier: String {
        switch self {
        case .jpeg: "public.jpeg"
        case .png: "public.png"
        case .heic: "public.heic"
        }
    }
}

struct ImageQuickEditOptions: Equatable, Sendable {
    var rotationSteps: Int = 0
    var flipHorizontal: Bool = false
    var flipVertical: Bool = false
    var cropAspect: ImageCropAspect = .original
    var brightness: Double = 0
    var contrast: Double = 1
    var saturation: Double = 1
    var grayscale: Bool = false
    var outputFormat: ImageQuickEditFormat = .jpeg

    var normalizedRotationSteps: Int {
        ((rotationSteps % 4) + 4) % 4
    }

    var isDefault: Bool {
        normalizedRotationSteps == 0
            && !flipHorizontal
            && !flipVertical
            && cropAspect == .original
            && abs(brightness) < 0.001
            && abs(contrast - 1) < 0.001
            && abs(saturation - 1) < 0.001
            && !grayscale
    }
}

struct MediaActionOptions: Equatable, Sendable {
    var videoPreset: VideoCompressionPreset = .hd720
    var videoFormat: VideoOutputFormat = .mp4
    var audioBitrate: AudioBitratePreset = .kbps128
    var muteAudio: Bool = false
    var extractAudioOnly: Bool = false
    var trimStart: Double = 0
    var trimEnd: Double? = nil
    var rotationDegrees: Int = 0
    var playbackSpeed: Double = 1.0

    var normalizedRotationDegrees: Int {
        (((rotationDegrees / 90) % 4) + 4) % 4 * 90
    }
}

struct FileActionOptions: Equatable, Sendable {
    var maxDimension: Int = 1_920
    var jpegQuality: Double = 0.75
    var renamePrefix: String = "Файл"
    var startNumber: Int = 1
    var media = MediaActionOptions()
    var imageEdit = ImageQuickEditOptions()
}

struct FileActionOutputEntry: Identifiable, Equatable, Sendable {
    let source: URL?
    let output: URL
    let sourceBytes: Int64?
    let outputBytes: Int64?

    var id: String { output.path }

    var sizeSummary: String? {
        guard let outputBytes else { return nil }
        let after = ByteCountFormatter.string(fromByteCount: outputBytes, countStyle: .file)
        guard let sourceBytes, sourceBytes > 0 else { return after }
        let before = ByteCountFormatter.string(fromByteCount: sourceBytes, countStyle: .file)
        let delta = Double(outputBytes - sourceBytes) / Double(sourceBytes) * 100
        let rounded = Int(delta.rounded())
        if rounded == 0 {
            return "\(before) → \(after)"
        }
        let sign = rounded > 0 ? "+" : "−"
        return "\(before) → \(after) (\(sign)\(abs(rounded))%)"
    }

    var savedBytes: Bool {
        guard let sourceBytes, let outputBytes else { return false }
        return outputBytes < sourceBytes
    }

    static func build(sources: [URL], outputs: [URL]) -> [FileActionOutputEntry] {
        outputs.enumerated().map { index, output in
            let source = sources.count == outputs.count ? sources[index] : (sources.count == 1 ? sources[0] : nil)
            return FileActionOutputEntry(
                source: source,
                output: output,
                sourceBytes: source.flatMap(fileSize(at:)),
                outputBytes: fileSize(at: output)
            )
        }
    }

    private static func fileSize(at url: URL) -> Int64? {
        guard let values = try? url.resourceValues(forKeys: [.fileSizeKey]),
              let size = values.fileSize else { return nil }
        return Int64(size)
    }
}

struct FileRenameEntry: Identifiable, Sendable {
    let source: URL
    let destination: URL
    let sourceIdentity: FileIdentity?

    var id: String { source.path }

    init(source: URL, destination: URL) {
        self.source = source
        self.destination = destination
        sourceIdentity = nil
    }

    init(source: URL, destination: URL, sourceIdentity: FileIdentity) {
        self.source = source
        self.destination = destination
        self.sourceIdentity = sourceIdentity
    }
}

struct FileIdentity: Sendable, Equatable {
    let device: UInt64
    let inode: UInt64
    let size: Int64
    let modificationSeconds: Int64
    let modificationNanoseconds: Int64
}

enum FileActionError: LocalizedError, Sendable, Equatable {
    case noFiles
    case tooManyFiles
    case localRegularFileRequired
    case unsupportedImage
    case imageTooLarge
    case unsupportedMedia(String)
    case mediaExportFailed(String)
    case invalidOptions(String)
    case invalidOutputDirectory
    case cannotCreateOutput
    case invalidRenamePrefix
    case renameCollision
    case staleRenameSource
    case renameRollbackFailed([URL])

    var errorDescription: String? {
        switch self {
        case .noFiles: return "Выберите хотя бы один файл."
        case .tooManyFiles: return "За один раз можно обработать не более 20 файлов."
        case .localRegularFileRequired: return "Нужен локальный обычный файл; папки и символические ссылки не поддерживаются."
        case .unsupportedImage: return "Не удалось прочитать изображение."
        case .imageTooLarge: return "Изображение слишком большое для безопасной обработки."
        case let .unsupportedMedia(reason): return reason
        case let .mediaExportFailed(reason): return "Не удалось обработать медиафайл: \(reason)"
        case let .invalidOptions(reason): return reason
        case .invalidOutputDirectory: return "Папка для результата недоступна."
        case .cannotCreateOutput: return "Не удалось безопасно создать файл результата."
        case .invalidRenamePrefix: return "Префикс имени не должен быть пустым и не может содержать «/» или «..»."
        case .renameCollision: return "Новое имя уже занято или конфликтует с другим файлом."
        case .staleRenameSource: return "Файл изменился после предпросмотра. Обновите список имён."
        case let .renameRollbackFailed(destinations):
            let names = destinations.map(\.lastPathComponent).joined(separator: ", ")
            return "Переименование остановлено; не удалось вернуть: \(names)."
        }
    }
}
