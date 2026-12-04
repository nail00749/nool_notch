import AppKit
import MetalKit
import SpriteKit
import XCTest
@testable import NotchApp

final class LiveWallpaperDarkPortalTests: XCTestCase {
    func testDisturbanceAndGazeRules() {
        XCTAssertEqual(LiveWallpaperDarkPortalRules.disturbance(speed: 120), 0)
        XCTAssertEqual(LiveWallpaperDarkPortalRules.disturbance(speed: 1_450), 0.5, accuracy: 0.0001)
        XCTAssertEqual(LiveWallpaperDarkPortalRules.disturbance(speed: 9_000), 1)
        let gaze = LiveWallpaperDarkPortalRules.gaze(eye: CGPoint(x: 100, y: 100), cursor: CGPoint(x: 900, y: 100), radius: 10)
        XCTAssertEqual(gaze.dx, 3.5, accuracy: 0.0001)
        XCTAssertEqual(gaze.dy, 0, accuracy: 0.0001)
        XCTAssertEqual(LiveWallpaperDarkPortalRules.gaze(eye: CGPoint(x: 100, y: 100), cursor: nil, radius: 10), .zero)
    }

    func testDwellChargesAndRearmsOnlyAfterCursorMoves() {
        var dwell = LiveWallpaperDarkPortalDwell()
        let point = CGPoint(x: 640, y: 360)
        var charge: CGFloat = 0
        for _ in 0..<60 { charge = dwell.advance(cursor: point, dt: 1.0 / 30, ready: true) }
        XCTAssertEqual(charge, 0)
        for _ in 0..<50 { charge = dwell.advance(cursor: point, dt: 1.0 / 30, ready: true) }
        XCTAssertEqual(charge, 1, accuracy: 0.0001)
        dwell.fire()
        for _ in 0..<180 { charge = dwell.advance(cursor: point, dt: 1.0 / 30, ready: true) }
        XCTAssertEqual(charge, 0)
        XCTAssertFalse(dwell.isArmed)
        _ = dwell.advance(cursor: CGPoint(x: 760, y: 360), dt: 1.0 / 30, ready: true)
        XCTAssertTrue(dwell.isArmed)
    }

    @MainActor
    func testBundledDarkPortalArtworkLoadsFromModuleResources() throws {
        let image = try XCTUnwrap(LiveWallpaperDarkPortalArt.posterImage, "Bundled dark-portal.jpg must load")
        XCTAssertGreaterThan(image.size.width, 1_000)
        XCTAssertGreaterThan(image.size.height, 500)
    }

    @MainActor
    func testHoldingCursorTriggersFelSurgeAndRespectsDisabledCursor() {
        let size = CGSize(width: 1_440, height: 900)
        var cursor: CGPoint?
        let scene = LiveWallpaperDarkPortalScene(size: size, screenFrame: CGRect(origin: .zero, size: size),
                                                 settings: LiveWallpaperSceneSettings(), cursorProvider: { cursor })
        XCTAssertEqual(scene.brazierCount, 6)
        XCTAssertEqual(scene.eyeCount, 6)
        XCTAssertGreaterThanOrEqual(scene.runeCount, 20)

        cursor = scene.portalCenter
        var time: TimeInterval = 0
        for _ in 0..<(30 * 5) {
            scene.update(time)
            time += 1.0 / 30
        }
        XCTAssertEqual(scene.surgeCount, 1)
        XCTAssertGreaterThan(scene.surgeCooldownRemaining, 0)

        var offSettings = LiveWallpaperSceneSettings()
        offSettings.cursorMode = .off
        let passive = LiveWallpaperDarkPortalScene(size: size, screenFrame: CGRect(origin: .zero, size: size),
                                                   settings: offSettings, cursorProvider: { scene.portalCenter })
        var passiveTime: TimeInterval = 0
        for _ in 0..<(30 * 5) {
            passive.update(passiveTime)
            passiveTime += 1.0 / 30
        }
        XCTAssertEqual(passive.surgeCount, 0)
    }

    @MainActor
    func testRendererHostsDarkPortalInSpriteKitAndSnapshotsIt() throws {
        guard MTLCreateSystemDefaultDevice() != nil else { throw XCTSkip("Metal is unavailable on this Mac") }
        _ = NSApplication.shared
        guard let display = NSScreen.screens.first,
              let number = display.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber else {
            throw XCTSkip("A window-server display is unavailable")
        }
        let renderer = DesktopLiveWallpaperRenderer()
        defer { renderer.apply(nil) }
        let frame = CGRect(x: display.frame.minX + 20, y: display.frame.minY + 20, width: 480, height: 300)
        let screen = LiveWallpaperScreen(displayID: number.uint32Value, frame: frame, content: .scene(.darkPortal))
        renderer.apply(LiveWallpaperRenderConfiguration(screens: [screen], scaleMode: .fill, volume: 0, playbackRate: 1,
                                                        isPlaying: true, pausesHiddenScreens: false,
                                                        scene: LiveWallpaperSceneSettings()))
        XCTAssertEqual(renderer.sceneBackend(forDisplay: number.uint32Value), .spriteKit)
        XCTAssertNotNil(renderer.sceneSnapshot(forDisplay: number.uint32Value))
    }

    /// Writes PNG previews when `NOOL_DARK_PORTAL_PREVIEW_DIR` is set; otherwise checks rendering succeeds.
    @MainActor
    func testPreviewAtDesktopAspectRatios() throws {
        guard MTLCreateSystemDefaultDevice() != nil else { throw XCTSkip("Metal is unavailable on this Mac") }
        _ = NSApplication.shared
        for size in [CGSize(width: 1_728, height: 1_117), CGSize(width: 2_560, height: 1_080)] {
            var cursor: CGPoint?
            let scene = LiveWallpaperDarkPortalScene(size: size, screenFrame: CGRect(origin: .zero, size: size),
                                                     settings: LiveWallpaperSceneSettings(), cursorProvider: { cursor })
            scene.setEnergy(0.45)
            // Keep cursor outside dwell charge so the preview shows the pure living Dark Portal without a cursor ring.
            cursor = nil
            let view = SKView(frame: CGRect(origin: .zero, size: size))
            view.ignoresSiblingOrder = true
            view.presentScene(scene)
            var time: TimeInterval = 0
            for _ in 0..<90 {
                scene.update(time)
                time += 1.0 / 30
            }
            let image = try XCTUnwrap(view.texture(from: scene)?.cgImage())
            XCTAssertGreaterThan(image.width, 0)
            if let directory = ProcessInfo.processInfo.environment["NOOL_DARK_PORTAL_PREVIEW_DIR"] {
                let bitmap = NSBitmapImageRep(cgImage: image)
                try bitmap.representation(using: .png, properties: [:])?.write(to:
                    URL(fileURLWithPath: directory).appendingPathComponent("dark-portal-\(Int(size.width)).png"))
            }
        }
    }
}
