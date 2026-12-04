import AppKit
import SpriteKit

/// Calibrated scene-point anchors for «Тёмный Портал» (The Dark Portal — Outland).
struct LiveWallpaperDarkPortalLayout {
    struct BrazierSpec {
        let center: CGPoint
        let width: CGFloat
        let scale: CGFloat
    }

    struct EyeSpec {
        let center: CGPoint
        let radius: CGFloat
        let isKeystone: Bool
    }

    struct RuneSpec {
        let point: CGPoint
        /// 0 (base of pillar) ... 1 (top of arch) for upward Fel energy cascade.
        let elevation: CGFloat
        let phase: CGFloat
    }

    var backgroundRect = CGRect.zero
    var unit: CGFloat = 1
    var portalRect = CGRect.zero
    var portalCenter = CGPoint.zero
    var braziers: [BrazierSpec] = []
    var eyes: [EyeSpec] = []
    var runes: [RuneSpec] = []
    var lightningZones: [(start: CGPoint, end: CGPoint)] = []
}

/// Bundled grimdark Dark Portal artwork, calibrated coordinates, semicircular arch mask,
/// and procedural mist / ember textures.
@MainActor
enum LiveWallpaperDarkPortalArt {
    private typealias Generator = LiveWallpaperSeededGenerator

    /// Master 21:9 artwork (`1376×768` Dark Portal core + `224px` seamless Outland canyon flanks on each side).
    private static let artWidth: CGFloat = 1_824
    private static let artHeight: CGFloat = 768
    private static let coreOffsetX: CGFloat = 224

    // MARK: Bundled Backdrop Asset

    static let posterImage: NSImage? = {
        guard let url = assetURL else { return nil }
        return NSImage(contentsOf: url)
    }()

    static let backdropTexture: SKTexture = {
        guard let image = posterImage,
              let cgImage = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else {
            return fallbackTexture()
        }
        let tex = SKTexture(cgImage: cgImage)
        tex.filteringMode = .linear
        return tex
    }()

    private static var assetURL: URL? {
        Bundle.module.url(forResource: "dark-portal", withExtension: "jpg", subdirectory: "LiveWallpaper")
            ?? Bundle.module.url(forResource: "dark-portal", withExtension: "jpg")
    }

    // MARK: Calibrated Layout

    static func layout(for size: CGSize) -> (texture: SKTexture, layout: LiveWallpaperDarkPortalLayout) {
        let scale = max(size.width / artWidth, size.height / artHeight)
        let drawW = artWidth * scale
        let drawH = artHeight * scale
        let originX = (size.width - drawW) / 2
        let originY = (size.height - drawH) / 2
        let unit = drawH / 1_080

        func pt(_ coreX: CGFloat, _ coreY: CGFloat) -> CGPoint {
            CGPoint(x: originX + (coreX + coreOffsetX) * scale, y: originY + coreY * scale)
        }
        func rect(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat) -> CGRect {
            CGRect(origin: pt(x, y), size: CGSize(width: w * scale, height: h * scale))
        }

        var result = LiveWallpaperDarkPortalLayout()
        result.backgroundRect = CGRect(x: originX, y: originY, width: drawW, height: drawH)
        result.unit = unit
        result.portalRect = rect(610, 232, 156, 318)
        result.portalCenter = pt(688, 386)

        // 6 heavy iron braziers ascending the cracked basalt staircase (3 symmetrical pairs)
        result.braziers = [
            .init(center: pt(322, 146), width: 118 * scale, scale: 1.24),
            .init(center: pt(1_054, 146), width: 118 * scale, scale: 1.24),
            .init(center: pt(484, 240), width: 76 * scale, scale: 0.84),
            .init(center: pt(892, 240), width: 76 * scale, scale: 0.84),
            .init(center: pt(548, 286), width: 48 * scale, scale: 0.56),
            .init(center: pt(828, 286), width: 48 * scale, scale: 0.56)
        ]

        result.eyes = [
            // Horned demonic skull crowning the lintel
            .init(center: pt(675, 650), radius: 4.5 * scale, isKeystone: true),
            .init(center: pt(699, 650), radius: 4.5 * scale, isKeystone: true),
            // Left hooded guardian statue
            .init(center: pt(352, 476), radius: 3.2 * scale, isKeystone: false),
            .init(center: pt(365, 476), radius: 3.2 * scale, isKeystone: false),
            // Right hooded guardian statue
            .init(center: pt(1_018, 476), radius: 3.2 * scale, isKeystone: false),
            .init(center: pt(1_030, 476), radius: 3.2 * scale, isKeystone: false)
        ]

        let rawRunes: [(CGFloat, CGFloat)] = [
            // Outer-left & outer-right massive carved pillar glyphs
            (514, 344), (514, 386), (514, 428), (514, 472),
            (862, 344), (862, 386), (862, 428), (862, 472),
            // Inner-left & inner-right jamb glyphs
            (588, 282), (588, 336), (588, 390), (588, 444),
            (788, 282), (788, 336), (788, 390), (788, 444),
            // Curved stone arch ring glyphs
            (596, 496), (620, 538), (654, 562),
            (780, 496), (756, 538), (722, 562)
        ]
        result.runes = rawRunes.enumerated().map { index, pair in
            let elevation = min(1, max(0, (pair.1 - 260) / 310))
            return .init(point: pt(pair.0, pair.1), elevation: elevation, phase: CGFloat(index) * 0.45)
        }

        result.lightningZones = [
            (pt(220, 745), pt(420, 520)),
            (pt(410, 755), pt(490, 595)),
            (pt(1_160, 745), pt(960, 520)),
            (pt(965, 755), pt(885, 595))
        ]

        return (backdropTexture, result)
    }

