@preconcurrency import AVFoundation
import CoreGraphics
import Foundation

struct MediaAssetSummary: @unchecked Sendable {
    let url: URL
    let duration: Double
    let naturalSize: CGSize?
    let hasVideo: Bool
    let hasAudio: Bool
    let fileSizeBytes: Int64?
    let thumbnail: CGImage?

    var formattedDuration: String {
        MediaTimeFormat.string(from: duration)
    }

    var formattedSize: String? {
        fileSizeBytes.map { ByteCountFormatter.string(fromByteCount: $0, countStyle: .file) }
    }

    var formattedResolution: String? {
        guard let naturalSize, naturalSize.width > 0, naturalSize.height > 0 else { return nil }
        return "\(Int(naturalSize.width.rounded()))×\(Int(naturalSize.height.rounded()))"
    }
}

enum MediaTimeFormat {
    static func string(from seconds: Double) -> String {
        guard seconds.isFinite, seconds >= 0 else { return "00:00.0" }
        let totalTenths = Int((seconds * 10).rounded())
        let tenths = totalTenths % 10
        let totalSeconds = totalTenths / 10
        let secs = totalSeconds % 60
        let mins = (totalSeconds / 60) % 60
        let hours = totalSeconds / 3_600
        if hours > 0 {
            return String(format: "%d:%02d:%02d.%d", hours, mins, secs, tenths)
        }
        return String(format: "%02d:%02d.%d", mins, secs, tenths)
    }
}

enum MediaActionService {
    private final class ExportHandle: @unchecked Sendable {
        private let session: AVAssetExportSession
        private let lock = NSLock()
        private var cancelled = false

        init(_ session: AVAssetExportSession) { self.session = session }

        func run(
            progressRange: ClosedRange<Double>,
            onProgress: (@Sendable (Double) -> Void)?
        ) async throws {
            let monitor = Task.detached(priority: .utility) { [session] in
                while !Task.isCancelled {
                    let fraction = Double(session.progress)
                    let mapped = progressRange.lowerBound + (progressRange.upperBound - progressRange.lowerBound) * min(max(fraction, 0), 1)
                    onProgress?(mapped)
                    try? await Task.sleep(for: .milliseconds(100))
                }
            }
            defer { monitor.cancel() }

            await withCheckedContinuation { continuation in
                lock.withLock {
                    if cancelled { continuation.resume(); return }
                    session.exportAsynchronously { continuation.resume() }
                }
            }
            try Task.checkCancellation()
            guard session.status == .completed else {
                throw FileActionError.mediaExportFailed(session.error?.localizedDescription ?? "Экспорт не завершён.")
            }
            onProgress?(progressRange.upperBound)
        }

        func cancel() {
            lock.withLock {
                cancelled = true
                session.cancelExport()
            }
        }
    }

    nonisolated static func inspect(url: URL) async -> MediaAssetSummary? {
        guard url.isFileURL else { return nil }
        let asset = AVURLAsset(url: url)
        do {
            let cmDuration = try await asset.load(.duration)
            let duration = cmDuration.seconds.isFinite ? max(0, cmDuration.seconds) : 0
            let videoTracks = try await asset.loadTracks(withMediaType: .video)
            let audioTracks = try await asset.loadTracks(withMediaType: .audio)
            let hasVideo = !videoTracks.isEmpty
            let hasAudio = !audioTracks.isEmpty
            guard hasVideo || hasAudio else { return nil }

            var displaySize: CGSize?
            if let videoTrack = videoTracks.first {
                let rawSize = try await videoTrack.load(.naturalSize)
                let transform = try await videoTrack.load(.preferredTransform)
                let transformed = rawSize.applying(transform)
                displaySize = CGSize(width: abs(transformed.width), height: abs(transformed.height))
            }

            let thumbnail: CGImage?
            if hasVideo {
                thumbnail = await generateThumbnail(for: asset)
            } else {
                thumbnail = nil
            }

            let fileSize = (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize).map(Int64.init)
            return MediaAssetSummary(
                url: url,
                duration: duration,
                naturalSize: displaySize,
                hasVideo: hasVideo,
                hasAudio: hasAudio,
                fileSizeBytes: fileSize,
                thumbnail: thumbnail
            )
        } catch {
            return nil
        }
    }

