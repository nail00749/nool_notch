import AppKit
import SpriteKit

/// Tuning of the «Когитатор» shrine.
enum LiveWallpaperCogitatorRules {
    static let dwellTolerance: CGFloat = 8
    static let dwellDuration: CGFloat = 2
    static let chargeDuration: CGFloat = 1.5
    static let rearmDistance: CGFloat = 60
    static let riteCooldown: CGFloat = 12
    /// Holding the cursor this close to the cogitator's skull asks for the blessing instead of a purification.
    static let blessingRadius: CGFloat = 170
    static let relightDelay: ClosedRange<CGFloat> = 4...7

    /// Screen interference from cursor speed: none below 300 pt/s, full at 2500 pt/s.
    static func interference(speed: CGFloat) -> CGFloat {
        min(1, max(0, (speed - 300) / 2_200))
    }

    /// The cursor speed that snuffs a candle it passes; a stronger cursor puts candles out more easily.
    static func snuffSpeed(strength: Double) -> CGFloat {
        1_400 / CGFloat(0.4 + min(1, max(0, strength)))
    }

    /// Where a bionic eye looks: up to a third of its radius toward the cursor.
    static func gaze(eye: CGPoint, cursor: CGPoint?, radius: CGFloat) -> CGVector {
        guard let cursor else { return .zero }
        let dx = cursor.x - eye.x, dy = cursor.y - eye.y
        let length = hypot(dx, dy)
        guard length > 0.001 else { return .zero }
        let reach = radius * 0.35 * min(1, length / 240)
        return CGVector(dx: dx / length * reach, dy: dy / length * reach)
    }

    /// Distance from `point` to the segment the cursor swept this frame.
    static func distance(from point: CGPoint, toSegment start: CGPoint, _ end: CGPoint) -> CGFloat {
        let dx = end.x - start.x, dy = end.y - start.y
        let lengthSquared = dx * dx + dy * dy
        guard lengthSquared > 0.0001 else { return hypot(point.x - start.x, point.y - start.y) }
        let t = min(1, max(0, ((point.x - start.x) * dx + (point.y - start.y) * dy) / lengthSquared))
        return hypot(point.x - (start.x + dx * t), point.y - (start.y + dy * t))
    }
}

/// Holding the cursor still charges a rite; it fires once and rearms only after the cursor moves away.
struct LiveWallpaperCogitatorDwell {
    private(set) var stillTime: CGFloat = 0
    private(set) var isArmed = true
    private var anchor: CGPoint?
    private var firedAt: CGPoint?

