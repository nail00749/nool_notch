import AppKit
import Carbon
import CoreGraphics

enum CleaningKeyboardBlockMode: Equatable, Sendable {
    case inactive
    case systemWide
    case windowOnly
}

@MainActor
protocol CleaningKeyboardBlocking: AnyObject {
    var mode: CleaningKeyboardBlockMode { get }
    func start(
        onBlockedKeyPress: @escaping @MainActor () -> Void,
        onEmergencyUnlock: @escaping @MainActor () -> Void
    ) -> CleaningKeyboardBlockMode
    func stop()
}

/// Blocks keyboard events globally via CGEventTap when Accessibility is granted,
/// falling back to a local NSEvent monitor inside the fullscreen overlay window.
@MainActor
final class SystemCleaningKeyboardBlocker: CleaningKeyboardBlocking {
    private static let blockedCGEventRawValues: [UInt32] = [
        CGEventType.keyDown.rawValue,
        CGEventType.keyUp.rawValue,
        CGEventType.flagsChanged.rawValue,
        CGEventType.rightMouseDown.rawValue,
        CGEventType.rightMouseUp.rawValue,
        CGEventType.rightMouseDragged.rawValue,
        CGEventType.otherMouseDown.rawValue,
        CGEventType.otherMouseUp.rawValue,
        CGEventType.otherMouseDragged.rawValue,
        CGEventType.scrollWheel.rawValue,
        14, // NX_SYSDEFINED (media, brightness, volume keys)
        18, // NSEvent.EventType.rotate
        19, // NSEvent.EventType.beginGesture
        20, // NSEvent.EventType.endGesture
        29, // NSEvent.EventType.gesture (trackpad swipes, Mission Control, Spaces)
        30, // NSEvent.EventType.magnify
        31, // NSEvent.EventType.swipe
        32, // NSEvent.EventType.smartMagnify
        34  // NSEvent.EventType.pressure (Force Touch)
    ]

    static var blockedCGEventMask: CGEventMask {
        blockedCGEventRawValues.reduce(0) { mask, rawValue in
            mask | (CGEventMask(1) << CGEventMask(rawValue))
        }
    }

    private nonisolated static let emergencyKeyCode = Int64(kVK_ANSI_L)
    private nonisolated static let emergencyModifiers: CGEventFlags = [.maskControl, .maskAlternate, .maskCommand]

    private(set) var mode: CleaningKeyboardBlockMode = .inactive
    private var eventTap: CFMachPort?
    private var runLoopSource: CFRunLoopSource?
    private var localMonitor: Any?
    private var onBlockedKeyPress: (@MainActor () -> Void)?
    private var onEmergencyUnlock: (@MainActor () -> Void)?
    private var lastFeedbackAt: CFAbsoluteTime = 0

    func start(
        onBlockedKeyPress: @escaping @MainActor () -> Void,
        onEmergencyUnlock: @escaping @MainActor () -> Void
    ) -> CleaningKeyboardBlockMode {
        stop()
        self.onBlockedKeyPress = onBlockedKeyPress
        self.onEmergencyUnlock = onEmergencyUnlock

        if installEventTap() {
            mode = .systemWide
            return mode
        }

        installLocalFallbackMonitor()
        mode = .windowOnly
        return mode
    }

    func stop() {
        if let localMonitor {
            NSEvent.removeMonitor(localMonitor)
            self.localMonitor = nil
        }
        if let eventTap {
            CGEvent.tapEnable(tap: eventTap, enable: false)
        }
        if let runLoopSource {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), runLoopSource, .commonModes)
            self.runLoopSource = nil
        }
        eventTap = nil
        onBlockedKeyPress = nil
        onEmergencyUnlock = nil
        mode = .inactive
    }

    nonisolated static func isEmergencyUnlockKey(keyCode: Int64, flags: CGEventFlags) -> Bool {
        guard keyCode == emergencyKeyCode else { return false }
        let relevant: CGEventFlags = [.maskControl, .maskAlternate, .maskCommand, .maskShift]
        return flags.intersection(relevant) == emergencyModifiers
    }

    static func isEmergencyUnlockEvent(_ event: NSEvent) -> Bool {
        guard event.type == .keyDown, Int64(event.keyCode) == emergencyKeyCode else { return false }
        let relevant: NSEvent.ModifierFlags = [.control, .option, .command, .shift]
        return event.modifierFlags.intersection(relevant) == [.control, .option, .command]
    }

    private func installEventTap() -> Bool {
        let mask = Self.blockedCGEventMask

        let callback: CGEventTapCallBack = { _, type, event, userInfo in
            guard let userInfo else { return Unmanaged.passUnretained(event) }
            let blocker = Unmanaged<SystemCleaningKeyboardBlocker>
                .fromOpaque(userInfo)
                .takeUnretainedValue()
            return blocker.handleTapEvent(type: type, event: event)
        }

        guard let tap = CGEvent.tapCreate(
            tap: .cgSessionEventTap,
            place: .headInsertEventTap,
            options: .defaultTap,
            eventsOfInterest: mask,
            callback: callback,
            userInfo: Unmanaged.passUnretained(self).toOpaque()
        ) else {
            return false
        }

        guard let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0) else {
            return false
        }

        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        CGEvent.tapEnable(tap: tap, enable: true)
        eventTap = tap
        runLoopSource = source
        return true
    }

    private func installLocalFallbackMonitor() {
        let mask: NSEvent.EventTypeMask = [
            .keyDown, .keyUp, .flagsChanged,
            .scrollWheel, .gesture, .magnify, .swipe, .rotate,
            .beginGesture, .endGesture, .smartMagnify, .pressure,
            .rightMouseDown, .rightMouseUp, .rightMouseDragged,
            .otherMouseDown, .otherMouseUp, .otherMouseDragged
        ]
        localMonitor = NSEvent.addLocalMonitorForEvents(matching: mask) { [weak self] event in
            guard let self else { return event }
            if Self.isEmergencyUnlockEvent(event) {
                self.onEmergencyUnlock?()
                return nil
            }
            if event.type == .keyDown {
                self.notifyBlockedKeyPress()
            }
            return nil
        }
    }

    nonisolated private func handleTapEvent(
        type: CGEventType,
        event: CGEvent
    ) -> Unmanaged<CGEvent>? {
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            Task { @MainActor [weak self] in
                if let tap = self?.eventTap {
                    CGEvent.tapEnable(tap: tap, enable: true)
                }
            }
            return Unmanaged.passUnretained(event)
        }

        if type == .keyDown {
            let keyCode = event.getIntegerValueField(.keyboardEventKeycode)
            if Self.isEmergencyUnlockKey(keyCode: keyCode, flags: event.flags) {
                Task { @MainActor [weak self] in
                    self?.onEmergencyUnlock?()
                }
                return nil
            }
            Task { @MainActor [weak self] in
                self?.notifyBlockedKeyPress()
            }
        }

        return nil
    }

    private func notifyBlockedKeyPress() {
        let now = CFAbsoluteTimeGetCurrent()
        guard now - lastFeedbackAt >= 0.12 else { return }
        lastFeedbackAt = now
        onBlockedKeyPress?()
    }
}
