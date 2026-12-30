import Foundation

enum Layout: String, Codable { case automatic, jis, us }

extension Keycode {
    static func usage(_ code: UInt16, layout: Layout) -> Keycode? {
        if layout != .us, let key = jis[code] { return key }
        return common[code]
    }

    private static let jis: [UInt16: Keycode] = [
        93: .jisYen, 94: .jisRo, 95: .keypadComma, 102: .eisu, 104: .kana
    ]
    private static let common: [UInt16: Keycode] = [
        114: .insert, 115: .home, 116: .pageUp, 117: .forwardDelete, 119: .end, 121: .pageDown,
        0x00: .a, 0x0B: .b, 0x08: .c, 0x02: .d, 0x0E: .e, 0x03: .f, 0x05: .g, 0x04: .h,
        0x22: .i, 0x26: .j, 0x28: .k, 0x25: .l, 0x2E: .m, 0x2D: .n, 0x1F: .o, 0x23: .p,
        0x0C: .q, 0x0F: .r, 0x01: .s, 0x11: .t, 0x20: .u, 0x09: .v, 0x0D: .w, 0x07: .x,
        0x10: .y, 0x06: .z,
        0x12: .digit1, 0x13: .digit2, 0x14: .digit3, 0x15: .digit4, 0x17: .digit5,
        0x16: .digit6, 0x1A: .digit7, 0x1C: .digit8, 0x19: .digit9, 0x1D: .digit0,
        0x24: .return, 0x4C: .keypadEnter,
        0x35: .escape, 0x33: .backspace, 0x30: .tab, 0x31: .space,
        0x1B: .minus, 0x18: .equal, 0x21: .leftBracket, 0x1E: .rightBracket,
        0x2A: .backslash, 0x29: .semicolon, 0x27: .quote, 0x32: .grave,
        0x2B: .comma, 0x2F: .period, 0x2C: .slash, 0x39: .capsLock,
        0x7A: .f1, 0x78: .f2, 0x63: .f3, 0x76: .f4, 0x60: .f5, 0x61: .f6,
        0x62: .f7, 0x64: .f8, 0x65: .f9, 0x6D: .f10, 0x67: .f11, 0x6F: .f12,
        0x7C: .rightArrow, 0x7B: .leftArrow, 0x7D: .downArrow, 0x7E: .upArrow
    ]
}

struct Hotkey: Codable, Equatable {
    var code: UInt16
    // HID low nibble, independent of left/right.
    var modifiers: UInt8
    static let toggle = Hotkey(code: 49, modifiers: 5)
    static let emergency = Hotkey(code: 53, modifiers: 5)
    static let names: [UInt16: String] = [
        49: "Space", 53: "Esc", 36: "Return", 4: "H", 35: "P", 38: "J", 40: "K",
        96: "F5", 97: "F6", 98: "F7", 100: "F8", 101: "F9", 109: "F10"
    ]
    var modifierLabel: String {
        [("⌃",1), ("⌥",4), ("⇧",2), ("⌘",8)]
            .filter { modifiers & UInt8($0.1) != 0 }.map(\.0).joined()
    }
    var label: String { modifierLabel + (Self.names[code] ?? "—") }
}

struct Preferences: Codable, Equatable {
    var schemaVersion = 1
    var toggle = Hotkey.toggle
    var emergency = Hotkey.emergency
    var pointerSpeed = 1.0
    var scrollSpeed = 1.0
    var invertScroll = false
    var hideCursor = true
    var hud = true
    var notify = true
    var layout = Layout.automatic
    var peer: UUID?
    var name = "iPhone Duo"
    var onboarded = false

    var validShortcuts: Bool {
        toggle != emergency && [toggle, emergency].allSatisfy {
            Hotkey.names[$0.code] != nil && $0.modifiers < 16 && $0.modifiers.nonzeroBitCount >= 2
        }
    }

    static func load(_ defaults: UserDefaults = .standard) -> Self {
        guard let data = defaults.data(forKey: "preferences"),
              var value = try? JSONDecoder().decode(Self.self, from: data),
              value.schemaVersion == 1 else { return Self() }
        if !value.validShortcuts {
            value.toggle = .toggle
            value.emergency = .emergency
        }
        return value
    }

    func save(_ defaults: UserDefaults = .standard) {
        defaults.set(try? JSONEncoder().encode(self), forKey: "preferences")
    }
}

struct PointerTransform {
    private var fractions = SIMD3<Double>.zero

    mutating func move(_ x: Double, _ y: Double, _ wheel: Double, buttons: MouseButtons,
                       settings: Preferences) -> [MouseReport]? {
        let scale = settings.scrollSpeed * (settings.invertScroll ? -1 : 1)
        fractions += SIMD3(x * settings.pointerSpeed, y * settings.pointerSpeed, wheel * scale)
        // Never allocate an unbounded batch in the event tap.
        guard max(abs(fractions.x), abs(fractions.y), abs(fractions.z)) <= 127 * 128 else { return nil }
        var reports: [MouseReport] = []
        while max(abs(fractions.x), abs(fractions.y), abs(fractions.z)) >= 1 {
            let step = fractions.rounded(.towardZero).clamped(lowerBound: .init(repeating: -127),
                                                               upperBound: .init(repeating: 127))
            fractions -= step
            reports.append(MouseReport(buttons: buttons, dX: Int8(step.x), dY: Int8(step.y), wheel: Int8(step.z)))
        }
        return reports
    }
}

enum Input {
    case key(UInt16, down: Bool, repeated: Bool = false)
    case flags
    case button(Int, down: Bool)
    case motion(Double, Double, wheel: Double = 0)
}

