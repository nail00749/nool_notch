import AppKit
import ApplicationServices
import Carbon
import Combine

enum SlowPasteKeyAction: Equatable, Sendable {
    case unicode([UniChar])
    case returnKey
    case tabKey
}

struct SlowPasteStep: Equatable, Sendable {
    let action: SlowPasteKeyAction
    let delayMilliseconds: Double
}

enum SlowPasteSchedule {
    static let maximumCharacters = 20_000
    private static let pauseCharacters: Set<Character> = [".", ",", "!", "?", ";", ":", "\n"]

    static func steps(
        for rawText: String,
        baseDelayMs: Double,
        humanJitter: Bool,
        randomUnit: () -> Double = { Double.random(in: 0...1) }
    ) -> [SlowPasteStep] {
        let normalized = rawText
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
        guard !normalized.isEmpty else { return [] }
        let clampedBase = min(max(baseDelayMs, 10), 250)
        let limited = normalized.prefix(maximumCharacters)

        var result: [SlowPasteStep] = []
        result.reserveCapacity(limited.count)
        for char in limited {
            let action: SlowPasteKeyAction
            if char == "\n" {
                action = .returnKey
            } else if char == "\t" {
                action = .tabKey
            } else {
                let units = Array(String(char).utf16)
                guard !units.isEmpty else { continue }
                action = .unicode(units)
            }
            var delay = clampedBase
            if humanJitter {
                let unit = min(max(randomUnit(), 0), 1)
                let factor = 0.65 + unit * 0.75 // 0.65× ... 1.40×
                delay *= factor
                if pauseCharacters.contains(char) {
                    delay *= 1.9
                }
            }
            result.append(SlowPasteStep(action: action, delayMilliseconds: delay))
        }
        return result
    }
}

protocol SlowPasteEventPosting: Sendable {
    func post(_ action: SlowPasteKeyAction) -> Bool
}

struct CGEventSlowPastePoster: SlowPasteEventPosting {
    func post(_ action: SlowPasteKeyAction) -> Bool {
        guard let source = CGEventSource(stateID: .privateState) else { return false }
        switch action {
        case .returnKey:
            return postVirtualKey(CGKeyCode(kVK_Return), source: source)
        case .tabKey:
            return postVirtualKey(CGKeyCode(kVK_Tab), source: source)
        case let .unicode(units):
            // CGEvent keyboardSetUnicodeString supports up to 20 UTF-16 code units per event.
            var offset = 0
            while offset < units.count {
                let end = min(units.count, offset + 20)
                let slice = Array(units[offset..<end])
                guard let down = CGEvent(keyboardEventSource: source, virtualKey: 0, keyDown: true),
                      let up = CGEvent(keyboardEventSource: source, virtualKey: 0, keyDown: false) else {
                    return false
                }
                down.flags = []
                up.flags = []
                slice.withUnsafeBufferPointer { buffer in
                    guard let base = buffer.baseAddress else { return }
                    down.keyboardSetUnicodeString(stringLength: buffer.count, unicodeString: base)
                    up.keyboardSetUnicodeString(stringLength: buffer.count, unicodeString: base)
                }
                down.post(tap: .cghidEventTap)
                up.post(tap: .cghidEventTap)
                offset = end
            }
            return true
        }
    }

    private func postVirtualKey(_ keyCode: CGKeyCode, source: CGEventSource) -> Bool {
        guard let down = CGEvent(keyboardEventSource: source, virtualKey: keyCode, keyDown: true),
              let up = CGEvent(keyboardEventSource: source, virtualKey: keyCode, keyDown: false) else {
            return false
        }
        down.flags = []
        up.flags = []
        down.post(tap: .cghidEventTap)
        up.post(tap: .cghidEventTap)
        return true
    }
}

private let slowPasteHotKeySignature: OSType = 0x4E4F5350 // "NOSP"

private func slowPasteHotKeyHandler(
    _ next: EventHandlerCallRef?,
    _ event: EventRef?,
    _ context: UnsafeMutableRawPointer?
) -> OSStatus {
    guard let event, let context else { return OSStatus(eventNotHandledErr) }
    var identifier = EventHotKeyID()
    let status = GetEventParameter(
        event,
        EventParamName(kEventParamDirectObject),
        EventParamType(typeEventHotKeyID),
        nil,
        MemoryLayout<EventHotKeyID>.size,
        nil,
        &identifier
    )
    guard status == noErr, identifier.signature == slowPasteHotKeySignature else {
        return OSStatus(eventNotHandledErr)
    }
    let controller = Unmanaged<SlowPasteController>.fromOpaque(context).takeUnretainedValue()
    MainActor.assumeIsolated { controller.handleHotKeyPress() }
    return noErr
}

@MainActor
final class SlowPasteController {
    private let preferences: SlowPastePreferences
    private let poster: any SlowPasteEventPosting
    private let accessibilityTrusted: () -> Bool
    private let clipboardReader: () -> String?
    private let frontmostPID: () -> pid_t?
    private let modifierFlags: () -> NSEvent.ModifierFlags

    private var hotKey: EventHotKeyRef?
    private var handler: EventHandlerRef?
    private var registeredShortcut: LauncherShortcut?
    private var typingTask: Task<Void, Never>?
    private var escapeMonitor: Any?
    private var started = false

    private(set) var isTyping = false