    // MARK: Semicircular Stone Arch Mask

    /// Exact semicircular stone arch alpha mask matching the monolithic Dark Portal doorway.
    static func archMaskTexture(aspectRatio: CGFloat) -> SKTexture {
        let w: CGFloat = 256
        let h = max(w, (w * aspectRatio).rounded())
        return LiveWallpaperCogitatorArt.texture(size: CGSize(width: w, height: h), scale: 1) { c in
            let inset: CGFloat = 2
            let innerW = w - inset * 2
            let radius = innerW / 2
            let shoulderY = h - inset - radius
            let path = CGMutablePath()
            path.move(to: CGPoint(x: inset, y: inset))
            path.addLine(to: CGPoint(x: inset, y: shoulderY))
            path.addArc(center: CGPoint(x: w / 2, y: shoulderY), radius: radius, startAngle: .pi, endAngle: 0, clockwise: true)
            path.addLine(to: CGPoint(x: w - inset, y: inset))
            path.closeSubpath()
            c.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1))
            c.addPath(path)
            c.fillPath()
        }
    }

    // MARK: Procedural Atmospheric Textures

    /// Wispy Outland mist / volcanic ash smoke puff.
    static let mist: SKTexture = LiveWallpaperCogitatorArt.texture(size: CGSize(width: 192, height: 128), scale: 1) { c in
        var rng = Generator(seed: 0x00F3_1A07)
        for _ in 0..<22 {
            let x = CGFloat.random(in: 36...156, using: &rng)
            let y = CGFloat.random(in: 28...100, using: &rng)
            let r = CGFloat.random(in: 24...52, using: &rng)
            guard let g = gradient([color(1, 1, 1, 0.11), color(1, 1, 1, 0)], [0, 1]) else { continue }
            let center = CGPoint(x: x, y: y)
            c.drawRadialGradient(g, startCenter: center, startRadius: 0, endCenter: center, endRadius: r, options: [])
        }
    }

    /// Subtle glowing cinder / Fel ember particle.
    static let ember: SKTexture = LiveWallpaperCogitatorArt.texture(size: CGSize(width: 32, height: 32), scale: 1) { c in
        guard let g = gradient(
            [color(0.95, 1, 0.88, 1), color(0.45, 0.88, 0.28, 0.78), color(0.08, 0.52, 0.18, 0.22), color(0, 0.25, 0.08, 0)],
            [0, 0.28, 0.62, 1]
        ) else { return }
        let center = CGPoint(x: 16, y: 16)
        c.drawRadialGradient(g, startCenter: center, startRadius: 0, endCenter: center, endRadius: 16, options: [])
    }

    private static func fallbackTexture() -> SKTexture {
        LiveWallpaperCogitatorArt.texture(size: CGSize(width: 64, height: 36), scale: 1) { c in
            c.setFillColor(color(0.02, 0.02, 0.02))
            c.fill(CGRect(x: 0, y: 0, width: 64, height: 36))
        }
    }

    private static func color(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat, _ a: CGFloat = 1) -> CGColor {
        CGColor(red: min(1, r), green: min(1, g), blue: min(1, b), alpha: a)
    }

    private static func gradient(_ colors: [CGColor], _ locations: [CGFloat]) -> CGGradient? {
        CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors as CFArray, locations: locations)
    }
}