@MainActor final class InputRouter {
    let coordinator: SwitchCoordinator
    var settings = Preferences()
    private var keys: Set<UInt16> = []
    private var buttons: Set<Int> = []
    private var modifiers = KeyboardModifiers()
    private var swallowed: Set<UInt16> = []
    private var swallowedButtons: Set<Int> = []
    private var waiting = false
    private var keyboard = KeyboardReport.zero
    private var pointer = PointerTransform()
    var idle: Bool { keys.isEmpty && buttons.isEmpty && modifiers.isEmpty && swallowed.isEmpty && swallowedButtons.isEmpty }

    static let escapeDelay: Duration = .seconds(1)
    var escapeHolding: (Bool) -> Void = { _ in }
    private let holdDuration: Duration
    private var hold: Task<Void, Never>?

    init(_ coordinator: SwitchCoordinator, holdDuration: Duration = InputRouter.escapeDelay) {
        self.coordinator = coordinator
        self.holdDuration = holdDuration
    }

    // Delay a bare Escape until release so the return gesture never dismisses an iPhone dialog.
    private func beginHold() {
        let generation = coordinator.generation
        hold = Task { [weak self, holdDuration] in
            do { try await Task.sleep(for: holdDuration) } catch { return }
            guard let self, !Task.isCancelled, coordinator.remote,
                  coordinator.generation == generation else { return }
            endHold()
            coordinator.local()
        }
        escapeHolding(true)
    }

    private func endHold() {
        guard let hold else { return }
        hold.cancel()
        self.hold = nil
        escapeHolding(false)
    }

    private func forwardPendingEscape() {
        guard hold != nil else { return }
        endHold()
        guard keyboard.keys.count < 6 else { return }
        keyboard.keys.append(.escape)
        coordinator.submit(.keyboard(keyboard))
    }

    func reset(leavingRemote: Bool = false) {
        endHold()
        if leavingRemote {
            // Do not leak repeats or orphaned releases into a Mac application.
            swallowed.formUnion(keys)
            swallowedButtons.formUnion(buttons)
            keys.removeAll()
            buttons.removeAll()
        }
        waiting = false
        keyboard = .zero
        pointer = PointerTransform()
    }

    func captureStopped() {
        reset()
        keys.removeAll()
        buttons.removeAll()
        swallowed.removeAll()
        swallowedButtons.removeAll()
        modifiers = []
    }

    private var mask: MouseButtons {
        MouseButtons(rawValue: buttons.reduce(UInt8(0)) { $0 | (0..<3 ~= $1 ? 1 << $1 : 0) })
    }

    // true suppresses the original event. Local state contains only currently held keys.
    func consume(_ input: Input, flags: KeyboardModifiers) -> Bool {
        let remote = coordinator.remote
        modifiers = flags
        defer {
            if waiting && idle {
                waiting = false
                coordinator.toggle()
            }
        }

        switch input {
        case let .key(code, down, repeated):
            if swallowed.contains(code) {
                if !down { swallowed.remove(code) }
                return true
            }
            if repeated { return remote }
            if remote && code == 53 && down && flags.isEmpty && !keys.contains(code) {
                keys.insert(code)
                beginHold()
                return true
            }
            if code == 53 && down && hold != nil { return true }
            forwardPendingEscape()
            let chord = Hotkey(code: code, modifiers: flags.rawValue & 15 | flags.rawValue >> 4)
            if down && !keys.contains(code) && (chord == settings.emergency || chord == settings.toggle) {
                swallowed.insert(code)
                if chord == settings.emergency || coordinator.mode != .local || waiting {
                    waiting = false
                    coordinator.local()
                } else if coordinator.peer != nil {
                    waiting = true
                } else {
                    coordinator.toggle()
                }
                return true
            }
            if down { keys.insert(code) } else { keys.remove(code) }
            guard remote, let key = Keycode.usage(code, layout: settings.layout) else { return remote }
            if down {
                guard !keyboard.keys.contains(key), keyboard.keys.count < 6 else { return true }
                keyboard.keys.append(key)
            } else {
                keyboard.keys.removeAll { $0 == key }
            }
            keyboard.modifiers = flags
            coordinator.submit(.keyboard(keyboard))

        case .flags:
            if !flags.isEmpty { forwardPendingEscape() }
            // Hold prospective shortcut modifiers until an actual key or mouse action uses them.
            let possible = settings.toggle.modifiers | settings.emergency.modifiers
            let deferred = KeyboardModifiers(rawValue: possible | possible << 4)
            if remote {
                let active = flags.subtracting(deferred).union(keyboard.modifiers.intersection(flags))
                syncModifiers(active)
            }
        case let .button(index, down):
            forwardPendingEscape()
            if swallowedButtons.contains(index) {
                if !down { swallowedButtons.remove(index) }
                return true
            }
            if down { buttons.insert(index) } else { buttons.remove(index) }
            if remote && (0..<3).contains(index) {
                syncModifiers(flags)
                coordinator.submit(.mouse(MouseReport(buttons: mask)))
            }
        case let .motion(x, y, wheel):
            guard remote else { return false }
            if wheel != 0 || !buttons.isEmpty { syncModifiers(flags) }
            guard let reports = pointer.move(x, y, wheel, buttons: mask, settings: settings) else {
                coordinator.local("移動量が大きすぎるためMacに戻りました")
                return true
            }
            for report in reports { coordinator.submit(.mouse(report)) }
        }
        return remote
    }

    private func syncModifiers(_ value: KeyboardModifiers) {
        guard keyboard.modifiers != value else { return }
        keyboard.modifiers = value
        coordinator.submit(.keyboard(keyboard))
    }
}
