import CoreGraphics
import Testing
@testable import SideHopCore

@Test func sidedModifiers() {
    let modifiers = KeyboardModifiers([.maskAlternate, .maskCommand, .maskControl, .maskShift,
                                       CGEventFlags(rawValue: 0x2000 | 0x40 | 0x10 | 6)])
    #expect(modifiers == [.rightCtrl, .rightAlt, .rightGUI, .leftShift, .rightShift])
    #expect(KeyboardModifiers(.maskShift) == .leftShift)
}
