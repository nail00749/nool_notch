import AppKit
import SpriteKit

/// Atmospheric and interactive shrine effects: flickering candles, hanging incense censers,
/// tracking crimson bionic eyes, status lamps, auspex dish, sparks, dust motes, and Mechanicus rites.
@MainActor
final class LiveWallpaperCogitatorEffects {
    @MainActor
    final class Candle {
        let tip: CGPoint
        let height: CGFloat
        let flame = SKSpriteNode(texture: LiveWallpaperCogitatorArt.flame)
        let glow = SKSpriteNode(texture: LiveWallpaperCogitatorArt.glow)
        let waxBounce = SKSpriteNode(texture: LiveWallpaperCogitatorArt.glow)
        var smoke: SKEmitterNode?
        let phase = CGFloat.random(in: 0...100)
        var isLit = true
        var relightIn: CGFloat = 0
        var light: CGFloat = 1
        var lean: CGFloat = 0

        init(tip: CGPoint, height: CGFloat) {
            self.tip = tip
            self.height = height
        }
    }

    @MainActor
    final class Eye {
        let spec: LiveWallpaperShrineLayout.Eye
        let glow = SKSpriteNode(texture: LiveWallpaperCogitatorArt.glow)
        let iris = SKSpriteNode(texture: LiveWallpaperCogitatorArt.glow)
        let core = SKSpriteNode(texture: LiveWallpaperCogitatorArt.glow)
        var heat: CGFloat = 0.6

        init(_ spec: LiveWallpaperShrineLayout.Eye) { self.spec = spec }
    }

    private(set) var candles: [Candle] = []
    private(set) var eyes: [Eye] = []
    private var lamps: [(node: SKSpriteNode, rate: CGFloat, phase: CGFloat)] = []
    private var censerGlows: [SKSpriteNode] = []
    private let altarGlow = SKSpriteNode(texture: LiveWallpaperCogitatorArt.glow)
    private let dishGlow = SKSpriteNode(texture: LiveWallpaperCogitatorArt.glow)
    private let dishSweep = SKSpriteNode(texture: LiveWallpaperCogitatorArt.cone)
    private let chargeOuter = SKShapeNode()
    private let chargeInner = SKShapeNode()
    private let chargeArc = SKShapeNode()

    private var sparkIn: CGFloat = 3
    private var blinkIn: CGFloat = 6
    private var blink: CGFloat = 0

    var litCandleCount: Int { candles.filter(\.isLit).count }
    var candleTips: [CGPoint] { candles.map(\.tip) }

