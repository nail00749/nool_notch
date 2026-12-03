import AppKit
import SpriteKit

/// Manages a single CRT screen mounted inside one of the shrine's vintage monitors.
@MainActor
final class LiveWallpaperCogitatorScreen {
    let kind: LiveWallpaperShrineLayout.ScreenKind
    let rect: CGRect
    let effect = SKEffectNode()
    let shader = LiveWallpaperCogitatorCRT.makeShader()
    let noise = SKSpriteNode(texture: LiveWallpaperCogitatorArt.noise[0])
    let spill = SKSpriteNode(texture: LiveWallpaperCogitatorArt.glow)
    var glitch: CGFloat = 0
    var spike: CGFloat = 0

    private var columns: [(sprite: SKSpriteNode, strip: SKTexture, offset: CGFloat, speed: CGFloat)] = []
    private var labels: [SKLabelNode] = []
    private var bars: [(node: SKSpriteNode, peak: SKSpriteNode, level: CGFloat, peakLevel: CGFloat)] = []
    private let trace = SKShapeNode()
    private let sweepDot = SKSpriteNode(texture: LiveWallpaperCogitatorArt.glow)
    private var samples: [CGFloat] = []
    private var clock: CGFloat = 0
    private var beat: CGFloat = 0

    init(spec: LiveWallpaperShrineLayout.Screen, unit: CGFloat, terminal: LiveWallpaperCogitatorTerminal, parent: SKNode) {
        self.kind = spec.kind
        self.rect = spec.rect
        let size = spec.rect.size

        effect.position = spec.rect.origin
        effect.zPosition = 2
        effect.shader = shader
        effect.shouldEnableEffects = true
        effect.shouldRasterize = false
        shader.uniformNamed(LiveWallpaperCogitatorCRT.resolutionName)?.vectorFloat2Value =
            SIMD2(Float(size.width), Float(size.height))

        // Backdrop fixes the effect node's bounds to the exact CRT glass rect.
        let backdrop = SKSpriteNode(color: NSColor(white: 0.025, alpha: 1), size: size)
        backdrop.anchorPoint = .zero
        effect.addChild(backdrop)

        // Subtle emerald phosphor light spill onto the physical iron/bronze monitor bezel.
        spill.size = CGSize(width: size.width * 1.9, height: size.height * 2.0)
        spill.position = CGPoint(x: rect.midX, y: rect.midY)
        spill.color = NSColor(red: 0.16, green: 0.95, blue: 0.42, alpha: 1)
        spill.colorBlendFactor = 1
        spill.blendMode = .add
        spill.alpha = kind == .main ? 0.14 : 0.06
        spill.zPosition = 1
        parent.addChild(spill)

        buildContent(size: size, unit: unit, terminal: terminal)

        noise.anchorPoint = .zero
        noise.size = size
        noise.alpha = 0
        effect.addChild(noise)
        parent.addChild(effect)

        let glare = SKSpriteNode(texture: LiveWallpaperCogitatorArt.glare, size: size)
        glare.anchorPoint = .zero
        glare.position = spec.rect.origin
        glare.zPosition = 3
        glare.blendMode = .add
        parent.addChild(glare)
    }

    private func buildContent(size: CGSize, unit: CGFloat, terminal: LiveWallpaperCogitatorTerminal) {
        let localScale = min(size.width / 170, size.height / 130)
        switch kind {
        case .main:
            terminal.removeFromParent()
            terminal.layout(size: size, scale: unit * 0.78)
            effect.addChild(terminal)

        case .glyphRain:
            let padX = size.width * 0.07
            let colW = max(8, size.width * 0.088)
            let count = max(4, Int((size.width - padX * 2) / colW))
            let startX = (size.width - CGFloat(count) * colW) / 2
            for index in 0..<count {
                let strip = LiveWallpaperCogitatorArt.glyphStrips[index % LiveWallpaperCogitatorArt.glyphStrips.count]
                let sprite = SKSpriteNode(texture: strip, size: CGSize(width: colW, height: size.height * 0.88))
                sprite.anchorPoint = .zero
                sprite.position = CGPoint(x: startX + CGFloat(index) * colW, y: size.height * 0.06)
                sprite.alpha = .random(in: 0.45...1)
                effect.addChild(sprite)
                columns.append((sprite, strip, .random(in: 0...0.5), .random(in: 0.04...0.11)))
            }

        case .log:
            let insetX = size.width * 0.08
            let lineStep = max(9, size.height * 0.125)
            let count = max(4, Int((size.height * 0.84) / lineStep))
            let fontSize = max(7.5, lineStep * 0.68)
            for index in 0..<count {
                let label = Self.label(size: fontSize)
                label.position = CGPoint(x: insetX, y: size.height * 0.90 - CGFloat(index + 1) * lineStep)
                label.text = Self.hexLine()
                label.alpha = 0.5 + 0.5 * CGFloat(index + 1) / CGFloat(count)
                effect.addChild(label)
                labels.append(label)
            }

        case .spectrum:
            let count = 12
            let insetX = size.width * 0.09
            let barStep = (size.width - insetX * 2) / CGFloat(count)
            let barW = max(2, barStep * 0.68)
            let baseY = size.height * 0.20
            for index in 0..<count {
                let x = insetX + CGFloat(index) * barStep
                let bar = SKSpriteNode(color: NSColor(white: 0.92, alpha: 1), size: CGSize(width: barW, height: 1))
                bar.anchorPoint = .zero
                bar.position = CGPoint(x: x, y: baseY)
                effect.addChild(bar)
                let peak = SKSpriteNode(color: .white, size: CGSize(width: barW, height: max(1.5, size.height * 0.025)))
                peak.anchorPoint = .zero
                peak.position = CGPoint(x: x, y: baseY)
                effect.addChild(peak)
                bars.append((bar, peak, 0, 0))
            }
            let title = Self.label(size: max(7.5, 9.5 * localScale))
            title.position = CGPoint(x: insetX, y: size.height * 0.07)
            title.text = "ЭФИР · ВОКС-СПЕКТР"
            effect.addChild(title)

        case .wave, .vitals:
            addGrid(size: size)
            trace.strokeColor = .white
            trace.lineWidth = max(1.2, 1.5 * unit)
            trace.isAntialiased = true
            effect.addChild(trace)
            if kind == .vitals {
                sweepDot.size = CGSize(width: max(8, 11 * unit), height: max(8, 11 * unit))
                sweepDot.blendMode = .add
                effect.addChild(sweepDot)
            }
            samples = Array(repeating: 0, count: kind == .wave ? 44 : 56)
            let header = Self.label(size: max(6.8, size.height * 0.125))
            header.position = CGPoint(x: size.width * 0.09, y: size.height * 0.80)
            labels.append(header)
            effect.addChild(header)
        }
    }

