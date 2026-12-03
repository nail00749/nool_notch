import AppKit
import SpriteKit

/// Vintage P31 emerald-phosphor CRT post-process shader for each cogitator screen:
/// curved glass corner mask (so monitors nestle inside painted rounded bezels), barrel distortion,
/// phosphor bloom, scanlines, subtle aperture grille, grain, rolling sync bar, and glitch tearing.
@MainActor
enum LiveWallpaperCogitatorCRT {
    static let glitchName = "u_glitch"
    static let resolutionName = "u_resolution"

    static func makeShader() -> SKShader {
        let shader = SKShader(source: source)
        shader.uniforms = [
            SKUniform(name: glitchName, float: 0),
            SKUniform(name: resolutionName, vectorFloat2: SIMD2(1, 1))
        ]
        return shader
    }

    private static let source = """
    float hash(vec2 p) { return fract(sin(dot(p, vec2(12.9898, 78.233))) * 43758.5453); }

    float roundedBoxSDF(vec2 p, vec2 b, float r) {
        vec2 q = abs(p) - b + vec2(r);
        return length(max(q, 0.0)) + min(max(q.x, q.y), 0.0) - r;
    }

    void main() {
        vec2 screen = v_tex_coord;
        vec2 centered = screen - 0.5;
        float dist2 = dot(centered, centered);

        // Smooth rounded vintage CRT glass corner mask so the display sits organically inside its bezel.
        float cornerR = 0.085;
        float edgeDist = roundedBoxSDF(centered, vec2(0.492, 0.488), cornerR);
        float mask = 1.0 - smoothstep(-0.014, 0.008, edgeDist);

        // Subtle CRT glass barrel curvature
        vec2 uv = 0.5 + centered * (1.0 + dist2 * 0.095);

        // Horizontal line tearing & rolling refresh sync wave
        float rows = max(24.0, u_resolution.y / 2.6);
        float row = floor(uv.y * rows);
        float tear = hash(vec2(row, floor(u_time * 24.0))) - 0.5;
        float band = 1.0 - smoothstep(0.0, 0.055, abs(fract(screen.y - u_time * 0.055) - 0.5));
        uv.x += tear * 0.018 * u_glitch * u_glitch + band * 0.0025 + sin(uv.y * 28.0 + u_time * 1.8) * 0.0004;
        float slip = step(0.58, u_glitch) * (hash(vec2(floor(u_time * 9.0), 3.0)) - 0.5) * 0.11 * u_glitch;
        uv.y = fract(uv.y + slip);

        vec3 weights = vec3(0.299, 0.587, 0.114);
        float lum = dot(texture2D(u_texture, uv).rgb, weights);
        // Phosphor persistence halo + subtle horizontal bloom
        float h1 = dot(texture2D(u_texture, uv - vec2(0.0032, 0.0)).rgb, weights);
        float h2 = dot(texture2D(u_texture, uv + vec2(0.0014, 0.0)).rgb, weights);
        float v1 = dot(texture2D(u_texture, uv + vec2(0.0, 0.0024)).rgb, weights);
        float v2 = dot(texture2D(u_texture, uv - vec2(0.0, 0.0024)).rgb, weights);
        float bloom = (h1 * 0.32 + h2 * 0.36 + (v1 + v2) * 0.18);
        lum = max(lum, bloom * 0.72) + bloom * 0.16;
        lum = pow(clamp(lum * 1.48, 0.0, 1.0), 0.86);

        // Scanlines + faint aperture grille
        float scan = 0.78 + 0.22 * sin(screen.y * u_resolution.y * 2.15);
        float grille = 0.94 + 0.06 * sin(screen.x * u_resolution.x * 2.4);
        float grain = hash(screen * u_resolution + fract(u_time * 7.0) * 311.0) - 0.5;
        lum = lum * scan * grille + grain * (0.045 + 0.36 * u_glitch) + band * 0.045;
        lum *= 0.975 + 0.025 * sin(u_time * 48.0);

        // Recessed bezel inner shadow + corner vignette
        float innerBevel = smoothstep(0.005, -0.055, edgeDist);
        float vignette = mix(0.42, 1.0, smoothstep(0.76, 0.18, length(centered)));
        lum *= vignette * mix(0.38, 1.0, innerBevel);

        // Rich P31 emerald phosphor with hot mint-white core peaks
        vec3 baseGlow = vec3(0.008, 0.032, 0.016) * innerBevel;
        vec3 midColor = vec3(0.16, 0.96, 0.44);
        vec3 hotColor = vec3(0.68, 1.0, 0.80);
        vec3 phosphor = mix(midColor, hotColor, smoothstep(0.55, 1.0, lum)) * lum + baseGlow;

        gl_FragColor = vec4(phosphor * mask, mask);
    }
    """
}

