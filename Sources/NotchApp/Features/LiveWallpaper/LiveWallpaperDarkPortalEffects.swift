import AppKit
import SpriteKit

/// Dynamic Warcraft Dark Portal effects: 4 roaring Fel braziers, 26 cascading pillar/arch runes,
/// glowing demonic keystone & hooded guardian eyes, Outland storm lightning, rolling mist,
/// rising Fel embers, and an interactive Fel Summoning Circle + shockwave.
@MainActor
final class LiveWallpaperDarkPortalEffects {
    @MainActor
    final class Brazier {
        let spec: LiveWallpaperDarkPortalLayout.BrazierSpec
        let fireSprite = SKSpriteNode(color: .white, size: .zero)
        let fireShader: SKShader
        let bowlGlow = SKSpriteNode(texture: LiveWallpaperCogitatorArt.glow)
        let haloGlow = SKSpriteNode(texture: LiveWallpaperCogitatorArt.glow)
        let phase = CGFloat.random(in: 0...100)
        var firePhase: CGFloat = CGFloat.random(in: 0...40)
        var lean: CGFloat = 0
        var flare: CGFloat = 0
        var smoothFlare: CGFloat = 0

        init(_ spec: LiveWallpaperDarkPortalLayout.BrazierSpec, seed: Float) {
            self.spec = spec
            self.fireShader = LiveWallpaperDarkPortalShader.makeFelFireShader(seed: seed)
        }
    }

    @MainActor
    final class Eye {
        let spec: LiveWallpaperDarkPortalLayout.EyeSpec
        let glow = SKSpriteNode(texture: LiveWallpaperCogitatorArt.glow)
        let core = SKSpriteNode(texture: LiveWallpaperCogitatorArt.glow)
        var heat: CGFloat = 0.45

        init(_ spec: LiveWallpaperDarkPortalLayout.EyeSpec) { self.spec = spec }
    }

    private(set) var braziers: [Brazier] = []
    private(set) var eyes: [Eye] = []
    private(set) var runeNodes: [(node: SKSpriteNode, spec: LiveWallpaperDarkPortalLayout.RuneSpec)] = []

    private let portalSpill = SKSpriteNode(texture: LiveWallpaperCogitatorArt.glow)
    private let stairSpill = SKSpriteNode(texture: LiveWallpaperCogitatorArt.glow)
    private let skyFlash = SKSpriteNode(texture: LiveWallpaperCogitatorArt.glow)
    private let chargeOuter = SKShapeNode()
    private let chargeHex = SKShapeNode()
    private let chargeArc = SKShapeNode()

    private var lightningIn: CGFloat = 5.5

    var brazierCenters: [CGPoint] { braziers.map(\.spec.center) }