    func build(
        layout: LiveWallpaperShrineLayout,
        size: CGSize,
        density: CGFloat,
        content: SKNode,
        foreground: SKNode
    ) {
        candles.removeAll()
        eyes.removeAll()
        lamps.removeAll()
        censerGlows.removeAll()
        let unit = layout.unit

        // Warm ambient candlelight pool bathing the central bronze console & Opus Machina plinth
        altarGlow.size = CGSize(width: 960 * unit, height: 520 * unit)
        altarGlow.position = CGPoint(x: layout.dish.center.x, y: layout.dish.center.y + 40 * unit)
        altarGlow.color = NSColor(red: 1, green: 0.56, blue: 0.18, alpha: 1)
        attach(altarGlow, to: content, z: 1, tinted: true)

        // Subtle hardware indicator LEDs along bezels and keyboard deck
        for lamp in layout.lamps {
            let node = SKSpriteNode(texture: LiveWallpaperCogitatorArt.glow, size: CGSize(width: 14 * unit, height: 14 * unit))
            node.position = lamp.point
            node.color = lamp.red ? NSColor(red: 1, green: 0.12, blue: 0.05, alpha: 1) : NSColor(red: 0.25, green: 1, blue: 0.45, alpha: 1)
            attach(node, to: content, z: 4, tinted: true)
            lamps.append((node, .random(in: 0.5...2.2), .random(in: 0...6)))
        }

        // Central round auspex scope dial directly above the brass keyboard
        dishGlow.size = CGSize(width: layout.dish.radius * 2.5, height: layout.dish.radius * 2.5)
        dishGlow.position = layout.dish.center
        dishGlow.color = NSColor(red: 0.2, green: 0.98, blue: 0.42, alpha: 1)
        attach(dishGlow, to: content, z: 4, tinted: true)
        dishSweep.anchorPoint = CGPoint(x: 0, y: 0.5)
        dishSweep.size = CGSize(width: layout.dish.radius * 0.9, height: layout.dish.radius * 0.46)
        dishSweep.position = layout.dish.center
        dishSweep.color = dishGlow.color
        dishSweep.alpha = 0.72
        attach(dishSweep, to: content, z: 4, tinted: true)

        // Hanging gothic iron incense censers: smoldering coals + continuous curling incense smoke
        for point in layout.censers {
            let ember = SKSpriteNode(texture: LiveWallpaperCogitatorArt.glow, size: CGSize(width: 62 * unit, height: 36 * unit))
            ember.position = point
            ember.color = NSColor(red: 1, green: 0.36, blue: 0.08, alpha: 1)
            attach(ember, to: content, z: 4, tinted: true)
            censerGlows.append(ember)

            let incense = Self.incenseSmoke(unit: unit, density: density)
            incense.position = CGPoint(x: point.x, y: point.y + 8 * unit)
            incense.zPosition = 8
            incense.targetNode = content
            content.addChild(incense)
            incense.advanceSimulationTime(9)
        }

        // Altar candles: realistic multi-layered flames, warm bounce light, and curling wisps
        for (index, spec) in layout.candles.enumerated() {
            let candle = Candle(tip: spec.tip, height: spec.height)
            let scaleBoost = max(0.75, min(1.22, spec.height / (55 * unit)))
            candle.flame.anchorPoint = CGPoint(x: 0.5, y: 0.08)
            candle.flame.size = CGSize(width: 14 * unit * scaleBoost, height: 34 * unit * scaleBoost)
            candle.flame.position = spec.tip
            candle.flame.blendMode = .add
            candle.flame.zPosition = 6
            content.addChild(candle.flame)

            let reach = (78 + spec.height / max(0.25, unit) * 0.85) * unit
            candle.glow.size = CGSize(width: reach * 2, height: reach * 2)
            candle.glow.position = CGPoint(x: spec.tip.x, y: spec.tip.y + 12 * unit)
            candle.glow.color = NSColor(red: 1, green: 0.58, blue: 0.2, alpha: 1)
            attach(candle.glow, to: content, z: 5, tinted: true)

            candle.waxBounce.size = CGSize(width: 34 * unit * scaleBoost, height: 24 * unit * scaleBoost)
            candle.waxBounce.position = CGPoint(x: spec.tip.x, y: spec.tip.y - 4 * unit)
            candle.waxBounce.color = NSColor(red: 1, green: 0.72, blue: 0.34, alpha: 1)
            attach(candle.waxBounce, to: content, z: 5, tinted: true)

            if index < 3 {
                let wisp = Self.wisp(unit: unit)
                wisp.position = CGPoint(x: spec.tip.x, y: spec.tip.y + 28 * unit)
                wisp.zPosition = 9
                wisp.targetNode = content
                content.addChild(wisp)
                wisp.advanceSimulationTime(6)
                candle.smoke = wisp
            }
            candles.append(candle)
        }

        // Bionic skull optics: deep atmospheric red bloom + sharp ruby iris + pinpoint core
        for spec in layout.eyes {
            let eye = Eye(spec)
            eye.glow.size = CGSize(width: spec.radius * 7.5, height: spec.radius * 7.5)
            eye.glow.color = NSColor(red: 0.95, green: 0.05, blue: 0.02, alpha: 1)
            eye.glow.position = spec.center
            attach(eye.glow, to: content, z: 7, tinted: true)

            eye.iris.size = CGSize(width: spec.radius * 2.2, height: spec.radius * 2.2)
            eye.iris.color = NSColor(red: 1, green: 0.16, blue: 0.08, alpha: 1)
            eye.iris.position = spec.center
            attach(eye.iris, to: content, z: 8, tinted: true)

            eye.core.size = CGSize(width: spec.radius * 0.95, height: spec.radius * 0.95)
            eye.core.color = NSColor(red: 1, green: 0.78, blue: 0.65, alpha: 1)
            eye.core.position = spec.center
            attach(eye.core, to: content, z: 8, tinted: true)
            eyes.append(eye)
        }

        // Foreground cathedral dust motes & occasional warm embers (separate layer for 2.5D parallax!)
        let dust = Self.dust(size: size, unit: unit, density: density)
        dust.position = CGPoint(x: size.width / 2, y: size.height / 2)
        dust.zPosition = 10
        dust.targetNode = foreground
        foreground.addChild(dust)
        dust.advanceSimulationTime(14)

        // Interactive Opus Machina dwell rite sigil
        chargeOuter.path = Self.cogPath(radius: 34 * unit)
        chargeOuter.strokeColor = NSColor(red: 0.92, green: 0.74, blue: 0.36, alpha: 1)
        chargeOuter.lineWidth = 2.0 * unit
        chargeOuter.glowWidth = 2.5 * unit
        chargeOuter.zPosition = 12
        chargeOuter.alpha = 0

        chargeInner.path = Self.innerSigilPath(radius: 22 * unit)
        chargeInner.strokeColor = NSColor(red: 0.25, green: 0.96, blue: 0.48, alpha: 0.85)
        chargeInner.lineWidth = 1.2 * unit
        chargeInner.zPosition = 12
        chargeInner.alpha = 0

        chargeArc.strokeColor = NSColor(red: 0.35, green: 1, blue: 0.55, alpha: 1)
        chargeArc.lineWidth = 2.6 * unit
        chargeArc.lineCap = .round
        chargeArc.zPosition = 12
        for node in [chargeOuter, chargeInner, chargeArc] {
            node.removeFromParent()
            content.addChild(node)
        }
    }

