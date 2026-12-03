import AppKit
import Combine

@MainActor
final class FileActionStore: ObservableObject {
    @Published private(set) var inputURLs: [URL]
    @Published var kind: FileActionKind {
        didSet {
            invalidatePreview()
            scheduleAuxiliaryWork()
        }
    }
    @Published var options = FileActionOptions() {
        didSet {
            invalidatePreview()
            if oldValue.imageEdit != options.imageEdit {
                scheduleImagePreview()
            }
        }
    }
    @Published var outputDirectory: URL?
    @Published private(set) var isRunning = false
    @Published private(set) var progress: Double?
    @Published private(set) var errorMessage: String?
    @Published private(set) var outputURLs: [URL] = []
    @Published private(set) var outputEntries: [FileActionOutputEntry] = []
    @Published private(set) var renamePlan: [FileRenameEntry] = []
    @Published private(set) var mediaSummary: MediaAssetSummary?
    @Published private(set) var imagePreview: NSImage?
    @Published private(set) var imagePreviewSize: CGSize?
    weak var window: NSWindow?

    private var accessedFiles: [SecurityScopedResource]
    private var destinationAccess: SecurityScopedResource?
    private var worker: Task<Outcome, Error>?
    private var inspectionTask: Task<Void, Never>?
    private var previewTask: Task<Void, Never>?
    private let onCompleted: ([URL], [URL], Bool) -> Void

    private enum Outcome: Sendable {
        case preview([FileRenameEntry])
        case files([URL], renamed: Bool)
    }

    init(
        urls: [URL],
        initialKind: FileActionKind? = nil,
        onCompleted: @escaping ([URL], [URL], Bool) -> Void = { _, _, _ in }
    ) {
        var seen = Set<String>()
        let inputs = urls.filter { $0.isFileURL && seen.insert($0.standardizedFileURL.path).inserted }
        inputURLs = inputs
        accessedFiles = inputs.map(SecurityScopedResource.init)
        self.onCompleted = onCompleted
        let resolvedKind = initialKind ?? FileActionKind.defaultKind(for: inputs)
        kind = resolvedKind
        if resolvedKind == .quickEditVideo {
            options.media.videoPreset = .hevcHigh
        }
        scheduleAuxiliaryWork()
    }

    var availableKinds: [FileActionKind] {
        FileActionKind.relevant(for: inputURLs)
    }

    var selectionSummary: String {
        if inputURLs.count == 1, let first = inputURLs.first {
            return first.lastPathComponent
        }
        return "Файлов: \(inputURLs.count)"
    }

    var primaryActionTitle: String {
        switch kind {
        case .imagesToPDF: "Создать PDF"
        case .compressVideo: options.media.extractAudioOnly ? "Извлечь аудио" : "Сжать видео"
        case .quickEditVideo: options.media.extractAudioOnly ? "Извлечь аудио" : "Сохранить видео"
        case .compressAudio: "Сохранить аудио"
        case .quickEditImage: "Сохранить копии"
        default: "Создать копии"
        }
    }

    func run() {
        guard !isRunning, kind != .rename else { return }
        let kind = kind, urls = inputURLs, options = options, directory = outputDirectory
        if kind.isMediaOperation {
            let progressSink: @Sendable (Double) -> Void = { [weak self] fraction in
                Task { @MainActor [weak self] in
                    guard let self, self.isRunning else { return }
                    self.progress = fraction
                }
            }
            start {
                let results = try await MediaActionService.execute(
                    kind: kind,
                    urls: urls,
                    options: options,
                    outputDirectory: directory,
                    onProgress: progressSink
                )
                return .files(results, renamed: false)
            }
        } else {
            start {
                .files(try FileActionService.execute(kind: kind, urls: urls, options: options,
                                                      outputDirectory: directory), renamed: false)
            }
        }
    }

    func previewRename() {
        guard !isRunning, kind == .rename else { return }
        let urls = inputURLs, options = options
        start { .preview(try FileActionService.renamePreview(urls: urls, options: options)) }
    }

