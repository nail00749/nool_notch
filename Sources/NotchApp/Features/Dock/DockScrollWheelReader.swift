import AppKit
import SwiftUI

/// Reports one step per scroll gesture over the view: positive for down/right.
struct DockScrollWheelReader: NSViewRepresentable {
    let step: (Int) -> Void

    init(_ step: @escaping (Int) -> Void) { self.step = step }

    func makeNSView(context: Context) -> DockScrollWheelNSView {
        let view = DockScrollWheelNSView()
        view.step = step
        return view
    }

    func updateNSView(_ view: DockScrollWheelNSView, context: Context) { view.step = step }

    static func dismantleNSView(_ view: DockScrollWheelNSView, coordinator: ()) { view.stop() }
}

final class DockScrollWheelNSView: NSView {
    var step: (Int) -> Void = { _ in }
    private var monitor: Any?
    private var accumulated: CGFloat = 0
    private var consumed = false
    private var lastEvent = Date.distantPast
    static let threshold: CGFloat = 24

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        stop()
        guard window != nil else { return }
        // A local monitor sees the wheel without taking clicks or drags from the tile.
        monitor = NSEvent.addLocalMonitorForEvents(matching: .scrollWheel) { [weak self] event in
            guard let self, let window = self.window, event.window === window else { return event }
            let point = self.convert(event.locationInWindow, from: nil)
            guard self.bounds.contains(point) else { return event }
            self.handle(event)
            return nil
        }
    }

    func stop() {
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
    }

    private func handle(_ event: NSEvent) {
        let now = Date()
        if event.phase == .began || now.timeIntervalSince(lastEvent) > 0.35 { accumulated = 0; consumed = false }
        lastEvent = now
        // Momentum belongs to the gesture that already changed the track.
        guard event.momentumPhase == [] || !consumed else { return }
        let dominant = abs(event.scrollingDeltaX) > abs(event.scrollingDeltaY) ? -event.scrollingDeltaX : -event.scrollingDeltaY
        let delta = event.hasPreciseScrollingDeltas ? dominant : dominant * 10
        accumulated += delta
        guard let direction = Self.step(for: accumulated, consumed: consumed) else { return }
        consumed = true
        step(direction)
    }

    /// One track change per gesture once the threshold is crossed.
    static func step(for accumulated: CGFloat, consumed: Bool) -> Int? {
        guard !consumed, abs(accumulated) >= threshold else { return nil }
        return accumulated > 0 ? 1 : -1
    }
}