    func updateRiteSigil(cursor: CGPoint?, charge: CGFloat, unit: CGFloat, dt: CGFloat) {
        if let cursor, charge > 0 {
            chargeOuter.position = cursor
            chargeInner.position = cursor
            chargeArc.position = cursor
            let alpha = min(1, charge * 1.6)
            chargeOuter.alpha = alpha
            chargeInner.alpha = alpha * 0.85
            chargeOuter.setScale(0.74 + charge * 0.26)
            chargeInner.setScale(0.8 + charge * 0.2)
            chargeOuter.zRotation -= dt * (0.9 + charge * 3.4)
            chargeInner.zRotation += dt * (1.4 + charge * 4.2)
            let arc = CGMutablePath()
            arc.addArc(center: .zero, radius: 43 * unit, startAngle: .pi / 2, endAngle: .pi / 2 - charge * 2 * .pi, clockwise: true)
            chargeArc.path = arc
            chargeArc.alpha = 1
        } else {
            chargeOuter.alpha = max(0, chargeOuter.alpha - dt * 3.2)
            chargeInner.alpha = max(0, chargeInner.alpha - dt * 3.2)
            chargeArc.alpha = max(0, chargeArc.alpha - dt * 3.2)
        }
    }

    func relightAllCandles() {
        for candle in candles where !candle.isLit {
            candle.isLit = true
            candle.relightIn = 0
        }
    }

