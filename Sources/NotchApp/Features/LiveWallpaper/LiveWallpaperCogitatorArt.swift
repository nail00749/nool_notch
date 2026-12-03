import AppKit
import SpriteKit

/// Where the live interactive elements of the «Когитатор» shrine sit, in scene points.
struct LiveWallpaperShrineLayout {
    enum ScreenKind { case main, glyphRain, log, spectrum, wave, vitals }

    struct Screen {
        let kind: ScreenKind
        let rect: CGRect
    }

    struct Eye {
        let center: CGPoint
        let radius: CGFloat
        /// The skull above the main screen; holding the cursor there calls the blessing.
        let isMain: Bool
    }

    struct CandleSpec {
        let tip: CGPoint
        let height: CGFloat
    }

    var backgroundRect = CGRect.zero
    var unit: CGFloat = 1
    var screens: [Screen] = []
    /// Wick tips of the candles and their visual heights, tallest first.
    var candles: [CandleSpec] = []
    var censers: [CGPoint] = []
    var eyes: [Eye] = []
    var mainSkull = CGPoint.zero
    var servitorSkull = CGPoint.zero
    var lamps: [(point: CGPoint, red: Bool)] = []
    var dish = (center: CGPoint.zero, radius: CGFloat(0))
    var sparks: [CGPoint] = []
}

/// Stable noise generator for deterministic procedural micro-textures.
struct LiveWallpaperSeededGenerator: RandomNumberGenerator {
    private var state: UInt64

    init(seed: UInt64) { state = seed }

    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var value = state
        value = (value ^ (value >> 30)) &* 0xBF58_476D_1CE4_E5B9
        value = (value ^ (value >> 27)) &* 0x94D0_49BB_1331_11EB
        return value ^ (value >> 31)
    }
}

/// Bundled Warhammer 40k «Когитатор» shrine artwork, calibrated anchor coordinates,
/// and small procedural textures for flames, smoke, optics, CRT glare, and Mechanicus rites.
@MainActor
enum LiveWallpaperCogitatorArt {
    private typealias Generator = LiveWallpaperSeededGenerator

    /// Master 21:9 artwork dimensions (`1376×768` core shrine + `224px` seamless cathedral wings on each side).
    private static let artWidth: CGFloat = 1_824
    private static let artHeight: CGFloat = 768
    private static let coreOffsetX: CGFloat = 224

    // MARK: Bundled Shrine Asset

    static let posterImage: NSImage? = {
        guard let url = shrineAssetURL else { return nil }
        return NSImage(contentsOf: url)
    }()

    static let shrineTexture: SKTexture = {
        guard let image = posterImage,
              let cgImage = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else {
            return fallbackShrineTexture()
        }
        let tex = SKTexture(cgImage: cgImage)
        tex.filteringMode = .linear
        return tex
    }()

    private static var shrineAssetURL: URL? {
        Bundle.module.url(forResource: "cogitator-shrine", withExtension: "jpg", subdirectory: "LiveWallpaper")
            ?? Bundle.module.url(forResource: "cogitator-shrine", withExtension: "jpg")
    }

    // MARK: Calibrated Layout

