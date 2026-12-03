import Carbon
import Combine
import Foundation

@MainActor
final class SlowPastePreferences: ObservableObject {
    static let shared = SlowPastePreferences()

    static let defaultShortcut = LauncherShortcut(
        keyCode: UInt32(kVK_ANSI_V),
        modifiers: UInt32(controlKey | optionKey),
        keyLabel: "V"
    )

    @Published var enabled: Bool { didSet { save() } }
    @Published var shortcut: LauncherShortcut { didSet { save() } }
    @Published var delayMilliseconds: Double { didSet { save() } }
    @Published var humanJitter: Bool { didSet { save() } }
    @Published var stopOnAppSwitch: Bool { didSet { save() } }
    @Published var hotKeyError: String?
    @Published var isRecordingShortcut = false { didSet { onChange?() } }

    var onChange: (() -> Void)?
    private let defaults: UserDefaults
    private static let prefix = "nool.slowPaste."

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        enabled = defaults.object(forKey: Self.prefix + "enabled") as? Bool ?? true
        if let data = defaults.data(forKey: Self.prefix + "shortcut"),
           let saved = try? JSONDecoder().decode(LauncherShortcut.self, from: data),
           saved.isValid {
            shortcut = saved
        } else {
            shortcut = Self.defaultShortcut
        }
        let savedDelay = defaults.object(forKey: Self.prefix + "delayMs") as? Double ?? 60
        delayMilliseconds = min(max(savedDelay, 10), 250)
        humanJitter = defaults.object(forKey: Self.prefix + "humanJitter") as? Bool ?? true
        stopOnAppSwitch = defaults.object(forKey: Self.prefix + "stopOnAppSwitch") as? Bool ?? true
    }

    private func save() {
        defaults.set(enabled, forKey: Self.prefix + "enabled")
        if let data = try? JSONEncoder().encode(shortcut) {
            defaults.set(data, forKey: Self.prefix + "shortcut")
        }
        defaults.set(min(max(delayMilliseconds, 10), 250), forKey: Self.prefix + "delayMs")
        defaults.set(humanJitter, forKey: Self.prefix + "humanJitter")
        defaults.set(stopOnAppSwitch, forKey: Self.prefix + "stopOnAppSwitch")
        onChange?()
    }
}