    func build(
        layout: LiveWallpaperDarkPortalLayout,
        size: CGSize,
        density: CGFloat,
        content: SKNode,
        foreground: SKNode
    ) {
        braziers.removeAll()
        eyes.removeAll()
        runeNodes.removeAll()
        let unit = layout.unit

        // Atmospheric smoky emerald Fel spill from the Dark Portal onto the cracked staircase
        portalSpill.size = CGSize(width: layout.portalRect.width * 3.0, height: layout.portalRect.height * 1.9)
        portalSpill.position = layout.portalCenter
        portalSpill.color = NSColor(red: 0.12, green: 0.72, blue: 0.24, alpha: 1)
        attach(portalSpill, to: content, z: 3, tinted: true)

        stairSpill.size = CGSize(width: layout.portalRect.width * 2.6, height: layout.portalRect.height * 0.68)
        stairSpill.position = CGPoint(x: layout.portalCenter.x, y: layout.portalRect.minY - 10 * unit)
        stairSpill.color = NSColor(red: 0.16, green: 0.74, blue: 0.22, alpha: 1)
        attach(stairSpill, to: content, z: 3, tinted: true)

        // Distant Outland sky lightning glow flash
        skyFlash.size = CGSize(width: size.width * 0.9, height: size.height * 0.65)
        skyFlash.position = CGPoint(x: layout.portalCenter.x, y: layout.portalRect.maxY + 80 * unit)
        skyFlash.color = NSColor(red: 0.42, green: 0.78, blue: 0.45, alpha: 1)
        skyFlash.alpha = 0
        attach(skyFlash, to: content, z: 1, tinted: true)

        // Carved pillar & arch runes pulsing upward with muted sinister Fel energy
        for spec in layout.runes {
            let node = SKSpriteNode(texture: LiveWallpaperCogitatorArt.glow, size: CGSize(width: 14 * unit, height: 22 * unit))
            node.position = spec.point
            node.color = NSColor(red: 0.20, green: 0.78, blue: 0.26, alpha: 1)
            attach(node, to: content, z: 4, tinted: true)
            runeNodes.append((node, spec))
        }

        // 6 heavy iron braziers driven by smoky turbulent Fel fire shader
        for (index, spec) in layout.braziers.enumerated() {
            let b = Brazier(spec, seed: Float(index + 1) * 3.7)
            let s = spec.scale * unit

            b.haloGlow.size = CGSize(width: 240 * s, height: 200 * s)
            b.haloGlow.position = CGPoint(x: spec.center.x, y: spec.center.y + 34 * s)
            b.haloGlow.color = NSColor(red: 0.12, green: 0.68, blue: 0.20, alpha: 1)
            attach(b.haloGlow, to: content, z: 4, tinted: true)

            b.bowlGlow.size = CGSize(width: spec.width * 1.1, height: 24 * s)
            b.bowlGlow.position = CGPoint(x: spec.center.x, y: spec.center.y + 1 * s)
            b.bowlGlow.color = NSColor(red: 0.44, green: 0.84, blue: 0.26, alpha: 1)
            attach(b.bowlGlow, to: content, z: 5, tinted: true)

            b.fireSprite.anchorPoint = CGPoint(x: 0.5, y: 0.04)
            b.fireSprite.size = CGSize(width: spec.width * 1.22, height: 108 * s)
            b.fireSprite.position = CGPoint(x: spec.center.x, y: spec.center.y - 4 * s)
            b.fireSprite.shader = b.fireShader
            b.fireSprite.blendMode = .add
            b.fireSprite.zPosition = 6
            content.addChild(b.fireSprite)

            let smoke = Self.brazierSmoke(unit: unit, scale: spec.scale)
            smoke.position = CGPoint(x: spec.center.x, y: spec.center.y + 56 * s)
            smoke.zPosition = 5
            smoke.targetNode = content
            content.addChild(smoke)
            smoke.advanceSimulationTime(6)

            let sparks = Self.brazierEmbers(unit: unit, scale: spec.scale, density: density)
            sparks.position = CGPoint(x: spec.center.x, y: spec.center.y + 16 * s)
            sparks.zPosition = 7
            sparks.targetNode = content
            content.addChild(sparks)
            sparks.advanceSimulationTime(5)

            braziers.append(b)
        }

        // Winged skull keystone & hooded guardian statue eyes
        for spec in layout.eyes {
            let eye = Eye(spec)
            eye.glow.size = CGSize(width: spec.radius * 7.5, height: spec.radius * 7.5)
            eye.glow.color = spec.isKeystone
                ? NSColor(red: 0.38, green: 1, blue: 0.25, alpha: 1)
                : NSColor(red: 0.28, green: 0.98, blue: 0.48, alpha: 1)
            eye.glow.position = spec.center
            attach(eye.glow, to: content, z: 7, tinted: true)

            eye.core.size = CGSize(width: spec.radius * 1.4, height: spec.radius * 1.4)
            eye.core.color = NSColor(red: 0.88, green: 1, blue: 0.78, alpha: 1)
            eye.core.position = spec.center
            attach(eye.core, to: content, z: 8, tinted: true)
            eyes.append(eye)
        }

        // Low drifting Outland mist rolling across the Stair of Destiny
        let mist = Self.groundMist(size: size, unit: unit, density: density)
        mist.position = CGPoint(x: size.width / 2, y: size.height * 0.14)
        mist.zPosition = 8
        mist.targetNode = foreground
        foreground.addChild(mist)
        mist.advanceSimulationTime(16)

        // Foreground rising Fel embers & Outland ash (2.5D parallax depth!)
        let embers = Self.ambientEmbers(size: size, unit: unit, density: density)
        embers.position = CGPoint(x: size.width / 2, y: size.height * 0.35)
        embers.zPosition = 10
        embers.targetNode = foreground
        foreground.addChild(embers)
        embers.advanceSimulationTime(14)

        // Interactive Fel Summoning Circle around resting cursor
        chargeOuter.path = Self.runeCirclePath(radius: 36 * unit)
        chargeOuter.strokeColor = NSColor(red: 0.45, green: 1, blue: 0.32, alpha: 1)
        chargeOuter.lineWidth = 1.8 * unit
        chargeOuter.glowWidth = 2.6 * unit
        chargeOuter.zPosition = 12
        chargeOuter.alpha = 0

        chargeHex.path = Self.hexagramPath(radius: 26 * unit)
        chargeHex.strokeColor = NSColor(red: 0.78, green: 1, blue: 0.52, alpha: 0.85)
        chargeHex.lineWidth = 1.2 * unit
        chargeHex.zPosition = 12
        chargeHex.alpha = 0

        chargeArc.strokeColor = NSColor(red: 0.85, green: 1, blue: 0.65, alpha: 1)
        chargeArc.lineWidth = 2.6 * unit
        chargeArc.lineCap = .round
        chargeArc.zPosition = 12
        for node in [chargeOuter, chargeHex, chargeArc] {
            node.removeFromParent()
            content.addChild(node)
        }
    }