    nonisolated static func execute(
        kind: FileActionKind,
        urls: [URL],
        options: FileActionOptions,
        outputDirectory: URL? = nil,
        onProgress: (@Sendable (Double) -> Void)? = nil
    ) async throws -> [URL] {
        try FileActionService.validateInputURLs(urls)
        try validateMediaOptions(options.media)
        try Task.checkCancellation()

        var outputs: [URL] = []
        let total = Double(max(1, urls.count))
        do {
            for (index, source) in urls.enumerated() {
                try Task.checkCancellation()
                let destinationDirectory = try FileActionService.resolvedOutputDirectory(outputDirectory, fallback: source)
                let startFraction = Double(index) / total
                let endFraction = Double(index + 1) / total
                let range = startFraction...endFraction
                let output: URL
                if kind == .compressAudio || options.media.extractAudioOnly {
                    output = try await exportAudio(
                        source: source,
                        options: options.media,
                        suffix: kind == .compressAudio ? "сжато" : "аудио",
                        in: destinationDirectory,
                        progressRange: range,
                        onProgress: onProgress
                    )
                } else {
                    output = try await exportVideo(
                        source: source,
                        kind: kind,
                        options: options.media,
                        in: destinationDirectory,
                        progressRange: range,
                        onProgress: onProgress
                    )
                }
                outputs.append(output)
            }
            try Task.checkCancellation()
            onProgress?(1.0)
            return outputs
        } catch {
            for output in outputs {
                try? FileManager.default.removeItem(at: output)
            }
            throw error
        }
    }

    private static func validateMediaOptions(_ options: MediaActionOptions) throws {
        guard options.trimStart >= 0, options.trimStart.isFinite else {
            throw FileActionError.invalidOptions("Начало обрезки должно быть неотрицательным.")
        }
        if let end = options.trimEnd {
            guard end.isFinite, end > options.trimStart + 0.05 else {
                throw FileActionError.invalidOptions("Конец обрезки должен быть позже начала минимум на 0,05 сек.")
            }
        }
        guard (0.25...4.0).contains(options.playbackSpeed) else {
            throw FileActionError.invalidOptions("Скорость воспроизведения должна быть от 0.25× до 4×.")
        }
    }

    private static func resolvedTimeRange(duration: CMTime, options: MediaActionOptions) throws -> CMTimeRange {
        let totalSeconds = duration.seconds
        guard totalSeconds.isFinite, totalSeconds > 0 else {
            throw FileActionError.unsupportedMedia("Не удалось определить длительность медиафайла.")
        }
        let startSeconds = min(max(0, options.trimStart), max(0, totalSeconds - 0.05))
        let requestedEnd = options.trimEnd ?? totalSeconds
        let endSeconds = min(totalSeconds, max(startSeconds + 0.05, requestedEnd))
        guard endSeconds > startSeconds + 0.01 else {
            throw FileActionError.invalidOptions("Выбранный фрагмент слишком короткий.")
        }
        let timescale: CMTimeScale = 600
        let start = CMTime(seconds: startSeconds, preferredTimescale: timescale)
        let length = CMTime(seconds: endSeconds - startSeconds, preferredTimescale: timescale)
        return CMTimeRange(start: start, duration: length)
    }

