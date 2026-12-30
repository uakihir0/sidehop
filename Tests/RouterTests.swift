import Foundation
import Testing
@testable import SideHopCore

@MainActor struct RouterTests {
    let t = MockHIDTransport()
    @Test func shortcutWaitsForReleasesAndIgnoresRepeat() {
        let c = t.coordinator()
        let r = InputRouter(c)
        c.canCapture = { [weak r] in r?.idle == true }
        let flags: KeyboardModifiers = [.leftCtrl, .rightAlt]
        #expect(!r.consume(.button(0, down: true), flags: []))
        #expect(!r.consume(.key(0, down: true), flags: []))
        #expect(r.consume(.key(49, down: true), flags: flags))
        #expect(r.consume(.key(49, down: true, repeated: true), flags: flags))
        #expect(!r.consume(.flags, flags: []))
        #expect(r.consume(.key(49, down: false), flags: []))
        #expect(!r.consume(.button(0, down: false), flags: []))
        #expect(c.mode == .local)
        #expect(!r.consume(.key(0, down: false), flags: []))
        c.drain(c.generation)
        #expect(c.remote)
        #expect(r.consume(.flags, flags: flags))
        c.drain(c.generation)
        #expect(t.received == Report.releases + Report.releases)
        t.result = .backpressure
        #expect(r.consume(.key(53, down: true), flags: flags))
        #expect(!c.remote)
        #expect(r.consume(.key(53, down: false), flags: []))
    }

    @Test func modifiersAndDrag() {
        let c = t.coordinator()
        let r = InputRouter(c)
        c.toggle()
        c.drain(c.generation)
        t.received = []
        let mods: KeyboardModifiers = [.rightShift, .leftCtrl]
        #expect(r.consume(.key(0, down: true), flags: mods))
        #expect(r.consume(.key(0, down: true, repeated: true), flags: mods))
        #expect(r.consume(.key(0, down: false), flags: mods))
        #expect(r.consume(.flags, flags: []))
        #expect(r.consume(.button(0, down: true), flags: []))
        #expect(r.consume(.motion(1, 2), flags: []))
        #expect(r.consume(.motion(4, 5), flags: []))
        #expect(r.consume(.button(0, down: false), flags: []))
        c.drain(c.generation)
        #expect(t.received == [
            .keyboard(KeyboardReport(modifiers: mods, keys: [.a])),
            .keyboard(KeyboardReport(modifiers: mods)), .keyboard(.zero),
            .mouse(MouseReport(buttons: .left)), .mouse(MouseReport(buttons: .left, dX: 5, dY: 7)),
            .mouse(.zero)
        ])
    }

    @Test func pointerFractions() {
        var p = PointerTransform()
        var s = Preferences()
        s.invertScroll = true
        #expect(p.move(0.6, 0, 0, buttons: [], settings: s) == [])
        #expect(p.move(254.5, -128, 1, buttons: [], settings: s) == [
            MouseReport(dX: 127, dY: -127, wheel: -1), MouseReport(dX: 127, dY: -1), MouseReport(dX: 1)
        ])
        #expect(p.move(1e8, 0, 0, buttons: [], settings: s) == nil)
    }

    @Test func jisAndSpecialKeys() {
        let usages: [UInt16: UInt8] = [93: 0x89, 94: 0x87, 102: 0x91, 104: 0x90,
                                       117: 76, 51: 42, 123: 80, 122: 58, 36: 40, 48: 43, 53: 41]
        for (code, usage) in usages { #expect(Keycode.usage(code, layout: .jis)?.rawValue == usage) }
        #expect(Keycode.usage(102, layout: .us) == nil)
    }

    @Test func preferencesNeverRestoreRouting() throws {
        let id = UUID().uuidString
        let defaults = try #require(UserDefaults(suiteName: id))
        defer { defaults.removePersistentDomain(forName: id) }
        var settings = Preferences()
        settings.peer = UUID()
        settings.save(defaults)
        #expect(Preferences.load(defaults) == settings)
        let c = t.coordinator()
        #expect(c.mode == .local)
        settings.emergency = .toggle
        settings.save(defaults)
        #expect(Preferences.load(defaults).validShortcuts)
    }
}