    func updateBraziers(
        cursor: CGPoint?,
        previous: CGPoint?,
        cursorSpeed: CGFloat,
        settings: LiveWallpaperSceneSettings,
        unit: CGFloat,
        elapsed: CGFloat,
        surge: CGFloat,
        dt: CGFloat
    ) {
        let strength = CGFloat(settings.cursorStrength)
        let velocity: CGVector = {
            guard let cursor, let previous, dt > 0 else { return .zero }
            return CGVector(dx: (cursor.x - previous.x) / dt, dy: (cursor.y - previous.y) / dt)
        }()

        for b in braziers {
            var wind: CGFloat = 0
            var near: CGFloat = 0
            if let cursor {
                let d = hypot(cursor.x - b.spec.center.x, cursor.y - b.spec.center.y)
                let falloff = max(0, 1 - d / (170 * unit))
                near = max(0, 1 - d / (95 * unit))
                switch settings.cursorMode {
                case .repel: wind = max(-1, min(1, velocity.dx / 2_600)) * falloff * strength * 0.55
                case .attract: wind = (cursor.x > b.spec.center.x ? -1 : 1) * falloff * strength * 0.25
                case .off: break
                }
                if cursorSpeed > 1_100, let previous,
                   LiveWallpaperDarkPortalRules.distance(from: b.spec.center, toSegment: previous, cursor) < 48 * unit {
                    b.flare = min(0.6, b.flare + 0.22)
                }
            }
            b.lean += (wind - b.lean) * (1 - exp(-dt * 2.2))
            b.flare = max(0, b.flare - dt * 0.65)
            let targetFlare = min(1, b.flare + surge * 0.65 + near * 0.14)
            b.smoothFlare += (targetFlare - b.smoothFlare) * (1 - exp(-dt * 3.0))
            b.firePhase += dt * (1.75 + b.smoothFlare * 0.65)

            let t = elapsed * 7.2 + b.phase
            let flicker = 0.90 + 0.06 * sin(t) + 0.04 * sin(t * 2.3 + 1.3)
            let boost = 1 + b.smoothFlare * 0.35

            b.fireShader.uniformNamed(LiveWallpaperDarkPortalShader.phaseName)?.floatValue = Float(b.firePhase)
            b.fireShader.uniformNamed(LiveWallpaperDarkPortalShader.windName)?.floatValue = Float(b.lean)
            b.fireShader.uniformNamed(LiveWallpaperDarkPortalShader.flareName)?.floatValue = Float(b.smoothFlare)
            b.fireSprite.yScale = 1 + b.smoothFlare * 0.12

            b.bowlGlow.alpha = min(0.78, (0.34 + 0.10 * flicker) * boost)
            b.haloGlow.alpha = min(0.54, (0.14 + 0.05 * flicker) * boost)
        }
    }

