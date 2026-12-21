import AppKit
import SwiftUI

/// Owns fullscreen dimming overlays across all displays and keyboard blocking for cleaning mode.
@MainActor
final class CleaningModeCoordinator {
    private let keyboardBlocker: any CleaningKeyboardBlocking
    private let state = CleaningModeState()
    private let screenProvider: () -> [NSScreen]
    private var panels: [CleaningOverlayPanel] = []
    private var observers: [NSObjectProtocol] = []

    private(set) var isActive = false
    var blockMode: CleaningKeyboardBlockMode { state.blockMode }

    init(
        keyboardBlocker: (any CleaningKeyboardBlocking)? = nil,
        screenProvider: @escaping () -> [NSScreen] = { NSScreen.screens }
    ) {
        self.keyboardBlocker = keyboardBlocker ?? SystemCleaningKeyboardBlocker()
        self.screenProvider = screenProvider
    }

    func toggle() {
        if isActive {
            stop()
        } else {
            start()
        }
    }

    func start() {
        guard !isActive else { return }
        let screens = screenProvider()
        guard !screens.isEmpty else { return }

        isActive = true
        state.blockedPressCount = 0
        state.pulseToken = 0
        state.isVisible = false
        state.blockMode = keyboardBlocker.start(
            onBlockedKeyPress: { [weak self] in
                guard let self, self.isActive else { return }
                self.state.blockedPressCount += 1
                self.state.pulseToken += 1
            },
            onEmergencyUnlock: { [weak self] in
                self?.stop()
            }
        )

        installLifecycleObservers()
        presentPanels(on: screens)
        state.isVisible = true
    }

    func stop() {
        guard isActive || !panels.isEmpty else { return }
        isActive = false
        state.isVisible = false
        state.blockMode = .inactive
        keyboardBlocker.stop()
        removeLifecycleObservers()
        closePanels()
    }

    private func presentPanels(on screens: [NSScreen]) {
        closePanels()
        for screen in screens {
            let panel = CleaningOverlayPanel(
                contentRect: screen.frame,
                styleMask: [.borderless],
                backing: .buffered,
                defer: false
            )
            panel.level = NSWindow.Level(rawValue: NSWindow.Level.screenSaver.rawValue + 1)
            panel.collectionBehavior = [
                .canJoinAllSpaces,
                .fullScreenAuxiliary,
                .stationary,
                .ignoresCycle
            ]
            panel.backgroundColor = .clear
            panel.isOpaque = false
            panel.hasShadow = false
            panel.hidesOnDeactivate = false
            panel.isReleasedWhenClosed = false
            panel.contentView = NSHostingView(
                rootView: CleaningModeView(
                    state: state,
                    onUnlock: { [weak self] in self?.stop() },
                    onOpenAccessibilitySettings: { [weak self] in
                        self?.openAccessibilitySettings()
                    }
                )
            )
            panel.orderFrontRegardless()
            panels.append(panel)
        }
        NSApplication.shared.activate(ignoringOtherApps: true)
        panels.first?.makeKeyAndOrderFront(nil)
    }

    private func closePanels() {
        for panel in panels {
            panel.orderOut(nil)
            panel.contentView = nil
            panel.close()
        }
        panels.removeAll()
    }

    private func openAccessibilitySettings() {
        stop()
        if let url = URL(
            string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility"
        ) {
            NSWorkspace.shared.open(url)
        }
    }

    private func installLifecycleObservers() {
        removeLifecycleObservers()
        let workspaceCenter = NSWorkspace.shared.notificationCenter
        let stopNotifications: [Notification.Name] = [
            NSWorkspace.willSleepNotification,
            NSWorkspace.screensDidSleepNotification,
            NSWorkspace.sessionDidResignActiveNotification
        ]
        for name in stopNotifications {
            observers.append(
                workspaceCenter.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                    MainActor.assumeIsolated { self?.stop() }
                }
            )
        }
        observers.append(
            NotificationCenter.default.addObserver(
                forName: NSApplication.didChangeScreenParametersNotification,
                object: nil,
                queue: .main
            ) { [weak self] _ in
                MainActor.assumeIsolated {
                    guard let self, self.isActive else { return }
                    let screens = self.screenProvider()
                    if screens.isEmpty {
                        self.stop()
                    } else {
                        self.presentPanels(on: screens)
                    }
                }
            }
        )
    }

    private func removeLifecycleObservers() {
        let workspaceCenter = NSWorkspace.shared.notificationCenter
        for observer in observers {
            workspaceCenter.removeObserver(observer)
            NotificationCenter.default.removeObserver(observer)
        }
        observers.removeAll()
    }
}

private final class CleaningOverlayPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
}