    private static func exportVideo(
        source: URL,
        kind: FileActionKind,
        options: MediaActionOptions,
        in directory: URL,
        progressRange: ClosedRange<Double>,
        onProgress: (@Sendable (Double) -> Void)?
    ) async throws -> URL {
        let asset = AVURLAsset(url: source)
        let duration = try await asset.load(.duration)
        let videoTracks = try await asset.loadTracks(withMediaType: .video)
        guard let sourceVideo = videoTracks.first else {
            throw FileActionError.unsupportedMedia("В файле нет видеодорожки.")
        }
        let audioTracks = options.muteAudio ? [] : (try await asset.loadTracks(withMediaType: .audio))
        let timeRange = try resolvedTimeRange(duration: duration, options: options)

        let composition = AVMutableComposition()
        guard let compVideo = composition.addMutableTrack(
            withMediaType: .video,
            preferredTrackID: kCMPersistentTrackID_Invalid
        ) else {
            throw FileActionError.mediaExportFailed("Не удалось подготовить видеодорожку.")
        }
        try compVideo.insertTimeRange(timeRange, of: sourceVideo, at: .zero)

        let originalTransform = try await sourceVideo.load(.preferredTransform)
        let naturalSize = try await sourceVideo.load(.naturalSize)
        let extraRotation = options.normalizedRotationDegrees
        compVideo.preferredTransform = combinedTransform(
            original: originalTransform,
            naturalSize: naturalSize,
            additionalRotationDegrees: extraRotation
        )

        if let sourceAudio = audioTracks.first,
           let compAudio = composition.addMutableTrack(
               withMediaType: .audio,
               preferredTrackID: kCMPersistentTrackID_Invalid
           ) {
            try? compAudio.insertTimeRange(timeRange, of: sourceAudio, at: .zero)
        }

        let speedChanged = abs(options.playbackSpeed - 1.0) > 0.01
        if speedChanged {
            let fullRange = CMTimeRange(start: .zero, duration: composition.duration)
            let scaledDuration = CMTime(
                seconds: composition.duration.seconds / options.playbackSpeed,
                preferredTimescale: 600
            )
            composition.scaleTimeRange(fullRange, toDuration: scaledDuration)
        }

        let fileType: AVFileType = options.videoFormat == .mov ? .mov : .mp4
        let preset = try await selectVideoPreset(
            requested: options.videoPreset,
            requiresReencode: speedChanged || extraRotation != 0,
            asset: composition,
            fileType: fileType
        )
        guard let session = AVAssetExportSession(asset: composition, presetName: preset) else {
            throw FileActionError.mediaExportFailed("Системный кодек не поддерживает выбранный пресет.")
        }
        guard session.supportedFileTypes.contains(fileType) else {
            throw FileActionError.mediaExportFailed("Формат \(options.videoFormat.title) не поддерживается для этого пресета.")
        }

        let staging = FileActionService.temporaryURL(in: directory, pathExtension: options.videoFormat.fileExtension)
        defer { try? FileManager.default.removeItem(at: staging) }
        session.outputURL = staging
        session.outputFileType = fileType
        session.shouldOptimizeForNetworkUse = true

        let handle = ExportHandle(session)
        try await withTaskCancellationHandler {
            try Task.checkCancellation()
            try await handle.run(progressRange: progressRange, onProgress: onProgress)
        } onCancel: {
            handle.cancel()
        }

        let suffix = kind == .compressVideo ? "сжато" : "правка"
        return try FileActionService.moveStagingFile(
            staging,
            toUniqueOutputNamed: source.deletingPathExtension().lastPathComponent + "-\(suffix)",
            pathExtension: options.videoFormat.fileExtension,
            in: directory
        )
    }

