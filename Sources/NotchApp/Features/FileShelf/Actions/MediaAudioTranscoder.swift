@preconcurrency import AVFoundation
import Foundation

enum MediaAudioTranscoder {
    nonisolated static func transcodeToAAC(
        composition: AVMutableComposition,
        outputURL: URL,
        bitrate: Int,
        progressRange: ClosedRange<Double>,
        onProgress: (@Sendable (Double) -> Void)?
    ) async throws {
        guard let audioTrack = try await composition.loadTracks(withMediaType: .audio).first else {
            throw FileActionError.unsupportedMedia("В файле нет аудиодорожки.")
        }
        let totalDuration = max(0.01, composition.duration.seconds)
        let reader = try AVAssetReader(asset: composition)
        let readerSettings: [String: Any] = [
            AVFormatIDKey: kAudioFormatLinearPCM,
            AVLinearPCMBitDepthKey: 16,
            AVLinearPCMIsFloatKey: false,
            AVLinearPCMIsBigEndianKey: false,
            AVLinearPCMIsNonInterleaved: false
        ]
        let readerOutput = AVAssetReaderTrackOutput(track: audioTrack, outputSettings: readerSettings)
        readerOutput.alwaysCopiesSampleData = false
        guard reader.canAdd(readerOutput) else {
            throw FileActionError.mediaExportFailed("Не удалось прочитать аудиодорожку.")
        }
        reader.add(readerOutput)

        let writer = try AVAssetWriter(outputURL: outputURL, fileType: .m4a)
        let writerSettings: [String: Any] = [
            AVFormatIDKey: kAudioFormatMPEG4AAC,
            AVSampleRateKey: 44_100,
            AVNumberOfChannelsKey: 2,
            AVEncoderBitRateKey: bitrate
        ]
        let writerInput = AVAssetWriterInput(mediaType: .audio, outputSettings: writerSettings)
        writerInput.expectsMediaDataInRealTime = false
        guard writer.canAdd(writerInput) else {
            throw FileActionError.mediaExportFailed("Не удалось настроить AAC-кодировщик.")
        }
        writer.add(writerInput)

        guard reader.startReading(), writer.startWriting() else {
            throw FileActionError.mediaExportFailed(
                writer.error?.localizedDescription ?? reader.error?.localizedDescription ?? "Сбой запуска кодирования."
            )
        }
        writer.startSession(atSourceTime: .zero)

        while true {
            if Task.isCancelled {
                reader.cancelReading()
                writer.cancelWriting()
                throw CancellationError()
            }
            if !writerInput.isReadyForMoreMediaData {
                try await Task.sleep(for: .milliseconds(5))
                continue
            }
            guard let sampleBuffer = readerOutput.copyNextSampleBuffer() else {
                writerInput.markAsFinished()
                break
            }
            let pts = CMSampleBufferGetPresentationTimeStamp(sampleBuffer).seconds
            if pts.isFinite {
                let fraction = min(max(pts / totalDuration, 0), 1)
                let mapped = progressRange.lowerBound + (progressRange.upperBound - progressRange.lowerBound) * fraction
                onProgress?(mapped)
            }
            if !writerInput.append(sampleBuffer) {
                reader.cancelReading()
                writer.cancelWriting()
                throw FileActionError.mediaExportFailed(writer.error?.localizedDescription ?? "Ошибка записи аудио.")
            }
        }

        await writer.finishWriting()
        try Task.checkCancellation()
        guard writer.status == .completed else {
            throw FileActionError.mediaExportFailed(writer.error?.localizedDescription ?? "Кодирование аудио не завершено.")
        }
        onProgress?(progressRange.upperBound)
    }
}