    func updateRunesAndEyes(
        cursor: CGPoint?,
        portalCenter: CGPoint,
        unit: CGFloat,
        elapsed: CGFloat,
        energy: CGFloat,
        charge: CGFloat,
        surge: CGFloat,
        dt: CGFloat
    ) {
        // Upward cascading Fel energy wave along all 26 carved stone runes
        for entry in runeNodes {
            let wave = 0.5 + 0.5 * sin(elapsed * (2.2 + energy * 1.8) - entry.spec.elevation * 5.2 + entry.spec.phase * 0.3)
            var proximity: CGFloat = 0
            if let cursor {
                proximity = max(0, 1 - hypot(cursor.x - entry.spec.point.x, cursor.y - entry.spec.point.y) / (150 * unit))
            }
            let alpha = min(0.85, 0.09 + wave * 0.34 + proximity * 0.42 + surge * 0.52 + energy * 0.10)
            entry.node.alpha = alpha
            entry.node.setScale(0.72 + wave * 0.30 + surge * 0.32)
        }

        // Portal & Stair of Destiny ambient smoky emerald bounce lighting
        let breathe = 0.5 + 0.5 * sin(elapsed * 2.1)
        portalSpill.alpha = 0.17 + breathe * 0.06 + energy * 0.10 + surge * 0.24
        stairSpill.alpha = 0.15 + breathe * 0.05 + energy * 0.08 + surge * 0.20

        // Guardian statues & keystone skull eyes
        let nearPortal = cursor.map { hypot($0.x - portalCenter.x, $0.y - portalCenter.y) < 260 * unit } ?? false
        for eye in eyes {
            var targetHeat: CGFloat = (eye.spec.isKeystone ? 0.62 : 0.42) + energy * 0.22 + surge * 0.75
            if let cursor {
                let d = hypot(cursor.x - eye.spec.center.x, cursor.y - eye.spec.center.y)
                targetHeat += max(0, 1 - d / (280 * unit)) * 0.42
            }
            if eye.spec.isKeystone { targetHeat += charge * 0.55 + (nearPortal ? 0.18 : 0) }
            eye.heat += (targetHeat - eye.heat) * (1 - exp(-dt * 5))
            let gaze = LiveWallpaperDarkPortalRules.gaze(eye: eye.spec.center, cursor: cursor, radius: eye.spec.radius)
            let pos = CGPoint(x: eye.spec.center.x + gaze.dx, y: eye.spec.center.y + gaze.dy)
            let flicker = 0.92 + 0.08 * sin(elapsed * 19 + eye.spec.center.x)
            eye.core.position = pos
            eye.core.alpha = min(1, eye.heat * 1.15)
            eye.core.setScale(0.88 + eye.heat * 0.22)
            eye.glow.position = pos
            eye.glow.alpha = min(1, eye.heat * 0.72 * flicker)
            eye.glow.setScale(0.85 + eye.heat * 0.42)
        }
    }