    private static func exportAudio(
        source: URL,
        options: MediaActionOptions,
        suffix: String,
        in directory: URL,
        progressRange: ClosedRange<Double>,
        onProgress: (@Sendable (Double) -> Void)?
    ) async throws -> URL {
        let asset = AVURLAsset(url: source)
        let duration = try await asset.load(.duration)
        let audioTracks = try await asset.loadTracks(withMediaType: .audio)
        guard let sourceAudio = audioTracks.first else {
            throw FileActionError.unsupportedMedia("В файле нет аудиодорожки.")
        }
        let timeRange = try resolvedTimeRange(duration: duration, options: options)

        let composition = AVMutableComposition()
        guard let compAudio = composition.addMutableTrack(
            withMediaType: .audio,
            preferredTrackID: kCMPersistentTrackID_Invalid
        ) else {
            throw FileActionError.mediaExportFailed("Не удалось подготовить аудиодорожку.")
        }
        try compAudio.insertTimeRange(timeRange, of: sourceAudio, at: .zero)
        if abs(options.playbackSpeed - 1.0) > 0.01 {
            let fullRange = CMTimeRange(start: .zero, duration: composition.duration)
            let scaled = CMTime(
                seconds: composition.duration.seconds / options.playbackSpeed,
                preferredTimescale: 600
            )
            composition.scaleTimeRange(fullRange, toDuration: scaled)
        }

        let staging = FileActionService.temporaryURL(in: directory, pathExtension: "m4a")
        defer { try? FileManager.default.removeItem(at: staging) }

        do {
            try await MediaAudioTranscoder.transcodeToAAC(
                composition: composition,
                outputURL: staging,
                bitrate: options.audioBitrate.rawValue,
                progressRange: progressRange,
                onProgress: onProgress
            )
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            try? FileManager.default.removeItem(at: staging)
            guard let session = AVAssetExportSession(asset: composition, presetName: AVAssetExportPresetAppleM4A) else {
                throw FileActionError.mediaExportFailed(error.localizedDescription)
            }
            session.outputURL = staging
            session.outputFileType = .m4a
            let handle = ExportHandle(session)
            try await withTaskCancellationHandler {
                try Task.checkCancellation()
                try await handle.run(progressRange: progressRange, onProgress: onProgress)
            } onCancel: {
                handle.cancel()
            }
        }

        return try FileActionService.moveStagingFile(
            staging,
            toUniqueOutputNamed: source.deletingPathExtension().lastPathComponent + "-\(suffix)",
            pathExtension: "m4a",
            in: directory
        )
    }

    private static func selectVideoPreset(
        requested: VideoCompressionPreset,
        requiresReencode: Bool,
        asset: AVAsset,
        fileType: AVFileType
    ) async throws -> String {
        let candidates: [String]
        switch requested {
        case .passthrough:
            candidates = requiresReencode
                ? [AVAssetExportPresetHEVCHighestQuality, AVAssetExportPresetHighestQuality]
                : [AVAssetExportPresetPassthrough, AVAssetExportPresetHighestQuality]
        case .hevcHigh:
            candidates = [AVAssetExportPresetHEVCHighestQuality, AVAssetExportPresetHighestQuality]
        case .hd1080:
            candidates = [AVAssetExportPreset1920x1080, AVAssetExportPresetMediumQuality, AVAssetExportPresetHighestQuality]
        case .hd720:
            candidates = [AVAssetExportPreset1280x720, AVAssetExportPresetMediumQuality, AVAssetExportPresetHighestQuality]
        case .compact480:
            candidates = [AVAssetExportPreset640x480, AVAssetExportPresetLowQuality, AVAssetExportPresetMediumQuality]
        }
        for preset in candidates {
            if await AVAssetExportSession.compatibility(ofExportPreset: preset, with: asset, outputFileType: fileType) {
                return preset
            }
        }
        for fallback in [AVAssetExportPresetHighestQuality, AVAssetExportPresetMediumQuality] {
            if await AVAssetExportSession.compatibility(ofExportPreset: fallback, with: asset, outputFileType: fileType) {
                return fallback
            }
        }
        throw FileActionError.mediaExportFailed("Нет совместимых пресетов экспорта для этого видео.")
    }

    private static func combinedTransform(
        original: CGAffineTransform,
        naturalSize: CGSize,
        additionalRotationDegrees: Int
    ) -> CGAffineTransform {
        guard additionalRotationDegrees != 0 else { return original }
        let radians = CGFloat(additionalRotationDegrees) * .pi / 180
        let rotated = original.concatenating(CGAffineTransform(rotationAngle: radians))
        let transformedRect = CGRect(origin: .zero, size: naturalSize).applying(rotated)
        return rotated.concatenating(CGAffineTransform(
            translationX: -transformedRect.minX,
            y: -transformedRect.minY
        ))
    }

    private static func generateThumbnail(for asset: AVAsset) async -> CGImage? {
        let generator = AVAssetImageGenerator(asset: asset)
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = CGSize(width: 480, height: 300)
        return try? await generator.image(at: .zero).image
    }
}