extension RouterTests {
    @Test func heldKeysCannotRepeatAcrossReturn() {
        let c = t.coordinator()
        let r = InputRouter(c)
        c.toggle()
        c.drain(c.generation)
        #expect(r.consume(.key(1, down: true), flags: []))
        #expect(r.consume(.button(0, down: true), flags: []))
        c.local()
        r.reset(leavingRemote: true)
        #expect(r.consume(.key(1, down: true, repeated: true), flags: []))
        #expect(r.consume(.key(1, down: false), flags: []))
        #expect(r.consume(.button(0, down: false), flags: []))
        #expect(r.idle)
        #expect(!r.consume(.key(1, down: true), flags: []))
    }
}

extension RouterTests {
    @Test func oneHundredHotkeyCycles() {
        let c = t.coordinator()
        let r = InputRouter(c)
        c.canCapture = { [weak r] in r?.idle == true }
        c.changed = { [weak r] _ in r?.reset() }
        let flags: KeyboardModifiers = [.leftCtrl, .leftAlt]
        func chord() {
            _ = r.consume(.flags, flags: .leftCtrl)
            _ = r.consume(.flags, flags: flags)
            _ = r.consume(.key(49, down: true), flags: flags)
            _ = r.consume(.key(49, down: true, repeated: true), flags: flags)
            _ = r.consume(.key(49, down: false), flags: flags)
            _ = r.consume(.flags, flags: .leftAlt)
            _ = r.consume(.flags, flags: [])
            c.drain(c.generation)
        }
        for _ in 0..<100 {
            chord()
            #expect(c.remote)
            #expect(r.consume(.key(0, down: true), flags: []))
            #expect(r.consume(.key(0, down: false), flags: []))
            c.drain(c.generation)
            chord()
            #expect(c.mode == .local && r.idle)
        }
        #expect(t.received.filter { !Report.releases.contains($0) } ==
                Array(repeating: Report.keyboard(KeyboardReport(keys: [.a])), count: 100))
    }
}

extension RouterTests {
    @Test func holdingEscapeReturnsWithoutSendingEscape() async throws {
        let c = t.coordinator()
        let r = InputRouter(c, holdDuration: .milliseconds(20))
        c.changed = { [weak r, weak c] _ in r?.reset(leavingRemote: c?.remote == false) }
        c.toggle()
        c.drain(c.generation)
        t.received.removeAll()
        t.result = .backpressure
        #expect(r.consume(.key(53, down: true), flags: []))
        #expect(r.consume(.key(53, down: true, repeated: true), flags: []))
        #expect(r.consume(.motion(4, 0), flags: []))
        try await Task.sleep(for: .milliseconds(80))
        #expect(!c.remote)
        #expect(r.consume(.key(53, down: false), flags: []))
        #expect(r.idle)
        t.result = .accepted
        c.writable()
        c.drain(c.generation)
        #expect(t.received == Report.releases)
    }

    @Test func tappingEscapeStillSendsExactlyOnePress() {
        let c = t.coordinator()
        let r = InputRouter(c)
        c.toggle()
        c.drain(c.generation)
        t.received.removeAll()
        #expect(r.consume(.key(53, down: true), flags: []))
        c.drain(c.generation)
        #expect(t.received.isEmpty)
        #expect(r.consume(.key(53, down: false), flags: []))
        c.drain(c.generation)
        #expect(t.received == [.keyboard(KeyboardReport(keys: [.escape])), .keyboard(.zero)])
        #expect(c.remote && r.idle)
    }

    @Test func previousEscapeHoldCannotEndNextSession() async throws {
        let c = t.coordinator()
        let r = InputRouter(c, holdDuration: .milliseconds(20))
        c.toggle()
        c.drain(c.generation)
        _ = r.consume(.key(53, down: true), flags: [])
        c.local()
        r.captureStopped()
        c.toggle()
        c.drain(c.generation)
        try await Task.sleep(for: .milliseconds(80))
        #expect(c.remote)
    }
}
