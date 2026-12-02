import AppKit

/// A shared event-driven visibility boundary. Ordering out the Dock does not remove
/// its hosting view, so `window != nil` alone leaves native animations running.
class DockMusicAnimationNSView: NSView {
    private var windowVisibility: NSKeyValueObservation?
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    var animationIsVisible: Bool {
        guard let window else { return false }
        return window.isVisible && window.occlusionState.contains(.visible) && !isHiddenOrHasHiddenAncestor
    }

    override func viewWillMove(toWindow newWindow: NSWindow?) {
        windowVisibility = nil
        NotificationCenter.default.removeObserver(self, name: NSWindow.didChangeOcclusionStateNotification, object: window)
        super.viewWillMove(toWindow: newWindow)
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if let window {
            windowVisibility = window.observe(\.isVisible) { [weak self] _, _ in
                MainActor.assumeIsolated { self?.visibilityChanged() }
            }
            NotificationCenter.default.addObserver(self, selector: #selector(windowVisibilityChanged),
                                                  name: NSWindow.didChangeOcclusionStateNotification, object: window)
        }
        visibilityChanged()
    }

    override func viewDidHide() { super.viewDidHide(); visibilityChanged() }
    override func viewDidUnhide() { super.viewDidUnhide(); visibilityChanged() }
    @objc private func windowVisibilityChanged(_ notification: Notification) { visibilityChanged() }
    func visibilityChanged() {}
    func stopAnimations() {}
}
