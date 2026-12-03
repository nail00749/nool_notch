@preconcurrency import AVFoundation
import CoreGraphics
import CoreVideo
import Foundation
import ImageIO
import XCTest
@testable import NotchApp

final class MediaActionServiceTests: XCTestCase {
    func testDefaultKindAndRelevantOperationsMatchFileCategory() {
        let video = URL(fileURLWithPath: "/tmp/clip.mp4")
        let audio = URL(fileURLWithPath: "/tmp/voice.wav")
        let image = URL(fileURLWithPath: "/tmp/photo.png")
        let doc = URL(fileURLWithPath: "/tmp/notes.txt")

        XCTAssertEqual(FileActionKind.defaultKind(for: [video]), .compressVideo)
        XCTAssertEqual(FileActionKind.defaultKind(for: [audio]), .compressAudio)
        XCTAssertEqual(FileActionKind.defaultKind(for: [image]), .compressImage)
        XCTAssertEqual(FileActionKind.defaultKind(for: [doc]), .rename)
        XCTAssertEqual(FileActionKind.defaultKind(for: [video, audio]), .compressAudio)

        XCTAssertTrue(FileActionKind.relevant(for: [video]).contains(.quickEditVideo))
        XCTAssertTrue(FileActionKind.relevant(for: [image]).contains(.quickEditImage))
        XCTAssertFalse(FileActionKind.relevant(for: [audio]).contains(.compressVideo))
    }