    func updateLightning(layout: LiveWallpaperDarkPortalLayout, energy: CGFloat, dt: CGFloat, content: SKNode) {
        lightningIn -= dt
        guard lightningIn <= 0, let zone = layout.lightningZones.randomElement() else { return }
        lightningIn = .random(in: 5.5...13.0) / (1 + energy * 0.9)
        strikeLightning(from: zone.start, to: zone.end, unit: layout.unit, in: content)
    }

    func updateSummoningCircle(cursor: CGPoint?, charge: CGFloat, unit: CGFloat, dt: CGFloat) {
        if let cursor, charge > 0 {
            chargeOuter.position = cursor
            chargeHex.position = cursor
            chargeArc.position = cursor
            let alpha = min(1, charge * 1.6)
            chargeOuter.alpha = alpha
            chargeHex.alpha = alpha * 0.88
            chargeOuter.setScale(0.72 + charge * 0.28)
            chargeHex.setScale(0.76 + charge * 0.24)
            chargeOuter.zRotation -= dt * (0.85 + charge * 3.2)
            chargeHex.zRotation += dt * (1.2 + charge * 3.8)
            let arc = CGMutablePath()
            arc.addArc(center: .zero, radius: 44 * unit, startAngle: .pi / 2, endAngle: .pi / 2 - charge * 2 * .pi, clockwise: true)
            chargeArc.path = arc
            chargeArc.alpha = 1
        } else {
            chargeOuter.alpha = max(0, chargeOuter.alpha - dt * 3.2)
            chargeHex.alpha = max(0, chargeHex.alpha - dt * 3.2)
            chargeArc.alpha = max(0, chargeArc.alpha - dt * 3.2)
        }
    }

    func triggerFelSurge(at point: CGPoint, layout: LiveWallpaperDarkPortalLayout, in content: SKNode) {
        let unit = layout.unit
        let ring = SKSpriteNode(texture: LiveWallpaperCogitatorArt.ring, size: CGSize(width: 48 * unit, height: 48 * unit))
        ring.position = point
        ring.zPosition = 11
        ring.color = NSColor(red: 0.42, green: 1, blue: 0.28, alpha: 1)
        ring.colorBlendFactor = 1
        ring.blendMode = .add
        content.addChild(ring)
        let grow = SKAction.scale(to: 18, duration: 1.5)
        grow.timingMode = .easeOut
        ring.run(.sequence([.group([grow, .fadeOut(withDuration: 1.5)]), .removeFromParent()]))

        burstEmbers(at: point, count: 44, unit: unit, in: content)
        if let zone = layout.lightningZones.randomElement() {
            strikeLightning(from: zone.start, to: zone.end, unit: unit, in: content)
        }
    }

    func strikeLightning(from start: CGPoint, to end: CGPoint, unit: CGFloat, in content: SKNode) {
        let bolt = SKShapeNode()
        bolt.path = Self.jaggedBoltPath(from: start, to: end, spread: 34 * unit)
        bolt.strokeColor = NSColor(red: 0.72, green: 1, blue: 0.65, alpha: 0.92)
        bolt.lineWidth = max(1.2, 2.0 * unit)
        bolt.glowWidth = 5 * unit
        bolt.blendMode = .add
        bolt.zPosition = 2
        content.addChild(bolt)
        bolt.run(.sequence([
            .fadeAlpha(to: 0.2, duration: 0.06),
            .fadeAlpha(to: 0.95, duration: 0.05),
            .fadeOut(withDuration: 0.22),
            .removeFromParent()
        ]))

        skyFlash.position = CGPoint(x: (start.x + end.x) / 2, y: (start.y + end.y) / 2)
        skyFlash.removeAllActions()
        skyFlash.alpha = 0.24
        skyFlash.run(.fadeOut(withDuration: 0.35))
    }

