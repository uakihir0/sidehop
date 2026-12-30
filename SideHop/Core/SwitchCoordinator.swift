import Foundation

enum SendResult { case accepted, backpressure, unavailable }

@MainActor
protocol HIDTransport: AnyObject {
    var readyPeer: UUID? { get }
    func send(_ report: Report, to peer: UUID) -> SendResult
}

enum Report: Equatable {
    case keyboard(KeyboardReport)
    case mouse(MouseReport)

    static let releases: [Report] = [.keyboard(.zero), .mouse(.zero)]

    var payload: (ReportID, Data) {
        switch self {
        case .keyboard(let value): (.keyboard, value.data)
        case .mouse(let value): (.mouse, value.data)
        }
    }
}

struct ReportQueue {
    private(set) var items: [Report] = []
    let limit: Int

    mutating func append(_ report: Report) -> Bool {
        if case .mouse(let next) = report, case .mouse(let last) = items.last,
           next.buttons == last.buttons, let combined = last.merging(next) {
            items[items.count - 1] = .mouse(combined)
            return true
        }
        guard items.count < limit else { return false }
        items.append(report)
        return true
    }

    mutating func pop() { items.removeFirst() }
    mutating func reset(_ reports: [Report]) { items = reports }
}

private extension MouseReport {
    func merging(_ next: MouseReport) -> MouseReport? {
        // Keep button edges and direction changes as discrete events.
        guard (dX != 0 || dY != 0 || wheel != 0),
              (next.dX != 0 || next.dY != 0 || next.wheel != 0),
              (wheel == 0) == (next.wheel == 0) else { return nil }
        func sum(_ a: Int8, _ b: Int8) -> Int8? {
            let total = Int(a) + Int(b)
            guard Int(a) * Int(b) >= 0, abs(total) <= 127 else { return nil }
            return Int8(total)
        }
        guard let x = sum(dX, next.dX), let y = sum(dY, next.dY),
              let w = sum(wheel, next.wheel) else { return nil }
        return MouseReport(buttons: buttons, dX: x, dY: y, wheel: w)
    }
}

/// Serialized with the event tap and BTHIDKit. Only the deferred drain calls CoreBluetooth.
@MainActor
final class SwitchCoordinator {
    enum Mode: Equatable { case local, preparing(UUID), remote(UUID) }
    private(set) var mode = Mode.local
    private(set) var generation = 0
    private(set) var peer: UUID?
    private(set) var blockedSince: TimeInterval?
    private let transport: HIDTransport
    private var queue: ReportQueue
    private var scheduled = false
    var canCapture: () -> Bool = { false }
    var changed: (String?) -> Void = { _ in }
    var remote: Bool { if case .remote = mode { true } else { false } }

    init(_ transport: HIDTransport, limit: Int = 128) {
        self.transport = transport
        queue = ReportQueue(limit: limit)
    }

    func connectionChanged() {
        guard peer != transport.readyPeer else { return }
        peer = transport.readyPeer
        local(mode == .local ? nil : "接続が切れたためMacに戻りました")
    }

    func toggle() {
        guard mode == .local else { local(); return }
        guard let peer, peer == transport.readyPeer, canCapture() else {
            changed("接続・権限を確認し、キーとボタンを離してください")
            return
        }
        guard blockedSince == nil else {
            changed("Bluetoothの送信再開を待っています")
            return
        }
        mode = .preparing(peer)
        resetQueue()
    }

    func local(_ reason: String? = nil) {
        mode = .local
        resetQueue()
        changed(reason)
    }

    private func resetQueue() {
        generation &+= 1
        scheduled = false
        queue.reset(peer == nil ? [] : Report.releases)
        if peer == nil { blockedSince = nil }
        schedule()
    }

    func submit(_ report: Report) {
        guard remote else { return }
        guard queue.append(report) else {
            local("送信待ちが多いためMacに戻りました")
            return
        }
        schedule()
    }

    func writable() {
        blockedSince = nil
        schedule()
    }

    func checkTimeout(now: TimeInterval = ProcessInfo.processInfo.systemUptime) {
        if let blockedSince, now - blockedSince >= 0.25, mode != .local {
            local("Bluetoothの送信が停止したためMacに戻りました")
        }
    }

    private func schedule() {
        guard !scheduled, blockedSince == nil, !queue.items.isEmpty else { return }
        scheduled = true
        DispatchQueue.main.async { [weak self, generation] in
            self?.drain(generation)
        }
    }

    func drain(_ expected: Int) {
        guard expected == generation, let peer, blockedSince == nil else { return }
        scheduled = false
        guard peer == transport.readyPeer else { connectionChanged(); return }
        for _ in 0..<16 {
            guard let report = queue.items.first else { break }
            switch transport.send(report, to: peer) {
            case .accepted: queue.pop()
            case .backpressure:
                blockedSince = ProcessInfo.processInfo.systemUptime
                DispatchQueue.main.asyncAfter(deadline: .now() + .milliseconds(250)) { [weak self] in
                    self?.checkTimeout()
                }
                return
            case .unavailable:
                self.peer = nil
                local("Bluetoothに送信できません")
                return
            }
        }
        guard queue.items.isEmpty else { schedule(); return }
        if mode == .preparing(peer) {
            guard canCapture() else { local("キーとボタンを離して再試行してください"); return }
            mode = .remote(peer)
            changed(nil)
        }
    }
}
