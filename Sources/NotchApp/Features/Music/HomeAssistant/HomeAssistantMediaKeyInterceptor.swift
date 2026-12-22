import AppKit
import CoreGraphics
import Foundation

enum HomeAssistantMediaKeyAction: Equatable, Sendable {
    case playPause
    case nextTrack
    case previousTrack
}

enum HomeAssistantMediaKeyDecision: Equatable, Sendable {
    case passThrough
    case consume
    case trigger(HomeAssistantMediaKeyAction)
}

enum HomeAssistantMediaKeyParser {
    // NX_KEYTYPE_* constants from IOKit/hidsystem/ev_keymap.h
    private static let nxKeyTypePlay = 16
    private static let nxKeyTypeNext = 17
    private static let nxKeyTypePrevious = 18
    private static let nxKeyTypeFast = 19
    private static let nxKeyTypeRewind = 20

    static func decide(
        subtype: Int16,
        data1: Int,
        flags: CGEventFlags
    ) -> HomeAssistantMediaKeyDecision {
        guard subtype == 8 else { return .passThrough }

        // Handle plain media keys (ignore when Command/Control/Option are held).
        guard !flags.contains(.maskCommand),
              !flags.contains(.maskControl),
              !flags.contains(.maskAlternate) else {
            return .passThrough
        }

        let keyCode = (data1 & 0xFFFF_0000) >> 16
        let keyFlags = data1 & 0x0000_FFFF
        let keyState = (keyFlags & 0xFF00) >> 8
        let isRepeat = (keyFlags & 0x1) != 0

        let action: HomeAssistantMediaKeyAction
        switch keyCode {
        case nxKeyTypePlay:
            action = .playPause
        case nxKeyTypeNext, nxKeyTypeFast:
            action = .nextTrack
        case nxKeyTypePrevious, nxKeyTypeRewind:
            action = .previousTrack
        default:
            return .passThrough
        }

        // 0xA = keyDown, 0xB = keyUp
        if keyState == 0xA, !isRepeat {
            return .trigger(action)
        }
        if keyState == 0xA || keyState == 0xB {
            return .consume
        }
        return .passThrough
    }
}

@MainActor
final class HomeAssistantMediaKeyInterceptor {
    private static let sysDefinedEventMask: CGEventMask = 1 << 14

    private var eventTap: CFMachPort?
    private var runLoopSource: CFRunLoopSource?
    private var onAction: ((HomeAssistantMediaKeyAction) -> Void)?

    var isActive: Bool { eventTap != nil }

    @discardableResult
    func start(onAction: @escaping (HomeAssistantMediaKeyAction) -> Void) -> Bool {
        stop()
        self.onAction = onAction

        let callback: CGEventTapCallBack = { _, type, event, userInfo in
            guard let userInfo else { return Unmanaged.passUnretained(event) }
            let interceptor = Unmanaged<HomeAssistantMediaKeyInterceptor>
                .fromOpaque(userInfo)
                .takeUnretainedValue()
            return interceptor.handleEvent(type: type, event: event)
        }

        guard let tap = CGEvent.tapCreate(
            tap: .cgSessionEventTap,
            place: .headInsertEventTap,
            options: .defaultTap,
            eventsOfInterest: Self.sysDefinedEventMask,
            callback: callback,
            userInfo: Unmanaged.passUnretained(self).toOpaque()
        ) else {
            self.onAction = nil
            return false
        }

        guard let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0) else {
            CFMachPortInvalidate(tap)
            self.onAction = nil
            return false
        }

        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        CGEvent.tapEnable(tap: tap, enable: true)
        eventTap = tap
        runLoopSource = source
        return true
    }

    func stop() {
        if let tap = eventTap {
            CGEvent.tapEnable(tap: tap, enable: false)
            CFMachPortInvalidate(tap)
            eventTap = nil
        }
        if let source = runLoopSource {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes)
            runLoopSource = nil
        }
        onAction = nil
    }

    private func handleEvent(type: CGEventType, event: CGEvent) -> Unmanaged<CGEvent>? {
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            if let tap = eventTap {
                CGEvent.tapEnable(tap: tap, enable: true)
            }
            return Unmanaged.passUnretained(event)
        }

        guard type.rawValue == 14,
              let nsEvent = NSEvent(cgEvent: event) else {
            return Unmanaged.passUnretained(event)
        }

        let combinedFlags = event.flags
            .union(CGEventSource.flagsState(.combinedSessionState))
            .union(CGEventSource.flagsState(.hidSystemState))

        let decision = HomeAssistantMediaKeyParser.decide(
            subtype: nsEvent.subtype.rawValue,
            data1: nsEvent.data1,
            flags: combinedFlags
        )

        switch decision {
        case .passThrough:
            return Unmanaged.passUnretained(event)
        case .consume:
            return nil
        case .trigger(let action):
            let handler = onAction
            DispatchQueue.main.async {
                handler?(action)
            }
            return nil
        }
    }
}
