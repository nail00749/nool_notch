import CoreGraphics
import CoreImage
import Foundation
import ImageIO

enum ImageQuickEditService {
    private static let context = CIContext(options: [.useSoftwareRenderer: false])

    nonisolated static func renderPreview(
        from url: URL,
        edit: ImageQuickEditOptions,
        maxDimension: Int = 520
    ) -> CGImage? {
        guard let oriented = loadOrientedImage(from: url, maxDimension: max(64, maxDimension)) else {
            return nil
        }
        return applyPipeline(to: oriented, edit: edit)
    }

    nonisolated static func execute(
        urls: [URL],
        options: FileActionOptions,
        outputDirectory: URL? = nil
    ) throws -> [URL] {
        try FileActionService.validateInputURLs(urls)
        try FileActionService.validateImageOptions(options)
        try Task.checkCancellation()

        var outputs: [URL] = []
        do {
            for source in urls {
                try Task.checkCancellation()
                let destinationDirectory = try FileActionService.resolvedOutputDirectory(outputDirectory, fallback: source)
                guard let oriented = loadOrientedImage(from: source, maxDimension: options.maxDimension) else {
                    throw FileActionError.unsupportedImage
                }
                guard let edited = applyPipeline(to: oriented, edit: options.imageEdit) else {
                    throw FileActionError.unsupportedImage
                }
                let output = try writeEditedImage(
                    edited,
                    format: options.imageEdit.outputFormat,
                    quality: options.jpegQuality,
                    source: source,
                    in: destinationDirectory
                )
                outputs.append(output)
            }
            try Task.checkCancellation()
            return outputs
        } catch {
            for output in outputs {
                try? FileManager.default.removeItem(at: output)
            }
            throw error
        }
    }

    private static func loadOrientedImage(from url: URL, maxDimension: Int) -> CGImage? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              CGImageSourceGetCount(source) > 0,
              let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let width = (properties[kCGImagePropertyPixelWidth] as? NSNumber)?.intValue,
              let height = (properties[kCGImagePropertyPixelHeight] as? NSNumber)?.intValue,
              width > 0, height > 0,
              width <= FileActionService.maximumSourceDimension,
              height <= FileActionService.maximumSourceDimension,
              Int64(width) * Int64(height) <= FileActionService.maximumSourcePixels
        else { return nil }

        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: maxDimension,
            kCGImageSourceShouldCacheImmediately: true
        ]
        return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
    }

    private static func applyPipeline(to cgImage: CGImage, edit: ImageQuickEditOptions) -> CGImage? {
        var ciImage = CIImage(cgImage: cgImage)

        // 1. Clockwise 90-degree rotations
        switch edit.normalizedRotationSteps {
        case 1:
            ciImage = ciImage.oriented(.right)
        case 2:
            ciImage = ciImage.oriented(.down)
        case 3:
            ciImage = ciImage.oriented(.left)
        default:
            break
        }

        // 2. Flips
        if edit.flipHorizontal {
            ciImage = ciImage.oriented(.upMirrored)
        }
        if edit.flipVertical {
            ciImage = ciImage.oriented(.downMirrored)
        }
        ciImage = normalizedOrigin(ciImage)

        // 3. Center aspect crop
        if let ratio = edit.cropAspect.ratio {
            let rect = centerCropRect(for: ciImage.extent, targetAspect: ratio)
            ciImage = normalizedOrigin(ciImage.cropped(to: rect))
        }

        // 4. Brightness / contrast / saturation
        let hasColorAdjust = abs(edit.brightness) > 0.001
            || abs(edit.contrast - 1) > 0.001
            || abs(edit.saturation - 1) > 0.001
        if hasColorAdjust, let filter = CIFilter(name: "CIColorControls") {
            filter.setValue(ciImage, forKey: kCIInputImageKey)
            filter.setValue(edit.brightness, forKey: kCIInputBrightnessKey)
            filter.setValue(edit.contrast, forKey: kCIInputContrastKey)
            filter.setValue(edit.saturation, forKey: kCIInputSaturationKey)
            if let output = filter.outputImage {
                ciImage = output
            }
        }

        // 5. Grayscale
        if edit.grayscale, let mono = CIFilter(name: "CIPhotoEffectMono") {
            mono.setValue(ciImage, forKey: kCIInputImageKey)
            if let output = mono.outputImage {
                ciImage = output
            }
        }

        let extent = ciImage.extent.integral
        guard extent.width > 0, extent.height > 0 else { return nil }
        return context.createCGImage(ciImage, from: extent)
    }

    private static func normalizedOrigin(_ image: CIImage) -> CIImage {
        let extent = image.extent
        guard extent.origin.x != 0 || extent.origin.y != 0 else { return image }
        return image.transformed(by: CGAffineTransform(translationX: -extent.origin.x, y: -extent.origin.y))
    }

    private static func centerCropRect(for extent: CGRect, targetAspect: Double) -> CGRect {
        let currentAspect = Double(extent.width / max(1, extent.height))
        if abs(currentAspect - targetAspect) < 0.001 {
            return extent
        }
        let targetWidth: CGFloat
        let targetHeight: CGFloat
        if currentAspect > targetAspect {
            targetHeight = extent.height
            targetWidth = floor(extent.height * CGFloat(targetAspect))
        } else {
            targetWidth = extent.width
            targetHeight = floor(extent.width / CGFloat(targetAspect))
        }
        let x = extent.minX + floor((extent.width - targetWidth) / 2)
        let y = extent.minY + floor((extent.height - targetHeight) / 2)
        return CGRect(x: x, y: y, width: max(1, targetWidth), height: max(1, targetHeight))
    }

    private static func writeEditedImage(
        _ image: CGImage,
        format: ImageQuickEditFormat,
        quality: Double,
        source: URL,
        in directory: URL
    ) throws -> URL {
        let staging = FileActionService.temporaryURL(in: directory, pathExtension: format.fileExtension)
        defer { try? FileManager.default.removeItem(at: staging) }

        let rendered = format == .jpeg ? flattenedOnWhite(image) : image
        guard let destination = CGImageDestinationCreateWithURL(
            staging as CFURL,
            format.utTypeIdentifier as CFString,
            1,
            nil
        ) else {
            throw FileActionError.cannotCreateOutput
        }
        let metadata: [CFString: Any] = format == .png
            ? [:]
            : [kCGImageDestinationLossyCompressionQuality: quality]
        CGImageDestinationAddImage(destination, rendered, metadata as CFDictionary)
        guard CGImageDestinationFinalize(destination) else {
            throw FileActionError.cannotCreateOutput
        }
        try Task.checkCancellation()
        return try FileActionService.moveStagingFile(
            staging,
            toUniqueOutputNamed: source.deletingPathExtension().lastPathComponent + "-правка",
            pathExtension: format.fileExtension,
            in: directory
        )
    }

    private static func flattenedOnWhite(_ image: CGImage) -> CGImage {
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        guard let context = CGContext(
            data: nil,
            width: image.width,
            height: image.height,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
        ) else { return image }
        context.setFillColor(CGColor(gray: 1, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: image.width, height: image.height))
        context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        return context.makeImage() ?? image
    }
}