    func testImageQuickEditRotatesCropsFiltersAndPreservesOriginal() throws {
        let dir = try makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: dir) }

        let source = dir.appendingPathComponent("landscape.png")
        let original = try makePNG(width: 80, height: 40)
        try original.write(to: source)

        var options = FileActionOptions(maxDimension: 120, jpegQuality: 0.7)
        options.imageEdit = ImageQuickEditOptions(
            rotationSteps: 1,
            flipHorizontal: true,
            flipVertical: false,
            cropAspect: .square,
            brightness: 0.1,
            contrast: 1.2,
            saturation: 0.8,
            grayscale: true,
            outputFormat: .jpeg
        )

        let preview = ImageQuickEditService.renderPreview(from: source, edit: options.imageEdit, maxDimension: 120)
        XCTAssertEqual(preview?.width, 40)
        XCTAssertEqual(preview?.height, 40)

        let outputs = try FileActionService.execute(
            kind: .quickEditImage,
            urls: [source],
            options: options,
            outputDirectory: dir
        )

        XCTAssertEqual(outputs.count, 1)
        XCTAssertEqual(outputs[0].pathExtension, "jpg")
        XCTAssertEqual(try Data(contentsOf: source), original)

        let imageSource = try XCTUnwrap(CGImageSourceCreateWithURL(outputs[0] as CFURL, nil))
        let props = try XCTUnwrap(CGImageSourceCopyPropertiesAtIndex(imageSource, 0, nil) as? [CFString: Any])
        XCTAssertEqual((props[kCGImagePropertyPixelWidth] as? NSNumber)?.intValue, 40)
        XCTAssertEqual((props[kCGImagePropertyPixelHeight] as? NSNumber)?.intValue, 40)

        // Second run with HEIC never overwrites and respects format
        options.imageEdit.outputFormat = .heic
        let heicOutputs = try FileActionService.execute(
            kind: .quickEditImage,
            urls: [source],
            options: options,
            outputDirectory: dir
        )
        XCTAssertEqual(heicOutputs[0].pathExtension, "heic")
    }

    func testAudioCompressionAndTrimProducesCompactM4A() async throws {
        let dir = try makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: dir) }

        let source = dir.appendingPathComponent("tone.wav")
        try makeSineWAV(at: source, durationSeconds: 2.0)

        let summary = await MediaActionService.inspect(url: source)
        XCTAssertNotNil(summary)
        XCTAssertEqual(summary?.hasVideo, false)
        XCTAssertEqual(summary?.hasAudio, true)
        XCTAssertEqual(summary?.duration ?? 0, 2.0, accuracy: 0.15)

        var options = FileActionOptions()
        options.media.audioBitrate = .kbps64
        options.media.trimStart = 0.5
        options.media.trimEnd = 1.3

        let outputs = try await MediaActionService.execute(
            kind: .compressAudio,
            urls: [source],
            options: options,
            outputDirectory: dir
        )

        XCTAssertEqual(outputs.count, 1)
        XCTAssertEqual(outputs[0].pathExtension, "m4a")

        let outSummary = await MediaActionService.inspect(url: outputs[0])
        XCTAssertEqual(outSummary?.hasAudio, true)
        XCTAssertEqual(outSummary?.duration ?? 0, 0.8, accuracy: 0.2)

        let entries = FileActionOutputEntry.build(sources: [source], outputs: outputs)
        XCTAssertEqual(entries.count, 1)
        XCTAssertTrue(entries[0].savedBytes)
        XCTAssertTrue(entries[0].sizeSummary?.contains("−") == true)
    }

    func testVideoCompressionAndQuickEditTrimRotateAndSpeed() async throws {
        let dir = try makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: dir) }

        let source = dir.appendingPathComponent("sample.mov")
        try await makeTestVideo(at: source, width: 160, height: 120, frames: 18, fps: 10)

        let inspected = await MediaActionService.inspect(url: source)
        XCTAssertEqual(inspected?.hasVideo, true)
        XCTAssertEqual(inspected?.duration ?? 0, 1.8, accuracy: 0.25)
        XCTAssertNotNil(inspected?.thumbnail)

        // 1. Compress video
        var compressOptions = FileActionOptions()
        compressOptions.media.videoPreset = .compact480
        compressOptions.media.videoFormat = .mp4

        let compressed = try await MediaActionService.execute(
            kind: .compressVideo,
            urls: [source],
            options: compressOptions,
            outputDirectory: dir
        )
        XCTAssertEqual(compressed.count, 1)
        XCTAssertEqual(compressed[0].pathExtension, "mp4")

        // 2. Quick edit: trim 0.2...1.4 (1.2s) + 2x speed (~0.6s) + 90deg rotation + mute
        var editOptions = FileActionOptions()
        editOptions.media.videoPreset = .hd720
        editOptions.media.videoFormat = .mp4
        editOptions.media.trimStart = 0.2
        editOptions.media.trimEnd = 1.4
        editOptions.media.playbackSpeed = 2.0
        editOptions.media.rotationDegrees = 90
        editOptions.media.muteAudio = true

        let edited = try await MediaActionService.execute(
            kind: .quickEditVideo,
            urls: [source],
            options: editOptions,
            outputDirectory: dir
        )
        XCTAssertEqual(edited.count, 1)
        let editedSummary = await MediaActionService.inspect(url: edited[0])
        XCTAssertEqual(editedSummary?.hasVideo, true)
        XCTAssertEqual(editedSummary?.hasAudio, false)
        XCTAssertEqual(editedSummary?.duration ?? 0, 0.6, accuracy: 0.25)
        if let size = editedSummary?.naturalSize {
            XCTAssertGreaterThan(size.height, size.width, "90° rotation must swap landscape 160×120 into portrait")
        } else {
            XCTFail("Expected naturalSize on edited video")
        }
    }

    // MARK: - Fixtures

    private func makeTempDirectory() throws -> URL {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("MediaActionTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    private func makePNG(width: Int, height: Int) throws -> Data {
        let context = try XCTUnwrap(CGContext(
            data: nil,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ))
        context.setFillColor(CGColor(red: 0.2, green: 0.7, blue: 0.5, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        let image = try XCTUnwrap(context.makeImage())
        let data = NSMutableData()
        let dest = try XCTUnwrap(CGImageDestinationCreateWithData(data, "public.png" as CFString, 1, nil))
        CGImageDestinationAddImage(dest, image, nil)
        XCTAssertTrue(CGImageDestinationFinalize(dest))
        return data as Data
    }

    private func makeSineWAV(at url: URL, durationSeconds: Double) throws {
        let sampleRate: Double = 44_100
        let frameCount = AVAudioFrameCount(sampleRate * durationSeconds)
        let format = try XCTUnwrap(AVAudioFormat(standardFormatWithSampleRate: sampleRate, channels: 1))
        let buffer = try XCTUnwrap(AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frameCount))
        buffer.frameLength = frameCount
        let channel = try XCTUnwrap(buffer.floatChannelData?[0])
        for index in 0..<Int(frameCount) {
            channel[index] = sin(Float(index) * 2 * .pi * 440 / Float(sampleRate)) * 0.25
        }
        let file = try AVAudioFile(forWriting: url, settings: format.settings)
        try file.write(from: buffer)
    }

    private func makeTestVideo(at url: URL, width: Int, height: Int, frames: Int, fps: Int32) async throws {
        let writer = try AVAssetWriter(outputURL: url, fileType: .mov)
        let settings: [String: Any] = [
            AVVideoCodecKey: AVVideoCodecType.h264,
            AVVideoWidthKey: width,
            AVVideoHeightKey: height
        ]
        let input = AVAssetWriterInput(mediaType: .video, outputSettings: settings)
        let adaptor = AVAssetWriterInputPixelBufferAdaptor(
            assetWriterInput: input,
            sourcePixelBufferAttributes: [
                kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32ARGB,
                kCVPixelBufferWidthKey as String: width,
                kCVPixelBufferHeightKey as String: height
            ]
        )
        writer.add(input)
        XCTAssertTrue(writer.startWriting())
        writer.startSession(atSourceTime: .zero)

        for frame in 0..<frames {
            while !input.isReadyForMoreMediaData {
                try await Task.sleep(for: .milliseconds(2))
            }
            var pixelBuffer: CVPixelBuffer?
            let status = CVPixelBufferCreate(
                kCFAllocatorDefault, width, height, kCVPixelFormatType_32ARGB, nil, &pixelBuffer
            )
            XCTAssertEqual(status, kCVReturnSuccess)
            let buffer = try XCTUnwrap(pixelBuffer)
            CVPixelBufferLockBaseAddress(buffer, [])
            if let base = CVPixelBufferGetBaseAddress(buffer) {
                memset(base, Int32((frame * 15) % 255), CVPixelBufferGetDataSize(buffer))
            }
            CVPixelBufferUnlockBaseAddress(buffer, [])
            let time = CMTime(value: CMTimeValue(frame), timescale: fps)
            XCTAssertTrue(adaptor.append(buffer, withPresentationTime: time))
        }
        input.markAsFinished()
        await writer.finishWriting()
        XCTAssertEqual(writer.status, .completed)
    }
}