    /// Returns the charge, 0...1.
    mutating func advance(cursor: CGPoint?, dt: CGFloat, ready: Bool) -> CGFloat {
        typealias Rules = LiveWallpaperCogitatorRules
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

/// «Когитатор»: Warhammer 40k Adeptus Mechanicus machine shrine with 6 live emerald CRT displays,
/// flickering altar candles, smoldering hanging censers, and cursor-tracking bionic skull optics.
/// Reads cursor position through `NSEvent.mouseLocation` so the click-through window needs no permissions.
@MainActor
final class LiveWallpaperCogitatorScene: SKScene, LiveWallpaperSpriteScene {
    enum Rite: Equatable { case blessing, purification }

    private typealias Rules = LiveWallpaperCogitatorRules

    private static let chatter: [() -> String] = [
        { "МАСЛО ПОМАЗАНИЯ: OK" }, { "ЭНГРАММЫ СТАБИЛЬНЫ" }, { "СЕРВИТОР 7-Г: НА ПОСТУ" },
        { "ЛАДАН: \(Int.random(in: 82...100))%" },
        { String(format: "НООСФЕРА: 0x%04X", Int.random(in: 0..<0xFFFF)) }, { "БИНАРИК: 0110 1101" },
        { "ЛИТАНИЯ ПРИНЯТА" }, { "ДУХ МАШИНЫ УМИРОТВОРЁН" }, { "КОД ДОСТУПА: ****" },
        { let total = Int.random(in: 6...12); return "ПЕЧАТИ ЧИСТОТЫ: \(total)/\(total)" },
        { String(format: "ВОКС-%02d: ТИШИНА", Int.random(in: 1...99)) }, { "АУСПЕКС КАЛИБРОВАН" },
        { "ЛОГИС-ЯДРО: ГОТОВО" }, { "СЛАВА ОМНИССИИ" }
    ]

    private(set) var completedUpdateCount: UInt64 = 0
    private(set) var riteCount = 0
    private(set) var lastRite: Rite?
    private(set) var riteCooldownRemaining: CGFloat = 0
    private(set) var interference: CGFloat = 0

    var candleCount: Int { effects.candles.count }
    var litCandleCount: Int { effects.litCandleCount }
    var screenCount: Int { screens.count }
    var eyeCount: Int { effects.eyes.count }
    var candleTips: [CGPoint] { effects.candleTips }
    var mainSkull: CGPoint { layout.mainSkull }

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
    private var layout = LiveWallpaperShrineLayout()
    private var screens: [LiveWallpaperCogitatorScreen] = []
    private let terminal = LiveWallpaperCogitatorTerminal()
    private let effects = LiveWallpaperCogitatorEffects()
    private var contacts: [(position: CGPoint, velocity: CGVector)] = []

    private var parallax = CGVector.zero
    private var previousCursor: CGPoint?
    private var cursorSpeed: CGFloat = 0
    private var dwell = LiveWallpaperCogitatorDwell()
    private var charge: CGFloat = 0
    private var flare: CGFloat = 0
    private var chatterIn: CGFloat = 1.5
    private var jamLoggedAt: CGFloat = -100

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
        screens.removeAll()
        guard size.width > 1, size.height > 1 else { return }

        let center = CGPoint(x: size.width / 2, y: size.height / 2)
        world.position = center
        world.setScale(1.022)
        content.position = CGPoint(x: -center.x, y: -center.y)
        foreground.position = .zero

        let shrine = LiveWallpaperCogitatorArt.shrine(size: size)
        layout = shrine.layout
        unit = layout.unit

        let background = SKSpriteNode(texture: shrine.texture, size: layout.backgroundRect.size)
        background.anchorPoint = .zero
        background.position = layout.backgroundRect.origin
        background.zPosition = 0
        content.addChild(background)

        screens = layout.screens.map {
            LiveWallpaperCogitatorScreen(spec: $0, unit: unit, terminal: terminal, parent: content)
        }
        effects.build(layout: layout, size: size, density: CGFloat(settings.density), content: content, foreground: foreground)

        contacts = (0..<max(2, Int((4 * settings.density).rounded()))).map { _ in
            (CGPoint(x: .random(in: -0.8...0.8), y: .random(in: -0.8...0.8)),
             CGVector(dx: .random(in: -0.06...0.06), dy: .random(in: -0.06...0.06)))
        }
        for line in ["++ ПРОБУЖДЕНИЕ ДУХА ++", "ЛИТАНИЯ… ПРИНЯТА", "КОД ДОСТУПА: ****"] {
            terminal.log(line)
        }
        previousCursor = nil
        dwell = LiveWallpaperCogitatorDwell()
    }

    // MARK: Frame Loop

    override func update(_ currentTime: TimeInterval) {
        let dt = CGFloat(min(1.0 / 15, max(0, currentTime - (lastUpdate ?? currentTime))))
        lastUpdate = currentTime
        guard !screens.isEmpty else { return }
        elapsed += dt
        energy += (targetEnergy - energy) * (1 - exp(-dt * 1.5))
        riteCooldownRemaining = max(0, riteCooldownRemaining - dt)
        flare = max(0, flare - dt * 0.45)

        let cursor = settings.cursorMode == .off ? nil : localCursor()
        updateParallax(cursor: cursor, dt: dt)
        let point = cursor.map(worldPoint)
        let previous = previousCursor
        if let point, let previous, dt > 0 {
            let speed = hypot(point.x - previous.x, point.y - previous.y) / dt
            cursorSpeed += (speed - cursorSpeed) * (1 - exp(-dt * 12))
        } else {
            cursorSpeed *= exp(-dt * 6)
        }
        previousCursor = point
        interference = Rules.interference(speed: cursorSpeed)
        if interference > 0.6, elapsed - jamLoggedAt > 6 {
            jamLoggedAt = elapsed
            terminal.log("!! ПОМЕХИ · СИГНАЛ \(Int(100 - interference * 60))% !!")
        }

        updateRite(cursor: point, dt: dt)
        effects.updateCandles(
            cursor: point, previous: previous, cursorSpeed: cursorSpeed,
            settings: settings, unit: unit, elapsed: elapsed, flare: flare, dt: dt, content: content
        ) { [weak self] in
            self?.terminal.log("СВЕЧА ПОГАСЛА · ЗАЖИГАЮ")
        }
        effects.updateEyes(
            cursor: point, mainSkull: layout.mainSkull, unit: unit,
            elapsed: elapsed, energy: energy, charge: charge, flare: flare, dt: dt
        )
        effects.updateLightsAndAmbience(layout: layout, elapsed: elapsed, energy: energy, flare: flare, dt: dt, content: content)
        updateScreens(cursor: point, dt: dt)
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

    private func updateRite(cursor: CGPoint?, dt: CGFloat) {
        charge = dwell.advance(cursor: cursor, dt: dt, ready: riteCooldownRemaining == 0)
        effects.updateRiteSigil(cursor: cursor, charge: charge, unit: unit, dt: dt)
        guard let cursor, charge >= 1 else { return }

        dwell.fire()
        riteCount += 1
        riteCooldownRemaining = Rules.riteCooldown
        flare = 1
        let skull = layout.mainSkull
        if hypot(cursor.x - skull.x, cursor.y - skull.y) < Rules.blessingRadius * unit {
            lastRite = .blessing
            effects.relightAllCandles()
            for screen in screens { screen.spike = 1 }
            terminal.log("++ ОМНИССИЯ ВНЕМЛЕТ ++")
            terminal.log("01001111 01001101 01001110")
            terminal.log("БЛАГОСЛОВЕНИЕ ДАРОВАНО")
        } else {
            lastRite = .purification
            for screen in screens where screen.rect.insetBy(dx: -180 * unit, dy: -180 * unit).contains(cursor) {
                screen.spike = max(screen.spike, 0.8)
            }
            terminal.log("ОЧИЩЕНИЕ · \(Int(cursor.x / unit)):\(Int(cursor.y / unit))")
            terminal.log("СКВЕРНЫ НЕТ · ПЕЧАТИ ЦЕЛЫ")
        }
        effects.pulse(at: cursor, unit: unit, in: content)
        effects.burstSparks(at: cursor, count: 42, unit: unit, in: content)
    }

    private func updateScreens(cursor: CGPoint?, dt: CGFloat) {
        chatterIn -= dt
        if chatterIn <= 0 {
            chatterIn = .random(in: 2.6...5.4) / (1 + energy)
            terminal.log(Self.chatter.randomElement()?() ?? "")
        }
        for screen in screens {
            screen.update(
                dt: dt, elapsed: elapsed, energy: energy, interference: interference,
                flare: flare, cursor: cursor, servitorSkull: layout.servitorSkull, unit: unit
            )
            if screen.kind == .main {
                updateTerminal(cursor: cursor, dt: dt)
            }
        }
    }

    private func updateTerminal(cursor: CGPoint?, dt: CGFloat) {
        let status: String
        if charge > 0 {
            let cells = Int((charge * 10).rounded())
            status = "ОБРЯД: " + String(repeating: "▮", count: cells) + String(repeating: "▯", count: 10 - cells)
        } else if riteCooldownRemaining > 0 {
            status = "ОБРЯД ЗАВЕРШЁН · \(Int(riteCooldownRemaining.rounded(.up))) С"
        } else {
            let mood = energy < 0.3 ? "СПОКОЕН" : energy < 0.7 ? "БДИТ" : "ГНЕВЕН"
            status = "ДУХ: \(mood) · \(Int((energy * 100).rounded()))%"
        }
        for index in contacts.indices {
            var contact = contacts[index]
            contact.position.x += contact.velocity.dx * dt
            contact.position.y += contact.velocity.dy * dt
            if abs(contact.position.x) > 0.9 { contact.velocity.dx = -contact.velocity.dx }
            if abs(contact.position.y) > 0.9 { contact.velocity.dy = -contact.velocity.dy }
            contacts[index] = contact
        }
        var shown = contacts.map { LiveWallpaperCogitatorContact(position: $0.position, isLocked: false) }
        if let cursor {
            let position = CGPoint(
                x: max(-1, min(1, (cursor.x / size.width - 0.5) * 2)),
                y: max(-1, min(1, (cursor.y / size.height - 0.5) * 2))
            )
            shown.append(LiveWallpaperCogitatorContact(position: position, isLocked: charge > 0))
        }
        terminal.update(dt: dt, status: status, contacts: shown)
    }

    private func localCursor() -> CGPoint? {
        if let cursorProvider { return cursorProvider() }
        let location = NSEvent.mouseLocation
        guard screenFrame.contains(location) else { return nil }
        return CGPoint(x: location.x - screenFrame.minX, y: location.y - screenFrame.minY)
    }
}
