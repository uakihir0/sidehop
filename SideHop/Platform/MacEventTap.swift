import AppKit
import Carbon.HIToolbox
import CoreGraphics

extension KeyboardModifiers {
    init(_ flags: CGEventFlags) {
        self.init()
        // Device-dependent masks from IOKit/hidsystem/IOLLEvent.h.
        func add(_ aggregate: CGEventFlags, _ left: UInt64, _ right: UInt64,
                 _ l: KeyboardModifiers, _ r: KeyboardModifiers) {
            guard flags.contains(aggregate) else { return }
            if flags.rawValue & left != 0 || flags.rawValue & right == 0 { insert(l) }
            if flags.rawValue & right != 0 { insert(r) }
        }
        add(.maskShift, 2, 4, .leftShift, .rightShift)
        add(.maskControl, 1, 0x2000, .leftCtrl, .rightCtrl)
        add(.maskAlternate, 0x20, 0x40, .leftAlt, .rightAlt)
        add(.maskCommand, 8, 0x10, .leftGUI, .rightGUI)
    }
}

@MainActor final class MacEventTap {
    private var port: CFMachPort?
    private var source: CFRunLoopSource?
    private let router: InputRouter
    private var cursorHidden = false

    init(_ router: InputRouter) { self.router = router }

    var active: Bool { port.map { CGEvent.tapIsEnabled(tap: $0) } ?? false }
    var safe: Bool { active && !IsSecureEventInputEnabled() && router.idle }

    func setCursorHidden(_ hidden: Bool) {
        guard cursorHidden != hidden else { return }
        cursorHidden = hidden
        if hidden { NSCursor.hide() } else { NSCursor.unhide() }
    }

    func start() {
        guard !active else { return }
        stop()
        let types: [CGEventType] = [
            .keyDown, .keyUp, .flagsChanged, .mouseMoved, .leftMouseDragged, .rightMouseDragged,
            .otherMouseDragged, .leftMouseDown, .leftMouseUp, .rightMouseDown, .rightMouseUp,
            .otherMouseDown, .otherMouseUp, .scrollWheel
        ]
        let mask = types.reduce(CGEventMask(0)) { $0 | 1 << $1.rawValue }
        guard let tap = CGEvent.tapCreate(
            tap: .cgSessionEventTap, place: .headInsertEventTap, options: .defaultTap,
            eventsOfInterest: mask, callback: { _, type, event, context in
                guard let context else { return .passUnretained(event) }
                // Source is installed only on the main run loop.
                let suppress = MainActor.assumeIsolated {
                    Unmanaged<MacEventTap>.fromOpaque(context).takeUnretainedValue().consume(type, event)
                }
                return suppress ? nil : .passUnretained(event)
            }, userInfo: Unmanaged.passUnretained(self).toOpaque()
        ), let source = CFMachPortCreateRunLoopSource(nil, tap, 0) else { return }
        self.port = tap
        self.source = source
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        CGEvent.tapEnable(tap: tap, enable: true)
    }

    func stop() {
        if let port { CFMachPortInvalidate(port) }
        if let source { CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes) }
        port = nil
        source = nil
        router.captureStopped()
        setCursorHidden(false)
    }

    private func consume(_ type: CGEventType, _ event: CGEvent) -> Bool {
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput || IsSecureEventInputEnabled() {
            if router.coordinator.mode != .local { router.coordinator.local("入力監視が中断されました") }
            router.captureStopped()
            return false
        }
        let input: Input
        switch type {
        case .keyDown, .keyUp:
            input = .key(UInt16(truncatingIfNeeded: event.getIntegerValueField(.keyboardEventKeycode)),
                         down: type == .keyDown,
                         repeated: type == .keyDown && event.getIntegerValueField(.keyboardEventAutorepeat) != 0)
        case .flagsChanged: input = .flags
        case .leftMouseDown, .rightMouseDown, .otherMouseDown, .leftMouseUp, .rightMouseUp, .otherMouseUp:
            input = .button(Int(event.getIntegerValueField(.mouseEventButtonNumber)),
                            down: type == .leftMouseDown || type == .rightMouseDown || type == .otherMouseDown)
        case .mouseMoved, .leftMouseDragged, .rightMouseDragged, .otherMouseDragged:
            guard router.coordinator.remote else { return false }
            input = .motion(event.getDoubleValueField(.mouseEventDeltaX), event.getDoubleValueField(.mouseEventDeltaY))
        case .scrollWheel:
            guard router.coordinator.remote else { return false }
            let continuous = event.getIntegerValueField(.scrollWheelEventIsContinuous) != 0
            let delta = continuous ? event.getDoubleValueField(.scrollWheelEventPointDeltaAxis1) / 10
                                   : event.getDoubleValueField(.scrollWheelEventDeltaAxis1)
            input = .motion(0, 0, wheel: delta)
        default: return false
        }
        return router.consume(input, flags: KeyboardModifiers(event.flags))
    }
}