    private func addGrid(size: CGSize) {
        let grid = SKShapeNode()
        let path = CGMutablePath()
        let padX = size.width * 0.07
        let padY = size.height * 0.12
        for step in 1..<4 {
            let y = padY + (size.height - padY * 2) * CGFloat(step) / 4
            path.move(to: CGPoint(x: padX, y: y))
            path.addLine(to: CGPoint(x: size.width - padX, y: y))
        }
        for step in 1..<4 {
            let x = padX + (size.width - padX * 2) * CGFloat(step) / 4
            path.move(to: CGPoint(x: x, y: padY))
            path.addLine(to: CGPoint(x: x, y: size.height - padY))
        }
        grid.path = path
        grid.strokeColor = NSColor(white: 1, alpha: 0.14)
        grid.lineWidth = 0.8
        effect.addChild(grid)
    }

    func update(
        dt: CGFloat,
        elapsed: CGFloat,
        energy: CGFloat,
        interference: CGFloat,
        flare: CGFloat,
        cursor: CGPoint?,
        servitorSkull: CGPoint,
        unit: CGFloat
    ) {
        if Double.random(in: 0...1) < Double(dt) / 7 {
            spike = max(spike, .random(in: 0.35...0.82))
        }
        spike = max(0, spike - dt * 0.9)
        let hovered = cursor.map { rect.insetBy(dx: -10 * unit, dy: -10 * unit).contains($0) } ?? false
        let target = min(1, interference * 0.9 + spike + (hovered ? 0.28 : 0) + energy * 0.08)
        glitch += (target - glitch) * (1 - exp(-dt * 10))
        shader.uniformNamed(LiveWallpaperCogitatorCRT.glitchName)?.floatValue = Float(glitch)
        noise.alpha = max(0, glitch - 0.2) * 0.42
        if noise.alpha > 0 {
            noise.texture = LiveWallpaperCogitatorArt.noise[Int(elapsed * 30) % LiveWallpaperCogitatorArt.noise.count]
        }
        let baseSpill: CGFloat = kind == .main ? 0.13 : 0.055
        spill.alpha = baseSpill + 0.025 * sin(elapsed * 1.4 + rect.minX * 0.01) + glitch * 0.05 + flare * (kind == .main ? 0.14 : 0.06)

        switch kind {
        case .main: break
        case .glyphRain: updateGlyphs(dt: dt, energy: energy, unit: unit)
        case .log: updateHex(dt: dt, energy: energy)
        case .spectrum: updateSpectrum(dt: dt, elapsed: elapsed, energy: energy)
        case .wave: updateWave(elapsed: elapsed, energy: energy)
        case .vitals: updateVitals(dt: dt, energy: energy, cursor: cursor, servitorSkull: servitorSkull, unit: unit)
        }
    }

    private func updateGlyphs(dt: CGFloat, energy: CGFloat, unit: CGFloat) {
        let window = min(0.5, rect.height / max(0.25, unit) / CGFloat(LiveWallpaperCogitatorArt.glyphStripPeriod * 2))
        let row = 1 / CGFloat(LiveWallpaperCogitatorArt.glyphStripPeriod / 8)
        for index in columns.indices {
            var column = columns[index]
            column.offset = (column.offset + column.speed * dt * (1 + energy * 2.4)).truncatingRemainder(dividingBy: 0.5)
            let snapped = (column.offset / row).rounded(.down) * row
            column.sprite.texture = SKTexture(rect: CGRect(x: 0, y: snapped, width: 1, height: window), in: column.strip)
            columns[index] = column
        }
    }