    /// Maps the wide shrine artwork with aspect-fill onto `size` and returns every interactive anchor in scene points.
    static func shrine(size: CGSize) -> (texture: SKTexture, layout: LiveWallpaperShrineLayout) {
        let scale = max(size.width / artWidth, size.height / artHeight)
        let drawW = artWidth * scale
        let drawH = artHeight * scale
        let originX = (size.width - drawW) / 2
        let originY = (size.height - drawH) / 2
        // Reference unit calibrated so `1.0` ≈ 1080p height scale (matching previous scene constants).
        let unit = drawH / 1_080

        func pt(_ coreX: CGFloat, _ coreY: CGFloat) -> CGPoint {
            CGPoint(x: originX + (coreX + coreOffsetX) * scale, y: originY + coreY * scale)
        }
        func rect(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat) -> CGRect {
            CGRect(origin: pt(x, y), size: CGSize(width: w * scale, height: h * scale))
        }

        var layout = LiveWallpaperShrineLayout()
        layout.backgroundRect = CGRect(x: originX, y: originY, width: drawW, height: drawH)
        layout.unit = unit

        layout.screens = [
            .init(kind: .main, rect: rect(596, 327, 184, 147)),
            .init(kind: .glyphRain, rect: rect(357, 373, 119, 92)),
            .init(kind: .log, rect: rect(361, 236, 116, 87)),
            .init(kind: .spectrum, rect: rect(906, 453, 123, 95)),
            .init(kind: .wave, rect: rect(1_045, 348, 69, 55)),
            .init(kind: .vitals, rect: rect(1_045, 257, 69, 56))
        ]

        let rawCandles: [(x: CGFloat, y: CGFloat, h: CGFloat)] = [
            // Upper-left monitor candles
            (358, 511, 28), (379, 498, 20),
            // Left of central console
            (432, 215, 46), (451, 196, 28), (463, 238, 68), (488, 215, 44),
            // Right of central console
            (894, 219, 48), (911, 199, 28), (924, 231, 62), (935, 200, 28), (952, 220, 50),
            // Middle-right monitor candles
            (1_078, 449, 32), (1_096, 475, 58), (1_111, 452, 36)
        ]
        layout.candles = rawCandles
            .map { .init(tip: pt($0.x, $0.y), height: $0.h * scale) }
            .sorted { $0.height > $1.height }

        layout.censers = [pt(97, 314), pt(1_276, 314)]

        layout.mainSkull = pt(688, 594)
        layout.servitorSkull = pt(966, 344)
        layout.eyes = [
            // Central Mechanicus reliquary skull
            .init(center: pt(669, 586), radius: 8.5 * scale, isMain: true),
            .init(center: pt(706, 586), radius: 8.5 * scale, isMain: true),
            // Upper-left alcove skull
            .init(center: pt(425, 518), radius: 4.5 * scale, isMain: false),
            .init(center: pt(442, 518), radius: 4.5 * scale, isMain: false),
            // Lower-right bionic servitor skull
            .init(center: pt(957, 340), radius: 5.0 * scale, isMain: false),
            .init(center: pt(975, 340), radius: 5.0 * scale, isMain: false)
        ]

        layout.dish = (pt(688, 255), 19.5 * scale)
        layout.lamps = [
            (pt(467, 355), false), (pt(458, 355), true),
            (pt(467, 215), false), (pt(458, 215), true),
            (pt(1_018, 434), false), (pt(1_009, 434), true),
            (pt(562, 248), true), (pt(814, 248), false),
            (pt(906, 392), true)
        ]
        layout.sparks = [
            pt(602, 622), pt(786, 624), pt(484, 652), pt(888, 654), pt(930, 265)
        ]

        return (shrineTexture, layout)
    }

    // MARK: Procedural Effect Textures

    /// Smooth Gaussian-like radial light falloff with zero ring banding.
    static let glow: SKTexture = texture(size: CGSize(width: 256, height: 256), scale: 1) { c in
        guard let gradient = gradient(
            [color(1, 1, 1, 1), color(1, 1, 1, 0.52), color(1, 1, 1, 0.16), color(1, 1, 1, 0.03), color(1, 1, 1, 0)],
            [0, 0.22, 0.48, 0.76, 1]
        ) else { return }
        let center = CGPoint(x: 128, y: 128)
        c.drawRadialGradient(gradient, startCenter: center, startRadius: 0, endCenter: center, endRadius: 128, options: [])
    }