    func applyRename() {
        guard !isRunning, kind == .rename, !renamePlan.isEmpty else { return }
        let plan = renamePlan
        start { .files(try FileActionService.applyRename(plan), renamed: true) }
    }

    func cancel() {
        worker?.cancel()
        inspectionTask?.cancel()
        previewTask?.cancel()
    }

    func waitForCompletion() async { _ = try? await worker?.value }

    func resetImageEdit() {
        let format = options.imageEdit.outputFormat
        options.imageEdit = ImageQuickEditOptions(outputFormat: format)
    }

    func resetMediaTrim() {
        options.media.trimStart = 0
        options.media.trimEnd = nil
    }

    func chooseOutputDirectory() {
        guard !isRunning else { return }
        let picker = NSOpenPanel()
        picker.canChooseFiles = false
        picker.canChooseDirectories = true
        picker.allowsMultipleSelection = false
        picker.canCreateDirectories = true
        picker.prompt = "Выбрать папку"
        let completion: (NSApplication.ModalResponse) -> Void = { [weak self] response in
            guard let self, response == .OK, let url = picker.url else { return }
            self.destinationAccess = SecurityScopedResource(url: url)
            self.outputDirectory = url
        }
        if let window { picker.beginSheetModal(for: window, completionHandler: completion) }
        else { picker.begin(completionHandler: completion) }
    }

    private func invalidatePreview() {
        renamePlan = []
        errorMessage = nil
    }

    private func scheduleAuxiliaryWork() {
        if kind.isMediaOperation {
            scheduleMediaInspection()
        }
        if kind == .quickEditImage {
            scheduleImagePreview()
        }
    }

    private func scheduleMediaInspection() {
        guard let first = inputURLs.first, mediaSummary?.url != first else { return }
        let category = MediaFileCategory.classify(first)
        guard category == .video || category == .audio else { return }
        inspectionTask?.cancel()
        inspectionTask = Task { [weak self] in
            let summary = await MediaActionService.inspect(url: first)
            guard !Task.isCancelled, let self else { return }
            self.mediaSummary = summary
            if let duration = summary?.duration, duration > 0 {
                if let end = self.options.media.trimEnd, end > duration {
                    self.options.media.trimEnd = duration
                }
            }
        }
    }

    private func scheduleImagePreview() {
        guard kind == .quickEditImage, let first = inputURLs.first,
              MediaFileCategory.classify(first) == .image else { return }
        let edit = options.imageEdit
        previewTask?.cancel()
        previewTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(45))
            guard !Task.isCancelled else { return }
            let rendered = await Task.detached(priority: .userInitiated) {
                ImageQuickEditService.renderPreview(from: first, edit: edit, maxDimension: 520)
            }.value
            guard !Task.isCancelled, let self, let cgImage = rendered else { return }
            self.imagePreviewSize = CGSize(width: cgImage.width, height: cgImage.height)
            self.imagePreview = NSImage(cgImage: cgImage, size: NSSize(width: cgImage.width, height: cgImage.height))
        }
    }

    private func start(_ operation: @escaping @Sendable () async throws -> Outcome) {
        guard !isRunning else { return }
        isRunning = true
        progress = kind.isMediaOperation ? 0 : nil
        errorMessage = nil
        outputURLs = []
        outputEntries = []
        let originals = inputURLs
        let task = Task.detached(priority: .userInitiated, operation: operation)
        worker = task
        Task {
            defer { isRunning = false; progress = nil; worker = nil }
            do {
                switch try await task.value {
                case .preview(let entries):
                    renamePlan = entries
                case .files(let urls, let renamed):
                    outputURLs = urls
                    outputEntries = FileActionOutputEntry.build(sources: originals, outputs: urls)
                    renamePlan = []
                    onCompleted(originals, urls, renamed)
                    if renamed {
                        accessedFiles = urls.map(SecurityScopedResource.init)
                        inputURLs = urls
                    }
                }
            } catch is CancellationError {
                errorMessage = "Операция отменена."
            } catch {
                errorMessage = error.localizedDescription
            }
        }
    }
}
