import AppKit
import Darwin

enum ProcessEnvironmentSanitizer {
    private static let exactKeys: Set<String> = [
        "ELECTRON_RUN_AS_NODE",
        "ELECTRON_NO_ASAR",
        "ELECTRON_NO_ATTACH_CONSOLE",
        "NODE_OPTIONS",
        "NODE_INSPECT_RESUME_ON_START",
        "GEMINI_HOME",
    ]
    private static let keyPrefixes = [
        "T3_ACP_",
        "T3CODE_",
        "ANTIGRAVITY_",
        "AGY_",
    ]

    static func keysToRemove(from environment: [String: String]) -> [String] {
        environment.keys.filter { key in
            exactKeys.contains(key) || keyPrefixes.contains(where: { key.hasPrefix($0) })
        }.sorted()
    }

    /// Removes inherited Electron/IDE/agent variables so apps launched from Dock,
    /// Launcher, or Workspaces via NSWorkspace do not inherit them (for example,
    /// `ELECTRON_RUN_AS_NODE=1` makes Electron apps exit immediately without a window).
    static func sanitizeCurrentProcess() {
        for key in keysToRemove(from: ProcessInfo.processInfo.environment) {
            unsetenv(key)
        }
    }
}

@MainActor
final class NotchAppDelegate: NSObject, NSApplicationDelegate {
    private var coordinator: NotchWindowCoordinator!
    private var launcher: LauncherWindowCoordinator!
    private var screenParametersObserver: NSObjectProtocol?
    private var screenParametersChanges: ScreenParametersChangeObserver?
    private var pendingWidgetOpen = false

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
        AppAppearanceSettings.shared.applyCurrentTheme()
        _ = NooLLinkService.shared
        _ = NooLAirDropCoordinator.shared
        launcher = LauncherWindowCoordinator()
        coordinator = NotchWindowCoordinator(launcher: launcher)
        launcher.onOpenSettings = { [weak self] in self?.coordinator.showSettingsWindow(section: .launcher) }
        coordinator.show()
        screenParametersChanges = ScreenParametersChangeObserver { [weak self] in
            self?.coordinator.reposition()
        }
        if pendingWidgetOpen {
            coordinator.openWidgetLimits()
            pendingWidgetOpen = false
        }

        screenParametersObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.screenParametersChanges?.parametersDidChange()
            }
        }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        false
    }

    func application(_ application: NSApplication, open urls: [URL]) {
        guard urls.contains(where: QuotaWidgetLink.opensLimits) else { return }
        guard let coordinator else {
            pendingWidgetOpen = true
            return
        }
        coordinator.openWidgetLimits()
    }

    func applicationWillTerminate(_ notification: Notification) {
        NooLAirDropCoordinator.shared.stop()
        NooLLinkService.shared.stop()
        if let screenParametersObserver {
            NotificationCenter.default.removeObserver(screenParametersObserver)
            self.screenParametersObserver = nil
        }
        screenParametersChanges = nil
        coordinator?.stop()
        launcher?.stop()
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard let launcher else { return .terminateNow }
        Task { @MainActor in
            if let coordinator, !(await coordinator.saveScratchpadBeforeTermination()) {
                sender.reply(toApplicationShouldTerminate: false)
                let alert = NSAlert()
                alert.messageText = "Не удалось сохранить черновик"
                alert.informativeText = "NooL остаётся открытым, чтобы не потерять изменения. Откройте черновик и повторите сохранение."
                alert.addButton(withTitle: "Понятно")
                alert.runModal()
                return
            }
            if let coordinator, !(await coordinator.prepareDisplayTermination()) {
                sender.reply(toApplicationShouldTerminate: false)
                let alert = NSAlert()
                alert.messageText = "Не удалось восстановить настройки дисплеев"
                alert.informativeText = "NooL остаётся открытым, чтобы сохранить возможность возврата. Откройте панель «Дисплеи», повторите возврат настроек и затем завершите приложение."
                alert.addButton(withTitle: "Понятно")
                alert.runModal()
                return
            }
            await CoolingStore.shared.shutdown()
            coordinator?.stop()
            launcher.stop()
            await launcher.waitForWindowOperations()
            await launcher.waitForNetworkOperations()
            await coordinator.waitForFileActions()
            await coordinator.waitForDisplayOperations()
            await coordinator.waitForDockOperations()
            await coordinator.waitForQuotaWidgetPersistence()
            await coordinator.waitForLidEffect()
            await launcher.model.clipboard.waitForPersistence()
            await launcher.model.snippets.waitForPersistence()
            await launcher.model.aiChat.waitForPersistence()
            // Allow owned CLI processes to finish their bounded TERM -> KILL cleanup.
            try? await Task.sleep(for: .milliseconds(1_200))
            sender.reply(toApplicationShouldTerminate: true)
        }
        return .terminateLater
    }
}

@main
@MainActor
struct NotchApp {
    static func main() {
        ProcessEnvironmentSanitizer.sanitizeCurrentProcess()
        let application = NSApplication.shared
        let delegate = NotchAppDelegate()
        application.delegate = delegate
        application.setActivationPolicy(.accessory)
        application.run()
    }
}