    func burstEmbers(at point: CGPoint, count: Int, unit: CGFloat, in content: SKNode) {
        let emitter = SKEmitterNode()
        emitter.particleTexture = LiveWallpaperDarkPortalArt.ember
        emitter.particleBirthRate = 380
        emitter.numParticlesToEmit = count
        emitter.particleLifetime = 1.1
        emitter.particleLifetimeRange = 0.5
        emitter.particleSpeed = 160 * unit
        emitter.particleSpeedRange = 120 * unit
        emitter.emissionAngle = .pi / 2
        emitter.emissionAngleRange = .pi * 2
        emitter.yAcceleration = 45 * unit
        emitter.particleScale = 0.22 * unit
        emitter.particleScaleRange = 0.14 * unit
        emitter.particleColor = NSColor(red: 0.55, green: 1, blue: 0.3, alpha: 1)
        emitter.particleColorBlendFactor = 1
        emitter.particleBlendMode = .add
        emitter.particleAlphaSpeed = -0.9
        emitter.position = point
        emitter.zPosition = 9
        emitter.targetNode = content
        content.addChild(emitter)
        emitter.run(.sequence([.wait(forDuration: 2.0), .removeFromParent()]))
    }

    private func attach(_ sprite: SKSpriteNode, to parent: SKNode, z: CGFloat, tinted: Bool) {
        sprite.removeFromParent()
        sprite.zPosition = z
        if tinted {
            sprite.colorBlendFactor = 1
            sprite.blendMode = .add
        }
        parent.addChild(sprite)
    }

    // MARK: Particle Emitters & Paths

    private static func brazierSmoke(unit: CGFloat, scale: CGFloat) -> SKEmitterNode {
        let smoke = SKEmitterNode()
        smoke.particleTexture = LiveWallpaperCogitatorArt.smoke
        smoke.particleBirthRate = 2.6
        smoke.particleLifetime = 6.2
        smoke.particleSpeed = 24 * unit * scale
        smoke.particleSpeedRange = 9 * unit
        smoke.emissionAngle = .pi / 2
        smoke.emissionAngleRange = 0.32
        smoke.xAcceleration = 2.2 * unit
        smoke.particleAlpha = 0.14
        smoke.particleAlphaSpeed = -0.022
        smoke.particleScale = 0.28 * unit * scale
        smoke.particleScaleSpeed = 0.16 * unit * scale
        smoke.particleRotationRange = .pi * 2
        smoke.particleRotationSpeed = 0.22
        smoke.particleColor = NSColor(red: 0.12, green: 0.18, blue: 0.13, alpha: 1)
        smoke.particleColorBlendFactor = 1
        return smoke
    }

    private static func brazierEmbers(unit: CGFloat, scale: CGFloat, density: CGFloat) -> SKEmitterNode {
        let e = SKEmitterNode()
        e.particleTexture = LiveWallpaperDarkPortalArt.ember
        e.particleBirthRate = 3.5 * max(0.5, density)
        e.particleLifetime = 3.4
        e.particleLifetimeRange = 1.4
        e.particlePositionRange = CGVector(dx: 38 * unit * scale, dy: 8 * unit)
        e.particleSpeed = 48 * unit * scale
        e.particleSpeedRange = 26 * unit
        e.emissionAngle = .pi / 2
        e.emissionAngleRange = 0.55
        e.yAcceleration = 18 * unit
        e.xAcceleration = 4 * unit
        e.particleScale = 0.15 * unit * scale
        e.particleScaleRange = 0.08 * unit
        e.particleColor = NSColor(red: 0.62, green: 1, blue: 0.32, alpha: 1)
        e.particleColorBlendFactor = 1
        e.particleBlendMode = .add
        e.particleAlpha = 0.9
        e.particleAlphaSpeed = -0.26
        return e
    }