    init(
        preferences: SlowPastePreferences = .shared,
        poster: any SlowPasteEventPosting = CGEventSlowPastePoster(),
        accessibilityTrusted: @escaping () -> Bool = { AXIsProcessTrusted() },
        clipboardReader: @escaping () -> String? = { NSPasteboard.general.string(forType: .string) },
        frontmostPID: @escaping () -> pid_t? = { NSWorkspace.shared.frontmostApplication?.processIdentifier },
        modifierFlags: @escaping () -> NSEvent.ModifierFlags = { NSEvent.modifierFlags }
    ) {
        self.preferences = preferences
        self.poster = poster
        self.accessibilityTrusted = accessibilityTrusted
        self.clipboardReader = clipboardReader
        self.frontmostPID = frontmostPID
        self.modifierFlags = modifierFlags
        preferences.onChange = { [weak self] in self?.synchronizeHotKey() }
    }

    func start() {
        guard !started else { return }
        started = true
        synchronizeHotKey()
    }

    func stop() {
        started = false
        cancelTyping()
        unregisterHotKey()
        if let handler { RemoveEventHandler(handler) }
        handler = nil
    }

    func handleHotKeyPress() {
        if isTyping {
            cancelTyping()
            return
        }
        startTypingFromClipboard()
    }

    func startTypingFromClipboard() {
        guard preferences.enabled else { return }
        guard accessibilityTrusted() else {
            preferences.hotKeyError = "Для медленной вставки нужен Универсальный доступ (Accessibility)."
            return
        }
        guard let text = clipboardReader(), !text.isEmpty else { return }

        let steps = SlowPasteSchedule.steps(
            for: text,
            baseDelayMs: preferences.delayMilliseconds,
            humanJitter: preferences.humanJitter
        )
        guard !steps.isEmpty else { return }

        let initialPID = frontmostPID()
        let stopOnAppSwitch = preferences.stopOnAppSwitch
        let poster = self.poster

        cancelTyping()
        isTyping = true
        installEscapeMonitor()

        typingTask = Task { @MainActor [weak self] in
            defer { self?.finishTyping() }
            // Wait until the user releases the hotkey's modifier keys so they don't modify typed characters.
            let releaseDeadline = Date().addingTimeInterval(1.5)
            while !Task.isCancelled && Date() < releaseDeadline {
                let held = self?.modifierFlags().intersection([.command, .option, .control, .shift]) ?? []
                if held.isEmpty { break }
                try? await Task.sleep(for: .milliseconds(20))
            }
            guard !Task.isCancelled else { return }
            try? await Task.sleep(for: .milliseconds(25))

            for step in steps {
                guard !Task.isCancelled, let self else { return }
                if stopOnAppSwitch, let initialPID, self.frontmostPID() != initialPID {
                    return
                }
                let posted = await Task.detached(priority: .userInitiated) {
                    poster.post(step.action)
                }.value
                guard posted, !Task.isCancelled else { return }
                let nanos = UInt64(max(1, step.delayMilliseconds) * 1_000_000)
                try? await Task.sleep(nanoseconds: nanos)
            }
        }
    }

    func cancelTyping() {
        typingTask?.cancel()
        typingTask = nil
        finishTyping()
    }

    func waitForTyping() async {
        await typingTask?.value
    }

    private func finishTyping() {
        isTyping = false
        if let escapeMonitor {
            NSEvent.removeMonitor(escapeMonitor)
            self.escapeMonitor = nil
        }
    }

    private func installEscapeMonitor() {
        guard escapeMonitor == nil else { return }
        escapeMonitor = NSEvent.addGlobalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard event.keyCode == UInt16(kVK_Escape) else { return }
            Task { @MainActor [weak self] in self?.cancelTyping() }
        }
    }

    private func synchronizeHotKey() {
        guard started else { return }
        guard preferences.enabled, !preferences.isRecordingShortcut else {
            unregisterHotKey()
            preferences.hotKeyError = nil
            return
        }
        let shortcut = preferences.shortcut
        if registeredShortcut == shortcut, hotKey != nil { return }
        guard shortcut.isValid else {
            unregisterHotKey()
            preferences.hotKeyError = "Добавьте ⌘, ⌥ или ⌃ к сочетанию клавиш."
            return
        }
        if handler == nil {
            var type = EventTypeSpec(
                eventClass: OSType(kEventClassKeyboard),
                eventKind: UInt32(kEventHotKeyPressed)
            )
            let status = InstallEventHandler(
                GetApplicationEventTarget(),
                slowPasteHotKeyHandler,
                1,
                &type,
                Unmanaged.passUnretained(self).toOpaque(),
                &handler
            )
            guard status == noErr else {
                preferences.hotKeyError = "Не удалось зарегистрировать обработчик горячей клавиши."
                return
            }
        }
        unregisterHotKey()
        let status = RegisterEventHotKey(
            shortcut.keyCode,
            shortcut.modifiers,
            EventHotKeyID(signature: slowPasteHotKeySignature, id: 1),
            GetApplicationEventTarget(),
            0,
            &hotKey
        )
        if status == noErr {
            registeredShortcut = shortcut
            preferences.hotKeyError = nil
        } else {
            preferences.hotKeyError = "Сочетание \(shortcut.title) уже занято. Выберите другое."
        }
    }

    private func unregisterHotKey() {
        if let hotKey { UnregisterEventHotKey(hotKey) }
        hotKey = nil
        registeredShortcut = nil
    }
}
