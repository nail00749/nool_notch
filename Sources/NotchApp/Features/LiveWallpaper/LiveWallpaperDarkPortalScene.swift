import AppKit
import SpriteKit

/// Tuning rules for «Тёмный Портал» (The Dark Portal — Outland).
enum LiveWallpaperDarkPortalRules {
    static let dwellTolerance: CGFloat = 8
    static let dwellDuration: CGFloat = 2
    static let chargeDuration: CGFloat = 1.5
    static let rearmDistance: CGFloat = 60
    static let surgeCooldown: CGFloat = 10

    /// Dimensional Fel disturbance from cursor speed: none below 350 pt/s, full at 2550 pt/s.
    static func disturbance(speed: CGFloat) -> CGFloat {
        min(1, max(0, (speed - 350) / 2_200))
    }

    /// Gaze vector inside a statue/skull socket toward the cursor.
    static func gaze(eye: CGPoint, cursor: CGPoint?, radius: CGFloat) -> CGVector {
        guard let cursor else { return .zero }
        let dx = cursor.x - eye.x, dy = cursor.y - eye.y
        let length = hypot(dx, dy)
        guard length > 0.001 else { return .zero }
        let reach = radius * 0.35 * min(1, length / 240)
        return CGVector(dx: dx / length * reach, dy: dy / length * reach)
    }

    static func distance(from point: CGPoint, toSegment start: CGPoint, _ end: CGPoint) -> CGFloat {
        let dx = end.x - start.x, dy = end.y - start.y
        let lengthSquared = dx * dx + dy * dy
        guard lengthSquared > 0.0001 else { return hypot(point.x - start.x, point.y - start.y) }
        let t = min(1, max(0, ((point.x - start.x) * dx + (point.y - start.y) * dy) / lengthSquared))
        return hypot(point.x - (start.x + dx * t), point.y - (start.y + dy * t))
    }
}

/// Holding the cursor still charges a Fel Surge; fires once and rearms after moving away.
struct LiveWallpaperDarkPortalDwell {
    private(set) var stillTime: CGFloat = 0
    private(set) var isArmed = true
    private var anchor: CGPoint?
    private var firedAt: CGPoint?

    mutating func advance(cursor: CGPoint?, dt: CGFloat, ready: Bool) -> CGFloat {
        typealias Rules = LiveWallpaperDarkPortalRules
        guard let cursor else {
            anchor = nil
            stillTime = 0
            return 0
        }
        if !isArmed, let firedAt, hypot(cursor.x - firedAt.x, cursor.y - firedAt.y) > Rules.rearmDistance {
            isArmed = true
            self.firedAt = nil
        }
        if let anchor, hypot(cursor.x - anchor.x, cursor.y - anchor.y) <= Rules.dwellTolerance {
            stillTime += dt
        } else {
            anchor = cursor
            stillTime = 0
        }
        guard isArmed, ready else { return 0 }
        return min(1, max(0, (stillTime - Rules.dwellDuration) / Rules.chargeDuration))
    }

    mutating func fire() {
        isArmed = false
        firedAt = anchor
        stillTime = 0
    }
}

/// «Тёмный Портал»: Warcraft Outland Dark Portal live wallpaper with a real-time volumetric Fel vortex
/// shader inside the gothic stone arch, roaring Fel braziers, cascading stone runes, glowing guardian eyes,
/// Outland lightning, and 2.5D parallax mist & embers.
@MainActor
final class LiveWallpaperDarkPortalScene: SKScene, LiveWallpaperSpriteScene {
    private typealias Rules = LiveWallpaperDarkPortalRules

    private(set) var completedUpdateCount: UInt64 = 0
    private(set) var surgeCount = 0
    private(set) var surgeCooldownRemaining: CGFloat = 0
    private(set) var disturbance: CGFloat = 0

    var brazierCount: Int { effects.braziers.count }
    var runeCount: Int { effects.runeNodes.count }
    var eyeCount: Int { effects.eyes.count }
    var portalCenter: CGPoint { layout.portalCenter }

    private var settings: LiveWallpaperSceneSettings
    private var screenFrame: CGRect
    private let cursorProvider: (() -> CGPoint?)?
    private var energy: CGFloat = 0
    private var targetEnergy: CGFloat = 0
    private var lastUpdate: TimeInterval?
    private var elapsed: CGFloat = 0
    private var unit: CGFloat = 1

    private let world = SKNode()
    private let content = SKNode()
    private let foreground = SKNode()
    private var layout = LiveWallpaperDarkPortalLayout()
    private let vortexShader = LiveWallpaperDarkPortalShader.makeVortexShader()
    private let effects = LiveWallpaperDarkPortalEffects()