    func updateCandles(
        cursor: CGPoint?,
        previous: CGPoint?,
        cursorSpeed: CGFloat,
        settings: LiveWallpaperSceneSettings,
        unit: CGFloat,
        elapsed: CGFloat,
        flare: CGFloat,
        dt: CGFloat,
        content: SKNode,
        onFirstSnuff: () -> Void
    ) {
        let strength = CGFloat(settings.cursorStrength)
        let snuffSpeed = LiveWallpaperCogitatorRules.snuffSpeed(strength: settings.cursorStrength)
        let velocity: CGVector = {
            guard let cursor, let previous, dt > 0 else { return .zero }
            return CGVector(dx: (cursor.x - previous.x) / dt, dy: (cursor.y - previous.y) / dt)
        }()

        for candle in candles {
            if !candle.isLit {
                candle.relightIn -= dt
                if candle.relightIn <= 0 {
                    candle.isLit = true
                    candle.relightIn = 0
                }
            }
            var wind: CGFloat = 0
            var near: CGFloat = 0
            if let cursor {
                let distance = hypot(cursor.x - candle.tip.x, cursor.y - candle.tip.y)
                let falloff = max(0, 1 - distance / (175 * unit))
                near = max(0, 1 - distance / (68 * unit))
                switch settings.cursorMode {
                case .repel: wind = max(-1, min(1, velocity.dx / 900)) * falloff * strength
                case .attract: wind = (cursor.x > candle.tip.x ? -1 : 1) * falloff * strength * 0.5
                case .off: break
                }
                if candle.isLit, cursorSpeed > snuffSpeed, let previous,
                   LiveWallpaperCogitatorRules.distance(from: candle.tip, toSegment: previous, cursor) < 26 * unit {
                    snuff(candle, unit: unit, content: content, onFirstSnuff: onFirstSnuff)
                }
            }

            candle.lean += (wind - candle.lean) * (1 - exp(-dt * 6))
            let target: CGFloat = candle.isLit ? 1 : 0
            candle.light += (target - candle.light) * (1 - exp(-dt * (candle.isLit ? 3 : 14)))
            let t = elapsed * 8.5 + candle.phase
            let flicker = 0.88 + 0.07 * sin(t) + 0.05 * sin(t * 2.4 + 1.6) + 0.03 * sin(t * 5.3)
            let boost = 1 + near * 0.24 + flare * 0.65
            candle.flame.alpha = candle.light * min(1, flicker + 0.1)
            candle.flame.xScale = candle.light * (0.9 + 0.1 * sin(t * 1.4)) * (1 + flare * 0.25)
            candle.flame.yScale = candle.light * flicker * boost
            candle.flame.zRotation = -candle.lean * 0.68 + sin(t * 0.75) * 0.045
            candle.glow.alpha = candle.light * (0.17 + 0.12 * flicker) * boost
            candle.glow.position.x = candle.tip.x - candle.lean * 6 * unit
            candle.waxBounce.alpha = candle.light * (0.28 + 0.1 * flicker)
            candle.smoke?.particleBirthRate = candle.isLit ? 2.4 : 0
        }
    }

    func updateEyes(
        cursor: CGPoint?,
        mainSkull: CGPoint,
        unit: CGFloat,
        elapsed: CGFloat,
        energy: CGFloat,
        charge: CGFloat,
        flare: CGFloat,
        dt: CGFloat
    ) {
        blinkIn -= dt
        if blinkIn <= 0 {
            blink = 0.16
            blinkIn = .random(in: 5...14)
        }
        blink = max(0, blink - dt)
        let shutter: CGFloat = blink > 0 ? 0.14 : 1
        let watched = cursor.map { hypot($0.x - mainSkull.x, $0.y - mainSkull.y) < LiveWallpaperCogitatorRules.blessingRadius * unit } ?? false

        for eye in eyes {
            var heat: CGFloat = 0.52 + energy * 0.22
            if let cursor {
                let distance = hypot(cursor.x - eye.spec.center.x, cursor.y - eye.spec.center.y)
                heat += max(0, 1 - distance / (260 * unit)) * 0.36
            }
            if eye.spec.isMain { heat += charge * 0.5 + (watched ? 0.16 : 0) }
            heat += flare * 0.75
            eye.heat += (heat - eye.heat) * (1 - exp(-dt * 5))
            let flicker = 0.93 + 0.07 * sin(elapsed * 21 + eye.spec.center.x)
            let gaze = LiveWallpaperCogitatorRules.gaze(eye: eye.spec.center, cursor: cursor, radius: eye.spec.radius)
            let pos = CGPoint(x: eye.spec.center.x + gaze.dx, y: eye.spec.center.y + gaze.dy)

            eye.core.position = pos
            eye.core.alpha = min(1, eye.heat * 1.15) * shutter
            eye.core.setScale(0.85 + eye.heat * 0.22)
            eye.iris.position = pos
            eye.iris.alpha = min(1, eye.heat * 0.92) * shutter
            eye.iris.setScale(0.9 + eye.heat * 0.26)
            eye.glow.position = pos
            eye.glow.alpha = min(1, eye.heat * 0.58 * flicker) * shutter
            eye.glow.setScale(0.85 + eye.heat * 0.42)
        }
    }