    /// Multi-layered realistic candle flame (blue-violet wick base, white-hot inner core, warm amber tongue).
    static let flame: SKTexture = texture(size: CGSize(width: 48, height: 112), scale: 2) { c in
        let outer = CGMutablePath()
        outer.move(to: CGPoint(x: 24, y: 4))
        outer.addCurve(to: CGPoint(x: 24, y: 106), control1: CGPoint(x: 45, y: 14), control2: CGPoint(x: 34, y: 66))
        outer.addCurve(to: CGPoint(x: 24, y: 4), control1: CGPoint(x: 14, y: 66), control2: CGPoint(x: 3, y: 14))
        c.saveGState()
        c.addPath(outer)
        c.clip()
        if let g = gradient(
            [color(1, 0.99, 0.92, 1), color(1, 0.84, 0.38, 0.95), color(1, 0.48, 0.08, 0.62), color(0.85, 0.18, 0.02, 0)],
            [0, 0.26, 0.62, 1]
        ) {
            c.drawRadialGradient(g, startCenter: CGPoint(x: 24, y: 24), startRadius: 0,
                                 endCenter: CGPoint(x: 24, y: 44), endRadius: 68, options: [])
        }
        // Incandescent inner teardrop core
        let core = CGMutablePath()
        core.move(to: CGPoint(x: 24, y: 11))
        core.addCurve(to: CGPoint(x: 24, y: 64), control1: CGPoint(x: 34, y: 18), control2: CGPoint(x: 29, y: 46))
        core.addCurve(to: CGPoint(x: 24, y: 11), control1: CGPoint(x: 19, y: 46), control2: CGPoint(x: 14, y: 18))
        c.addPath(core)
        c.setFillColor(color(1, 0.98, 0.88, 0.92))
        c.fillPath()
        // Subtle translucent violet-blue oxygen zone at wick base
        if let blue = gradient([color(0.32, 0.52, 1, 0.55), color(0.2, 0.35, 0.9, 0)], [0, 1]) {
            c.drawRadialGradient(blue, startCenter: CGPoint(x: 24, y: 8), startRadius: 0,
                                 endCenter: CGPoint(x: 24, y: 10), endRadius: 11, options: [])
        }
        c.restoreGState()
    }

    /// Soft organic wisp texture for rising candle and censer incense smoke.
    static let smoke: SKTexture = texture(size: CGSize(width: 128, height: 128), scale: 1) { c in
        var rng = Generator(seed: 0x5A0C_E917)
        for _ in 0..<18 {
            let x = CGFloat.random(in: 30...98, using: &rng)
            let y = CGFloat.random(in: 30...98, using: &rng)
            let r = CGFloat.random(in: 18...38, using: &rng)
            guard let g = gradient([color(1, 1, 1, 0.14), color(1, 1, 1, 0)], [0, 1]) else { continue }
            let center = CGPoint(x: x, y: y)
            c.drawRadialGradient(g, startCenter: center, startRadius: 0, endCenter: center, endRadius: r, options: [])
        }
    }

    /// Radar sweep wedge with its apex on the left edge.
    static let cone: SKTexture = texture(size: CGSize(width: 256, height: 96), scale: 1) { c in
        let path = CGMutablePath()
        path.addLines(between: [CGPoint(x: 0, y: 48), CGPoint(x: 256, y: 0), CGPoint(x: 256, y: 96)])
        path.closeSubpath()
        c.addPath(path)
        c.clip()
        guard let g = gradient([color(1, 1, 1, 0.9), color(1, 1, 1, 0.25), color(1, 1, 1, 0)], [0, 0.45, 1]) else { return }
        c.drawLinearGradient(g, start: .zero, end: CGPoint(x: 0, y: 96), options: [])
    }

    /// Curved vintage CRT glass reflection sheen.
    static let glare: SKTexture = texture(size: CGSize(width: 128, height: 128), scale: 1) { c in
        if let g = gradient([color(0.85, 1, 0.9, 0.09), color(1, 1, 1, 0.02), color(1, 1, 1, 0)], [0, 0.42, 1]) {
            c.drawLinearGradient(g, start: CGPoint(x: 0, y: 128), end: CGPoint(x: 92, y: 16), options: [])
        }
        if let highlight = gradient([color(1, 1, 1, 0.06), color(1, 1, 1, 0)], [0, 1]) {
            c.drawRadialGradient(highlight, startCenter: CGPoint(x: 34, y: 102), startRadius: 0,
                                 endCenter: CGPoint(x: 34, y: 102), endRadius: 54, options: [])
        }
    }

