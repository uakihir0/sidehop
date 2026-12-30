import BTHIDKit
import CoreBluetooth
import Foundation

struct Subscriptions {
    var ids: [UUID: Set<UInt8>]
    var suspended: Set<UUID>

    var eligible: Set<UUID> {
        let required: Set<UInt8> = [ReportID.mouse.rawValue, ReportID.keyboard.rawValue]
        return Set(ids.compactMap { required.isSubset(of: $1) ? $0 : nil }).subtracting(suspended)
    }
}

@MainActor final class BTHIDKitAdapter: HIDTransport {
    let peripheral = HIDPeripheral(profile: Combo())
    let scanner = HIDCentral()
    var selected: UUID?
    private(set) var pairing = false

    var candidates: Set<UUID> {
        guard peripheral.state == .poweredOn, peripheral.isHIDServiceAdded else { return [] }
        return Subscriptions(ids: peripheral.inputIDs, suspended: peripheral.suspended).eligible
    }

    var readyPeer: UUID? {
        guard let selected, candidates.contains(selected) else { return nil }
        return selected
    }

    func start() {
        pairing = selected == nil
        peripheral.start()
        scanner.start()
    }

    func stopAdvertising() {
        pairing = false
        peripheral.stop()
        scanner.stopScan()
    }

    func send(_ report: Report, to peer: UUID) -> SendResult {
        guard peer == readyPeer else { return .unavailable }
        let (id, data) = report.payload
        switch peripheral.notify(data, reportID: id.rawValue, to: peer) {
        case .accepted: return .accepted
        case .busy: return .backpressure
        case .unavailable: return .unavailable
        }
    }
}