    private static func groundMist(size: CGSize, unit: CGFloat, density: CGFloat) -> SKEmitterNode {
        let mist = SKEmitterNode()
        mist.particleTexture = LiveWallpaperDarkPortalArt.mist
        mist.particleBirthRate = 1.8 * max(0.5, density)
        mist.particleLifetime = 16
        mist.particlePositionRange = CGVector(dx: size.width * 1.1, dy: size.height * 0.22)
        mist.particleSpeed = 14 * unit
        mist.particleSpeedRange = 8 * unit
        mist.emissionAngle = 0.08
        mist.emissionAngleRange = 0.22
        mist.particleScale = 1.6 * unit
        mist.particleScaleRange = 0.6 * unit
        mist.particleScaleSpeed = 0.04 * unit
        mist.particleColor = NSColor(red: 0.18, green: 0.42, blue: 0.28, alpha: 1)
        mist.particleColorBlendFactor = 1
        mist.particleAlpha = 0
        mist.particleAlphaSequence = SKKeyframeSequence(
            keyframeValues: [0, 0.11, 0.11, 0].map(NSNumber.init(value:)),
            times: [0, 0.25, 0.75, 1]
        )
        return mist
    }

    private static func ambientEmbers(size: CGSize, unit: CGFloat, density: CGFloat) -> SKEmitterNode {
        let embers = SKEmitterNode()
        embers.particleTexture = LiveWallpaperDarkPortalArt.ember
        embers.particleBirthRate = 9 * density * max(1, size.width / 1_728)
        embers.particleLifetime = 11
        embers.particleLifetimeRange = 4
        embers.particlePositionRange = CGVector(dx: size.width, dy: size.height * 0.9)
        embers.particleSpeed = 24 * unit
        embers.particleSpeedRange = 16 * unit
        embers.emissionAngle = .pi / 2 + 0.12
        embers.emissionAngleRange = 0.65
        embers.yAcceleration = 6 * unit
        embers.particleScale = 0.14 * unit
        embers.particleScaleRange = 0.09 * unit
        embers.particleColor = NSColor(red: 0.56, green: 1, blue: 0.34, alpha: 1)
        embers.particleColorBlendFactor = 1
        embers.particleBlendMode = .add
        embers.particleAlpha = 0
        embers.particleAlphaSequence = SKKeyframeSequence(
            keyframeValues: [0, 0.72, 0.62, 0].map(NSNumber.init(value:)),
            times: [0, 0.18, 0.78, 1]
        )
        return embers
    }

    private static func runeCirclePath(radius: CGFloat) -> CGPath {
        let path = CGMutablePath()
        path.addEllipse(in: CGRect(x: -radius, y: -radius, width: radius * 2, height: radius * 2))
        let inner = radius * 0.82
        path.addEllipse(in: CGRect(x: -inner, y: -inner, width: inner * 2, height: inner * 2))
        for index in 0..<12 {
            let a = CGFloat(index) * .pi / 6
            path.move(to: CGPoint(x: cos(a) * inner, y: sin(a) * inner))
            path.addLine(to: CGPoint(x: cos(a) * radius, y: sin(a) * radius))
        }
        return path
    }

    private static func hexagramPath(radius: CGFloat) -> CGPath {
        let path = CGMutablePath()
        for phase in [CGFloat(0), .pi / 3] {
            for index in 0..<3 {
                let a = phase + CGFloat(index) * 2 * .pi / 3
                let pt = CGPoint(x: cos(a) * radius, y: sin(a) * radius)
                if index == 0 { path.move(to: pt) } else { path.addLine(to: pt) }
            }
            path.closeSubpath()
        }
        return path
    }

    private static func jaggedBoltPath(from start: CGPoint, to end: CGPoint, spread: CGFloat) -> CGPath {
        let path = CGMutablePath()
        let segments = 9
        path.move(to: start)
        for step in 1..<segments {
            let t = CGFloat(step) / CGFloat(segments)
            let jitter = (1 - abs(t - 0.5) * 1.4) * spread
            let x = start.x + (end.x - start.x) * t + CGFloat.random(in: -jitter...jitter)
            let y = start.y + (end.y - start.y) * t + CGFloat.random(in: -jitter * 0.35...jitter * 0.35)
            path.addLine(to: CGPoint(x: x, y: y))
        }
        path.addLine(to: end)
        return path
    }
}