/// A contact on the auspex, in -1...1 on both axes.
struct LiveWallpaperCogitatorContact: Equatable {
    var position: CGPoint
    var isLocked: Bool
}

/// Main 4:3 CRT cogitator terminal chrome: gothic chamfered border, compact header + clock,
/// status line, scrolling typewriter litany log, and rotating auspex radar.
/// Drawn in neutral white; `LiveWallpaperCogitatorCRT` applies emerald phosphor shading.
@MainActor
final class LiveWallpaperCogitatorTerminal: SKNode {
    private var logCapacity = 7
    private var maxLineChars = 24
    private static let clock: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateFormat = "HH:mm:ss"
        return formatter
    }()

    private let frameShape = SKShapeNode()
    private let header = LiveWallpaperCogitatorTerminal.label(size: 11.5, bold: true)
    private let clockLabel = LiveWallpaperCogitatorTerminal.label(size: 11.0, bold: true)
    private let status = LiveWallpaperCogitatorTerminal.label(size: 10.5, bold: true)
    private let footer = LiveWallpaperCogitatorTerminal.label(size: 8.8, bold: false)
    private let radarLabel = LiveWallpaperCogitatorTerminal.label(size: 9.5, bold: true)
    private var logLabels: [SKLabelNode] = []
    private var logTexts: [String] = []
    private var pending: [String] = []
    private var typing: (text: String, shown: Int)?
    private var typeClock: CGFloat = 0
    private var blink: CGFloat = 0
    private var statusText = ""
    private var second = -1
    private var cycle = 0

    private let radar = SKNode()
    private let rings = SKShapeNode()
    private let sweep = SKSpriteNode(texture: LiveWallpaperCogitatorArt.cone)
    private var sweepAngle: CGFloat = 0
    private var radius: CGFloat = 44
    private var blips: [SKSpriteNode] = []

    override init() {
        super.init()
        for node in [frameShape, header, clockLabel, status, footer, radar] { addChild(node) }
        radar.addChild(rings)
        radar.addChild(sweep)
        radar.addChild(radarLabel)
        frameShape.strokeColor = NSColor(white: 1, alpha: 0.48)
        frameShape.isAntialiased = true
        rings.strokeColor = NSColor(white: 1, alpha: 0.42)
        rings.isAntialiased = true
        sweep.anchorPoint = CGPoint(x: 0, y: 0.5)
        sweep.color = .white
        sweep.colorBlendFactor = 1
        sweep.blendMode = .add
        sweep.alpha = 0.45
        header.text = "++ КОГИТАТОР Mk.IX ++"
        clockLabel.horizontalAlignmentMode = .right
        radarLabel.horizontalAlignmentMode = .center
        footer.alpha = 0.65
    }

    @available(*, unavailable)
    required init?(coder aDecoder: NSCoder) { fatalError("init(coder:) is not supported") }

    /// Lays the terminal out inside a 4:3 CRT screen of `size`.
    func layout(size: CGSize, scale: CGFloat) {
        let s = min(size.width / 260, size.height / 208)
        let inset = 12 * s
        let box = CGRect(x: inset, y: inset, width: size.width - inset * 2, height: size.height - inset * 2)
        let notch = 9 * s
        let topRule = box.maxY - 34 * s
        let bottomRule = box.minY + 17 * s

        let path = CGMutablePath()
        path.addLines(between: [
            CGPoint(x: box.minX + notch, y: box.minY), CGPoint(x: box.maxX - notch, y: box.minY),
            CGPoint(x: box.maxX, y: box.minY + notch), CGPoint(x: box.maxX, y: box.maxY - notch),
            CGPoint(x: box.maxX - notch, y: box.maxY), CGPoint(x: box.minX + notch, y: box.maxY),
            CGPoint(x: box.minX, y: box.maxY - notch), CGPoint(x: box.minX, y: box.minY + notch)
        ])
        path.closeSubpath()
        path.move(to: CGPoint(x: box.minX + 6 * s, y: topRule))
        path.addLine(to: CGPoint(x: box.maxX - 6 * s, y: topRule))
        path.move(to: CGPoint(x: box.minX + 6 * s, y: bottomRule))
        path.addLine(to: CGPoint(x: box.maxX - 6 * s, y: bottomRule))
        frameShape.path = path
        frameShape.lineWidth = max(1, 1.2 * s)

        header.setScale(s)
        header.position = CGPoint(x: box.minX + 9 * s, y: box.maxY - 14 * s)
        clockLabel.setScale(s)
        clockLabel.position = CGPoint(x: box.maxX - 9 * s, y: box.maxY - 14 * s)
        status.setScale(s)
        status.position = CGPoint(x: box.minX + 9 * s, y: box.maxY - 28 * s)
        footer.setScale(s)
        footer.position = CGPoint(x: box.minX + 9 * s, y: box.minY + 5 * s)

        let bodyHeight = max(36 * s, topRule - bottomRule)
        radius = min(36 * s, bodyHeight * 0.34, box.width * 0.16)
        radar.position = CGPoint(x: box.maxX - 10 * s - radius, y: bottomRule + bodyHeight * 0.54)
        let ringPath = CGMutablePath()
        for fraction: CGFloat in [1, 0.66, 0.33] {
            ringPath.addEllipse(in: CGRect(x: -radius * fraction, y: -radius * fraction,
                                           width: radius * fraction * 2, height: radius * fraction * 2))
        }
        ringPath.move(to: CGPoint(x: -radius, y: 0))
        ringPath.addLine(to: CGPoint(x: radius, y: 0))
        ringPath.move(to: CGPoint(x: 0, y: -radius))
        ringPath.addLine(to: CGPoint(x: 0, y: radius))
        rings.path = ringPath
        rings.lineWidth = max(0.8, 0.9 * s)
        sweep.size = CGSize(width: radius, height: radius * 0.44)
        radarLabel.setScale(s)
        radarLabel.position = CGPoint(x: 0, y: -radius - 11 * s)

        let logWidth = max(60 * s, (radar.position.x - radius - 8 * s) - (box.minX + 9 * s))
        maxLineChars = max(14, Int(logWidth / (6.1 * s)))

        for label in logLabels { label.removeFromParent() }
        let lineStep = 14.5 * s
        logCapacity = max(3, Int((bodyHeight - 10 * s) / lineStep))
        logLabels = (0..<logCapacity).map { index in
            let label = Self.label(size: 10.0, bold: true)
            label.setScale(s)
            label.position = CGPoint(x: box.minX + 9 * s, y: topRule - (14 + CGFloat(index) * 14.5) * s)
            addChild(label)
            return label
        }
        logTexts.removeAll()
        pending.removeAll()
        typing = nil

        for blip in blips { blip.removeFromParent() }
        blips.removeAll()
        statusText = ""
        second = -1
    }

    /// Queues a line; long lines are trimmed cleanly so text never collides with the auspex.
    func log(_ line: String) {
        let trimmed = line.count > maxLineChars ? String(line.prefix(maxLineChars - 1)) + "…" : line
        pending.append(trimmed)
        if pending.count > 5 { pending.removeFirst(pending.count - 5) }
    }

    func update(dt: CGFloat, status text: String, contacts: [LiveWallpaperCogitatorContact]) {
        if text != statusText {
            statusText = text
            status.text = text
        }
        let now = Calendar.current.component(.second, from: Date())
        if now != second {
            second = now
            cycle += 1
            clockLabel.text = Self.clock.string(from: Date())
            footer.text = "ЦИКЛ \(String(format: "%05d", cycle)) · АДЕПТУС МЕХАНИКУС"
        }
        updateLog(dt: dt)
        updateRadar(dt: dt, contacts: contacts)
    }

    private func updateLog(dt: CGFloat) {
        blink += dt
        if typing == nil, !pending.isEmpty {
            typing = (pending.removeFirst(), 0)
            logTexts.append("")
            if logTexts.count > logCapacity { logTexts.removeFirst() }
        }
        if var current = typing {
            typeClock += dt * 70
            let step = Int(typeClock)
            typeClock -= CGFloat(step)
            current.shown = min(current.text.count, current.shown + step)
            let done = current.shown >= current.text.count
            logTexts[logTexts.count - 1] = String(current.text.prefix(current.shown)) + (done ? "" : "█")
            typing = done ? nil : current
        }
        let cursorOn = Int(blink * 2.5).isMultiple(of: 2)
        for (index, label) in logLabels.enumerated() {
            var text = index < logTexts.count ? logTexts[index] : ""
            if index == logTexts.count - 1, typing == nil, cursorOn { text += " █" }
            if label.text != text { label.text = text }
            label.alpha = 0.38 + 0.62 * CGFloat(index + 1) / CGFloat(max(1, logTexts.count))
        }
    }

    private func updateRadar(dt: CGFloat, contacts: [LiveWallpaperCogitatorContact]) {
        sweepAngle = (sweepAngle - dt * 2.1).truncatingRemainder(dividingBy: 2 * .pi)
        sweep.zRotation = sweepAngle
        while blips.count < contacts.count {
            let blip = SKSpriteNode(texture: LiveWallpaperCogitatorArt.glow, size: CGSize(width: 9, height: 9))
            blip.blendMode = .add
            radar.addChild(blip)
            blips.append(blip)
        }
        while blips.count > contacts.count { blips.removeLast().removeFromParent() }
        for (blip, contact) in zip(blips, contacts) {
            var point = CGPoint(x: contact.position.x * radius * 0.88, y: contact.position.y * radius * 0.88)
            let length = hypot(point.x, point.y)
            if length > radius * 0.92 {
                point = CGPoint(x: point.x / length * radius * 0.92, y: point.y / length * radius * 0.92)
            }
            blip.position = point
            var behind = (atan2(point.y, point.x) - sweepAngle).truncatingRemainder(dividingBy: 2 * .pi)
            if behind < 0 { behind += 2 * .pi }
            blip.alpha = contact.isLocked ? 1 : max(0.18, 1 - behind / (2 * .pi) * 1.35)
            blip.setScale(contact.isLocked ? 1.6 : 1)
        }
        let text = "АУСПЕКС · " + String(format: "%02d", contacts.count)
        if radarLabel.text != text { radarLabel.text = text }
    }

    private static func label(size: CGFloat, bold: Bool) -> SKLabelNode {
        let label = SKLabelNode(fontNamed: bold ? "Menlo-Bold" : "Menlo-Regular")
        label.fontSize = size
        label.fontColor = .white
        label.horizontalAlignmentMode = .left
        label.verticalAlignmentMode = .baseline
        return label
    }
}
