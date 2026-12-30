import Foundation
import Testing
@testable import SideHopCore

@MainActor final class MockHIDTransport: HIDTransport {
    var readyPeer: UUID? = UUID()
    var received: [Report] = []
    var result = SendResult.accepted
    func send(_ report: Report, to peer: UUID) -> SendResult {
        #expect(peer == readyPeer)
        if result == .accepted { received.append(report) }
        return result
    }

    func coordinator(limit: Int = 128) -> SwitchCoordinator {
        let c = SwitchCoordinator(self, limit: limit)
        c.canCapture = { true }
        c.connectionChanged()
        c.drain(c.generation)
        return c
    }
}

@MainActor struct CoordinatorTests {
    let key = Report.keyboard(KeyboardReport(keys: [.a]))

    @Test func localUntilReady() {
        let t = MockHIDTransport()
        t.readyPeer = nil
        let c = t.coordinator()
        c.toggle()
        c.submit(key)
        #expect(c.mode == .local && t.received.isEmpty)
        t.readyPeer = UUID()
        c.connectionChanged()
        c.drain(c.generation)
        #expect(t.received == Report.releases)
        c.canCapture = { false }
        c.toggle()
        #expect(c.mode == .local)
    }

    @Test func repeatedSwitchAndStaleDrain() {
        let t = MockHIDTransport()
        let c = t.coordinator()
        for _ in 0..<100 {
            c.toggle()
            #expect(!c.remote)
            c.drain(c.generation)
            #expect(c.remote)
            c.submit(key)
            let old = c.generation
            c.local()
            c.drain(old)
            c.drain(c.generation)
            #expect(c.mode == .local)
        }
        #expect(!t.received.contains(key))
        #expect(t.received.count == 402)
    }

    @Test func congestionAndRecovery() {
        let t = MockHIDTransport()
        let c = t.coordinator(limit: 2)
        c.toggle()
        c.drain(c.generation)
        t.result = .backpressure
        c.submit(key)
        c.drain(c.generation)
        c.submit(.keyboard(.zero))
        c.submit(key)
        #expect(c.mode == .local)
        t.result = .accepted
        c.writable()
        c.drain(c.generation)
        #expect(!t.received.contains(key))
        #expect(Array(t.received.suffix(2)) == Report.releases)
        t.result = .backpressure
        c.toggle()
        c.drain(c.generation)
        c.checkTimeout(now: .infinity)
        #expect(c.mode == .local)
    }

    @Test func disconnectAndFailure() {
        let t = MockHIDTransport()
        let c = t.coordinator()
        c.toggle()
        c.drain(c.generation)
        c.submit(key)
        t.readyPeer = nil
        c.connectionChanged()
        #expect(!c.remote)
        t.readyPeer = UUID()
        c.connectionChanged()
        c.drain(c.generation)
        #expect(!c.remote && !t.received.contains(key))
        t.result = .unavailable
        c.toggle()
        c.drain(c.generation)
        #expect(c.mode == .local)
    }
}

extension CoordinatorTests {
    @Test func retryPreservesEdgesAndOrder() {
        let t = MockHIDTransport()
        let c = t.coordinator()
        c.toggle()
        c.drain(c.generation)
        t.received.removeAll()
        let ordered: [Report] = [
            .mouse(MouseReport(buttons: .left)), key,
            .mouse(MouseReport(buttons: .left, dX: 1)),
            .keyboard(.zero), .mouse(.zero)
        ]
        t.result = .backpressure
        for report in ordered { c.submit(report) }
        c.drain(c.generation)
        #expect(t.received.isEmpty)
        t.result = .accepted
        c.writable()
        c.drain(c.generation)
        #expect(t.received == ordered)
    }

    @Test func lostPermissionWhileStarting() {
        let t = MockHIDTransport()
        let c = t.coordinator()
        c.toggle()
        c.canCapture = { false }
        c.drain(c.generation)
        #expect(c.mode == .local)
    }

    @Test func oldQueueCannotCrossPeers() {
        let t = MockHIDTransport()
        let c = t.coordinator()
        c.toggle()
        c.drain(c.generation)
        c.submit(key)
        t.readyPeer = UUID()
        c.drain(c.generation)
        c.drain(c.generation)
        #expect(c.mode == .local)
        #expect(!t.received.contains(key))
        #expect(Array(t.received.suffix(2)) == Report.releases)
    }
}