    /// Static frames for CRT screen interference.
    static let noise: [SKTexture] = (0..<4).map { index in
        let side = 96
        var generator = Generator(seed: 0xC0617 + UInt64(index))
        guard let context = CGContext(data: nil, width: side, height: side, bitsPerComponent: 8, bytesPerRow: side * 4,
                                      space: CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue),
              let data = context.data?.assumingMemoryBound(to: UInt8.self) else { return SKTexture() }
        for pixel in 0..<(side * side) {
            let value = UInt8.random(in: 0...255, using: &generator)
            let alpha = UInt8.random(in: 50...255, using: &generator)
            let premultiplied = UInt8(Int(value) * Int(alpha) / 255)
            data[pixel * 4] = premultiplied
            data[pixel * 4 + 1] = premultiplied
            data[pixel * 4 + 2] = premultiplied
            data[pixel * 4 + 3] = alpha
        }
        let tex = context.makeImage().map { SKTexture(cgImage: $0) } ?? SKTexture()
        tex.filteringMode = .nearest
        return tex
    }

    /// Seamless repeating columns of Mechanicus binaric & gothic glyphs.
    static let glyphStrips: [SKTexture] = (0..<4).map { index in
        let glyphs = Array("01010123456789ABCDEFΩΔΣΨ+†‡§∴≡ЖФЭ")
        var generator = Generator(seed: 0x6171 + UInt64(index))
        let rows = (0..<(glyphStripPeriod / 16)).map { row -> (String, CGFloat) in
            let bright: CGFloat = row.isMultiple(of: 7) ? 1.0 : CGFloat.random(in: 0.25...0.85, using: &generator)
            return (String(glyphs[Int.random(in: 0..<glyphs.count, using: &generator)]), bright)
        }
        return texture(size: CGSize(width: 16, height: CGFloat(glyphStripPeriod * 2))) { c in
            let font = NSFont(name: "Menlo-Bold", size: 13) ?? .monospacedSystemFont(ofSize: 13, weight: .bold)
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current = NSGraphicsContext(cgContext: c, flipped: false)
            for copy in 0..<2 {
                for (row, glyph) in rows.enumerated() {
                    (glyph.0 as NSString).draw(at: CGPoint(x: 2, y: CGFloat(copy * glyphStripPeriod + row * 16)),
                                               withAttributes: [.font: font, .foregroundColor: NSColor(white: 1, alpha: glyph.1)])
                }
            }
            NSGraphicsContext.restoreGraphicsState()
        }
    }

    static let glyphStripPeriod = 512

    /// Soft shockwave ring for the noosphere pulse.
    static let ring: SKTexture = texture(size: CGSize(width: 256, height: 256), scale: 1) { c in
        c.setStrokeColor(color(1, 1, 1, 0.35))
        c.setLineWidth(14)
        c.strokeEllipse(in: CGRect(x: 16, y: 16, width: 224, height: 224))
        c.setStrokeColor(color(1, 1, 1, 0.95))
        c.setLineWidth(4)
        c.strokeEllipse(in: CGRect(x: 16, y: 16, width: 224, height: 224))
    }

    // MARK: Helpers

    static func texture(size: CGSize, scale: CGFloat = 2, _ draw: (CGContext) -> Void) -> SKTexture {
        let width = max(1, Int((size.width * scale).rounded(.up)))
        let height = max(1, Int((size.height * scale).rounded(.up)))
        guard let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                                      space: CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return SKTexture() }
        context.scaleBy(x: scale, y: scale)
        context.setLineCap(.round)
        context.setLineJoin(.round)
        draw(context)
        let tex = context.makeImage().map { SKTexture(cgImage: $0) } ?? SKTexture()
        tex.filteringMode = .linear
        return tex
    }

    private static func fallbackShrineTexture() -> SKTexture {
        texture(size: CGSize(width: 64, height: 36), scale: 1) { c in
            c.setFillColor(color(0.03, 0.035, 0.035))
            c.fill(CGRect(x: 0, y: 0, width: 64, height: 36))
        }
    }

    private static func color(_ red: CGFloat, _ green: CGFloat, _ blue: CGFloat, _ alpha: CGFloat = 1) -> CGColor {
        CGColor(red: min(1, red), green: min(1, green), blue: min(1, blue), alpha: alpha)
    }

    private static func gradient(_ colors: [CGColor], _ locations: [CGFloat]) -> CGGradient? {
        CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors as CFArray, locations: locations)
    }
}