    private var parallax = CGVector.zero
    private var previousCursor: CGPoint?
    private var cursorSpeed: CGFloat = 0
    private var dwell = LiveWallpaperDarkPortalDwell()
    private var charge: CGFloat = 0
    private var surge: CGFloat = 0
    private var vortexPhase: CGFloat = 0
    private var smoothCursorInfluence: CGFloat = 0

    init(size: CGSize, screenFrame: CGRect, settings: LiveWallpaperSceneSettings, cursorProvider: (() -> CGPoint?)? = nil) {
        self.settings = settings.sanitized
        self.screenFrame = screenFrame
        self.cursorProvider = cursorProvider
        super.init(size: size)
        scaleMode = .resizeFill
        anchorPoint = .zero
        backgroundColor = .black
        addChild(world)
        world.addChild(content)
        addChild(foreground)
        rebuild()
    }

    @available(*, unavailable)
    required init?(coder aDecoder: NSCoder) { fatalError("init(coder:) is not supported") }

    // MARK: LiveWallpaperSpriteScene

    func update(settings next: LiveWallpaperSceneSettings, screenFrame frame: CGRect) {
        let next = next.sanitized
        let needsRebuild = next.density != settings.density || frame.size != screenFrame.size
        settings = next
        screenFrame = frame
        if needsRebuild { rebuild() }
    }

    func setEnergy(_ value: Double) {
        targetEnergy = CGFloat(value.isFinite ? min(1, max(0, value)) : 0)
    }

    func resumeClock() {
        lastUpdate = nil
    }

    func snapshot(in view: SKView) -> CGImage? {
        if elapsed == 0 {
            update(0)
            update(1.0 / 30)
            resumeClock()
        }
        return view.texture(from: self)?.cgImage()
    }

    override func didChangeSize(_ oldSize: CGSize) {
        super.didChangeSize(oldSize)
        guard oldSize != size, oldSize != .zero else { return }
        rebuild()
    }

    override func didFinishUpdate() {
        super.didFinishUpdate()
        completedUpdateCount &+= 1
    }

    // MARK: Building

    private func rebuild() {
        content.removeAllChildren()
        foreground.removeAllChildren()
        guard size.width > 1, size.height > 1 else { return }

        let center = CGPoint(x: size.width / 2, y: size.height / 2)
        world.position = center
        world.setScale(1.022)
        content.position = CGPoint(x: -center.x, y: -center.y)
        foreground.position = .zero

        let built = LiveWallpaperDarkPortalArt.layout(for: size)
        layout = built.layout
        unit = layout.unit

        let backdrop = SKSpriteNode(texture: built.texture, size: layout.backgroundRect.size)
        backdrop.anchorPoint = .zero
        backdrop.position = layout.backgroundRect.origin
        backdrop.zPosition = 0
        content.addChild(backdrop)

        // Real-time volumetric Fel vortex clipped cleanly to the exact semicircular stone arch opening
        let crop = SKCropNode()
        crop.position = layout.portalRect.origin
        crop.zPosition = 2
        let maskSprite = SKSpriteNode(
            texture: LiveWallpaperDarkPortalArt.archMaskTexture(aspectRatio: layout.portalRect.height / max(1, layout.portalRect.width)),
            size: layout.portalRect.size
        )
        maskSprite.anchorPoint = .zero
        crop.maskNode = maskSprite

        let vortex = SKSpriteNode(color: .white, size: layout.portalRect.size)
        vortex.anchorPoint = .zero
        vortex.shader = vortexShader
        crop.addChild(vortex)
        content.addChild(crop)

        effects.build(layout: layout, size: size, density: CGFloat(settings.density), content: content, foreground: foreground)
        previousCursor = nil
        dwell = LiveWallpaperDarkPortalDwell()
    }

    // MARK: Frame Loop