    func updateLightsAndAmbience(
        layout: LiveWallpaperShrineLayout,
        elapsed: CGFloat,
        energy: CGFloat,
        flare: CGFloat,
        dt: CGFloat,
        content: SKNode
    ) {
        for lamp in lamps {
            let wave = sin(elapsed * lamp.rate * (1 + energy * 2) + lamp.phase)
            lamp.node.alpha = wave > -0.2 ? 0.45 + 0.35 * wave : 0.06
        }
        for (index, ember) in censerGlows.enumerated() {
            ember.alpha = 0.36 + 0.12 * sin(elapsed * 1.7 + CGFloat(index) * 2.1) + flare * 0.22
        }
        let litFraction = candles.isEmpty ? 0 : candles.reduce(0) { $0 + $1.light } / CGFloat(candles.count)
        altarGlow.alpha = 0.06 + 0.08 * litFraction + flare * 0.14 + 0.008 * sin(elapsed * 6.5)

        dishSweep.zRotation -= dt * (1.5 + energy * 2.2)
        dishGlow.alpha = 0.26 + 0.12 * sin(elapsed * 2.1) + energy * 0.18 + flare * 0.34

        sparkIn -= dt
        if sparkIn <= 0, let point = layout.sparks.randomElement() {
            sparkIn = .random(in: 3.5...9.5) / (1 + energy)
            burstSparks(at: point, count: 16, unit: layout.unit, in: content)
        }
    }

    func pulse(at point: CGPoint, unit: CGFloat, in content: SKNode) {
        let ring = SKSpriteNode(texture: LiveWallpaperCogitatorArt.ring, size: CGSize(width: 44 * unit, height: 44 * unit))
        ring.position = point
        ring.zPosition = 11
        ring.color = NSColor(red: 0.3, green: 1, blue: 0.52, alpha: 1)
        ring.colorBlendFactor = 1
        ring.blendMode = .add
        content.addChild(ring)
        let grow = SKAction.scale(to: 16, duration: 1.55)
        grow.timingMode = .easeOut
        ring.run(.sequence([.group([grow, .fadeOut(withDuration: 1.55)]), .removeFromParent()]))
    }

    func burstSparks(at point: CGPoint, count: Int, unit: CGFloat, in content: SKNode) {
        let flash = SKSpriteNode(texture: LiveWallpaperCogitatorArt.glow, size: CGSize(width: 90 * unit, height: 90 * unit))
        flash.position = point
        flash.color = NSColor(red: 1, green: 0.78, blue: 0.42, alpha: 1)
        flash.colorBlendFactor = 1
        flash.blendMode = .add
        flash.alpha = 0.55
        flash.zPosition = 9
        content.addChild(flash)
        flash.run(.sequence([.fadeOut(withDuration: 0.18), .removeFromParent()]))

        let sparks = SKEmitterNode()
        sparks.particleTexture = LiveWallpaperCogitatorArt.glow
        sparks.particleBirthRate = 420
        sparks.numParticlesToEmit = count
        sparks.particleLifetime = 0.85
        sparks.particleLifetimeRange = 0.45
        sparks.particleSpeed = 165 * unit
        sparks.particleSpeedRange = 130 * unit
        sparks.emissionAngle = .pi / 2
        sparks.emissionAngleRange = .pi * 1.4
        sparks.yAcceleration = -500 * unit
        sparks.particleScale = 0.03 * unit
        sparks.particleScaleRange = 0.018 * unit
        sparks.particleColor = NSColor(red: 1, green: 0.72, blue: 0.32, alpha: 1)
        sparks.particleColorBlendFactor = 1
        sparks.particleBlendMode = .add
        sparks.particleAlphaSpeed = -1.05
        sparks.position = point
        sparks.zPosition = 9
        sparks.targetNode = content
        content.addChild(sparks)
        sparks.run(.sequence([.wait(forDuration: 1.8), .removeFromParent()]))
    }