    private func updateHex(dt: CGFloat, energy: CGFloat) {
        clock += dt * (1 + energy * 2.8)
        guard clock > 0.36 else { return }
        clock = 0
        for index in labels.indices.dropLast() {
            labels[index].text = labels[index + 1].text
        }
        labels.last?.text = Self.hexLine()
    }

    private func updateSpectrum(dt: CGFloat, elapsed: CGFloat, energy: CGFloat) {
        let top = rect.height * 0.72
        let baseY = rect.height * 0.20
        for index in bars.indices {
            var bar = bars[index]
            let x = CGFloat(index)
            let base = 0.24 + 0.22 * sin(elapsed * 1.8 + x * 0.65) + 0.16 * sin(elapsed * 4.3 - x * 1.25)
            let target = min(1, max(0.05, base * (0.55 + energy) + CGFloat.random(in: 0...0.18) + glitch * 0.28))
            bar.level += (target - bar.level) * (1 - exp(-dt * 9))
            bar.peakLevel = max(bar.level, bar.peakLevel - dt * 0.42)
            bar.node.size.height = max(1, bar.level * top)
            bar.peak.position.y = baseY + bar.peakLevel * top + 2
            bars[index] = bar
        }
    }

    private func updateWave(elapsed: CGFloat, energy: CGFloat) {
        let size = rect.size
        let padX = size.width * 0.08
        let amplitude = size.height * (0.12 + 0.20 * energy) + glitch * size.height * 0.08
        let path = CGMutablePath()
        let count = samples.count
        for index in 0..<count {
            let x = CGFloat(index) / CGFloat(count - 1)
            let y = sin(x * 13 + elapsed * 3.1) * 0.58 + sin(x * 34 - elapsed * 6.8) * 0.3 + .random(in: -0.12...0.12)
            let point = CGPoint(x: padX + x * (size.width - padX * 2), y: size.height * 0.44 + y * amplitude)
            if index == 0 { path.move(to: point) } else { path.addLine(to: point) }
        }
        trace.path = path
        labels.first?.text = String(format: "НООСФЕРА %.1f", 3.2 + energy * 4 + glitch)
    }

    private func updateVitals(dt: CGFloat, energy: CGFloat, cursor: CGPoint?, servitorSkull: CGPoint, unit: CGFloat) {
        let startled = cursor.map { max(0, 1 - hypot($0.x - servitorSkull.x, $0.y - servitorSkull.y) / (220 * unit)) } ?? 0
        let rate = (50 + energy * 58 + startled * 48) / 60
        beat = (beat + dt * rate).truncatingRemainder(dividingBy: 1)
        clock += dt * 36
        while clock >= 1 {
            clock -= 1
            let phase = beat
            var value: CGFloat = .random(in: -0.025...0.025)
            if phase < 0.08 { value += sin(phase / 0.08 * .pi) * 0.16 }
            if phase > 0.16, phase < 0.19 { value -= 0.2 }
            if phase >= 0.19, phase < 0.23 { value += 1 }
            if phase >= 0.23, phase < 0.26 { value -= 0.35 }
            if phase > 0.4, phase < 0.56 { value += sin((phase - 0.4) / 0.16 * .pi) * 0.24 }
            samples.removeFirst()
            samples.append(value)
        }
        let size = rect.size
        let padX = size.width * 0.08
        let path = CGMutablePath()
        var lastPoint = CGPoint(x: padX, y: size.height * 0.42)
        for (index, value) in samples.enumerated() {
            let point = CGPoint(
                x: padX + CGFloat(index) / CGFloat(samples.count - 1) * (size.width - padX * 2),
                y: size.height * 0.40 + value * size.height * 0.30
            )
            if index == 0 { path.move(to: point) } else { path.addLine(to: point) }
            lastPoint = point
        }
        trace.path = path
        sweepDot.position = lastPoint
        labels.first?.text = String(format: "ПУЛЬС %03d", Int(rate * 60))
    }

    private static func label(size: CGFloat) -> SKLabelNode {
        let label = SKLabelNode(fontNamed: "Menlo-Bold")
        label.fontSize = size
        label.fontColor = .white
        label.horizontalAlignmentMode = .left
        label.verticalAlignmentMode = .baseline
        return label
    }

    private static func hexLine() -> String {
        let hi = String(Int.random(in: 0..<16), radix: 2).leftPadded(to: 4)
        return String(format: "%04X · ", Int.random(in: 0..<0xFFFF)) + hi
            + String(format: " · %02X:%02X", Int.random(in: 0..<256), Int.random(in: 0..<256))
    }
}

private extension String {
    func leftPadded(to length: Int) -> String {
        count >= length ? self : String(repeating: "0", count: length - count) + self
    }
}