    override func update(_ currentTime: TimeInterval) {
        let dt = CGFloat(min(1.0 / 15, max(0, currentTime - (lastUpdate ?? currentTime))))
        lastUpdate = currentTime
        guard layout.portalRect.width > 1 else { return }

        elapsed += dt
        energy += (targetEnergy - energy) * (1 - exp(-dt * 1.5))
        surgeCooldownRemaining = max(0, surgeCooldownRemaining - dt)
        surge = max(0, surge - dt * 0.42)

        let cursor = settings.cursorMode == .off ? nil : localCursor()
        updateParallax(cursor: cursor, dt: dt)
        let point = cursor.map(worldPoint)
        let previous = previousCursor
        if let point, let previous, dt > 0 {
            let speed = hypot(point.x - previous.x, point.y - previous.y) / dt
            cursorSpeed += (speed - cursorSpeed) * (1 - exp(-dt * 10))
        } else {
            cursorSpeed *= exp(-dt * 6)
        }
        previousCursor = point
        disturbance = Rules.disturbance(speed: cursorSpeed)

        updateSurge(cursor: point, dt: dt)
        updateVortexShader(cursor: point, dt: dt)
        effects.updateBraziers(
            cursor: point, previous: previous, cursorSpeed: cursorSpeed,
            settings: settings, unit: unit, elapsed: elapsed, surge: surge, dt: dt
        )
        effects.updateRunesAndEyes(
            cursor: point, portalCenter: layout.portalCenter, unit: unit,
            elapsed: elapsed, energy: energy, charge: charge, surge: surge, dt: dt
        )
        effects.updateLightning(layout: layout, energy: energy, dt: dt, content: content)
    }

    private func updateParallax(cursor: CGPoint?, dt: CGFloat) {
        var target = CGVector.zero
        if let cursor {
            let amount = CGFloat(settings.parallax) * 10 * unit
            target = CGVector(dx: -(cursor.x / size.width - 0.5) * 2 * amount, dy: -(cursor.y / size.height - 0.5) * 2 * amount)
        }
        let smoothing = 1 - exp(-dt * 3)
        parallax.dx += (target.dx - parallax.dx) * smoothing
        parallax.dy += (target.dy - parallax.dy) * smoothing
        world.position = CGPoint(x: size.width / 2 + parallax.dx, y: size.height / 2 + parallax.dy)
        foreground.position = CGPoint(x: parallax.dx * 1.9, y: parallax.dy * 1.9)
    }

    private func worldPoint(_ point: CGPoint) -> CGPoint {
        let scale = world.xScale
        return CGPoint(
            x: (point.x - world.position.x) / scale + size.width / 2,
            y: (point.y - world.position.y) / scale + size.height / 2
        )
    }

    private func updateVortexShader(cursor: CGPoint?, dt: CGFloat) {
        let activeSurge = min(1, surge + disturbance * 0.22 + charge * 0.3)
        vortexPhase += dt * (0.46 + energy * 0.42 + activeSurge * 0.85)
        vortexShader.uniformNamed(LiveWallpaperDarkPortalShader.phaseName)?.floatValue = Float(vortexPhase)
        vortexShader.uniformNamed(LiveWallpaperDarkPortalShader.energyName)?.floatValue = Float(energy)
        vortexShader.uniformNamed(LiveWallpaperDarkPortalShader.surgeName)?.floatValue = Float(activeSurge)

        var targetInfluence: CGFloat = 0
        if let cursor, settings.cursorMode != .off {
            let u = (cursor.x - layout.portalRect.minX) / max(1, layout.portalRect.width)
            let v = (cursor.y - layout.portalRect.minY) / max(1, layout.portalRect.height)
            let dist = hypot(cursor.x - layout.portalCenter.x, cursor.y - layout.portalCenter.y)
            targetInfluence = max(0, 1 - dist / (320 * unit)) * CGFloat(settings.cursorStrength) * 0.65
            vortexShader.uniformNamed(LiveWallpaperDarkPortalShader.cursorName)?.vectorFloat2Value =
                SIMD2(Float(min(1.4, max(-0.4, u))), Float(min(1.4, max(-0.4, v))))
        }
        smoothCursorInfluence += (targetInfluence - smoothCursorInfluence) * (1 - exp(-dt * 3.5))
        vortexShader.uniformNamed(LiveWallpaperDarkPortalShader.cursorStrengthName)?.floatValue = Float(smoothCursorInfluence)
    }

    private func updateSurge(cursor: CGPoint?, dt: CGFloat) {
        charge = dwell.advance(cursor: cursor, dt: dt, ready: surgeCooldownRemaining == 0)
        effects.updateSummoningCircle(cursor: cursor, charge: charge, unit: unit, dt: dt)
        guard let cursor, charge >= 1 else { return }
        dwell.fire()
        surgeCount += 1
        surgeCooldownRemaining = Rules.surgeCooldown
        surge = 1
        effects.triggerFelSurge(at: cursor, layout: layout, in: content)
    }

    private func localCursor() -> CGPoint? {
        if let cursorProvider { return cursorProvider() }
        let location = NSEvent.mouseLocation
        guard screenFrame.contains(location) else { return nil }
        return CGPoint(x: location.x - screenFrame.minX, y: location.y - screenFrame.minY)
    }
}