    private func snuff(_ candle: Candle, unit: CGFloat, content: SKNode, onFirstSnuff: () -> Void) {
        candle.isLit = false
        candle.relightIn = .random(in: LiveWallpaperCogitatorRules.relightDelay)
        let puff = Self.puff(unit: unit)
        puff.position = candle.tip
        puff.zPosition = 9
        puff.targetNode = content
        content.addChild(puff)
        puff.run(.sequence([.wait(forDuration: 3.5), .removeFromParent()]))
        if litCandleCount == candles.count - 1 { onFirstSnuff() }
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

    private static func wisp(unit: CGFloat) -> SKEmitterNode {
        let smoke = SKEmitterNode()
        smoke.particleTexture = LiveWallpaperCogitatorArt.smoke
        smoke.particleBirthRate = 2.4
        smoke.particleLifetime = 6.5
        smoke.particleSpeed = 18 * unit
        smoke.particleSpeedRange = 7 * unit
        smoke.emissionAngle = .pi / 2
        smoke.emissionAngleRange = 0.28
        smoke.xAcceleration = 2.5 * unit
        smoke.particleAlpha = 0.09
        smoke.particleAlphaSpeed = -0.014
        smoke.particleScale = 0.14 * unit
        smoke.particleScaleSpeed = 0.09 * unit
        smoke.particleRotationRange = .pi * 2
        smoke.particleRotationSpeed = 0.25
        smoke.particleColor = NSColor(red: 0.78, green: 0.76, blue: 0.72, alpha: 1)
        smoke.particleColorBlendFactor = 1
        return smoke
    }

    private static func incenseSmoke(unit: CGFloat, density: CGFloat) -> SKEmitterNode {
        let smoke = wisp(unit: unit)
        smoke.particleBirthRate = 2.8 * max(0.5, density)
        smoke.particleLifetime = 9.5
        smoke.particleSpeed = 20 * unit
        smoke.particleAlpha = 0.14
        smoke.particleAlphaSpeed = -0.014
        smoke.particleScale = 0.24 * unit
        smoke.particleScaleSpeed = 0.14 * unit
        smoke.xAcceleration = 1.8 * unit
        return smoke
    }

    private static func puff(unit: CGFloat) -> SKEmitterNode {
        let puff = wisp(unit: unit)
        puff.resetSimulation()
        puff.particleBirthRate = 110
        puff.numParticlesToEmit = 16
        puff.particleLifetime = 2.6
        puff.particleSpeed = 36 * unit
        puff.emissionAngleRange = 0.85
        puff.particleAlpha = 0.34
        puff.particleAlphaSpeed = -0.13
        puff.particleScale = 0.11 * unit
        puff.particleScaleSpeed = 0.16 * unit
        return puff
    }

    private static func dust(size: CGSize, unit: CGFloat, density: CGFloat) -> SKEmitterNode {
        let dust = SKEmitterNode()
        dust.particleTexture = LiveWallpaperCogitatorArt.glow
        dust.particleBirthRate = 6 * density * max(1, size.width / 1_728)
        dust.particleLifetime = 15
        dust.particlePositionRange = CGVector(dx: size.width, dy: size.height)
        dust.particleSpeed = 7 * unit
        dust.particleSpeedRange = 5 * unit
        dust.emissionAngleRange = .pi * 2
        dust.yAcceleration = 0.8 * unit
        dust.particleScale = 0.018 * unit
        dust.particleScaleRange = 0.013 * unit
        dust.particleColor = NSColor(red: 1, green: 0.82, blue: 0.56, alpha: 1)
        dust.particleColorBlendFactor = 1
        dust.particleBlendMode = .add
        dust.particleAlpha = 0
        dust.particleAlphaSequence = SKKeyframeSequence(
            keyframeValues: [0, 0.32, 0.32, 0].map(NSNumber.init(value:)),
            times: [0, 0.2, 0.8, 1]
        )
        return dust
    }

    private static func cogPath(radius: CGFloat) -> CGPath {
        let path = CGMutablePath()
        let teeth = 12
        for index in 0..<(teeth * 2) {
            let angle = CGFloat(index) / CGFloat(teeth * 2) * 2 * .pi
            let reach = index.isMultiple(of: 2) ? radius : radius * 0.84
            for offset: CGFloat in [-0.11, 0.11] {
                let point = CGPoint(x: cos(angle + offset) * reach, y: sin(angle + offset) * reach)
                if path.isEmpty { path.move(to: point) } else { path.addLine(to: point) }
            }
        }
        path.closeSubpath()
        path.addEllipse(in: CGRect(x: -radius * 0.54, y: -radius * 0.54, width: radius * 1.08, height: radius * 1.08))
        return path
    }

    private static func innerSigilPath(radius: CGFloat) -> CGPath {
        let path = CGMutablePath()
        path.addEllipse(in: CGRect(x: -radius, y: -radius, width: radius * 2, height: radius * 2))
        for index in 0..<8 {
            let angle = CGFloat(index) * .pi / 4
            let inner = radius * 0.62
            path.move(to: CGPoint(x: cos(angle) * inner, y: sin(angle) * inner))
            path.addLine(to: CGPoint(x: cos(angle) * radius, y: sin(angle) * radius))
        }
        return path
    }
}
