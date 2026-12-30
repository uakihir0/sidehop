import AppKit
import BTHIDKit
import Carbon.HIToolbox
import CoreBluetooth
import ServiceManagement
import SwiftUI

@MainActor
final class AppModel: NSObject, NSApplicationDelegate, ObservableObject {
    let ble = BTHIDKitAdapter()
    private lazy var coordinator = SwitchCoordinator(ble)
    private lazy var router = InputRouter(coordinator)
    private lazy var tap = MacEventTap(router)
    private let hud = SwitchHUD()
    private let returnIndicator = ReturnIndicator()
    private var welcome: NSWindow?
    private var heartbeat: Timer?
    private var sleeping = false
    private var locked = false
    private var captureRequested = false

    @Published var settings = Preferences.load() {
        didSet {
            settings.save()
            router.settings = settings
            tap.setCursorHidden(remote && settings.hideCursor)
        }
    }
    @Published private(set) var remote = false
    @Published private(set) var ready = false
    @Published private(set) var capture = false
    @Published private(set) var accessible = false
    @Published private(set) var monitoring = false
    @Published private(set) var status = "未接続"
    @Published private(set) var advertising = false
    @Published private(set) var candidates: [UUID] = []
    @Published var message: String?
    @Published var login = SMAppService.mainApp.status

    var name: String { settings.name.isEmpty ? "iPhone" : settings.name }
    @Published private(set) var bluetoothAllowed = CBManager.authorization == .allowedAlways

    func applicationDidFinishLaunching(_ notification: Notification) {
        UserDefaults.standard.register(defaults: [HIDSettings.forceServiceChangedKey: true])
        router.settings = settings
        coordinator.canCapture = { [weak self] in
            guard let self else { return false }
            return tap.safe && permitted && !sleeping && !locked
        }
        router.escapeHolding = { [weak self] holding in
            self?.returnIndicator.setHolding(holding)
        }
        NotificationCenter.default.addObserver(self, selector: #selector(screensChanged),
                                               name: NSApplication.didChangeScreenParametersNotification, object: nil)
        coordinator.changed = { [weak self] reason in self?.routeChanged(reason) }
        ble.peripheral.onChange = { [weak self] in self?.refreshConnection() }
        ble.peripheral.onWritable = { [weak self] in self?.coordinator.writable() }
        ble.selected = settings.peer
        let center = NSWorkspace.shared.notificationCenter
        for event in [NSWorkspace.willSleepNotification, NSWorkspace.screensDidSleepNotification,
                      NSWorkspace.sessionDidResignActiveNotification, NSWorkspace.willPowerOffNotification] {
            center.addObserver(self, selector: #selector(sleep), name: event, object: nil)
        }
        for event in [NSWorkspace.didWakeNotification, NSWorkspace.screensDidWakeNotification,
                      NSWorkspace.sessionDidBecomeActiveNotification] {
            center.addObserver(self, selector: #selector(wake), name: event, object: nil)
        }
        let distributed = DistributedNotificationCenter.default()
        distributed.addObserver(self, selector: #selector(lock), name: .init("com.apple.screenIsLocked"), object: nil)
        distributed.addObserver(self, selector: #selector(unlock), name: .init("com.apple.screenIsUnlocked"), object: nil)
        heartbeat = Timer(timeInterval: 0.2, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.checkSafety() }
        }
        RunLoop.main.add(heartbeat!, forMode: .common)
        refreshConnection()
        if !settings.onboarded { showWelcome() }
    }

    func applicationWillTerminate(_ notification: Notification) {
        heartbeat?.invalidate()
        coordinator.local()
        tap.stop()
        coordinator.drain(coordinator.generation)
        ble.stopAdvertising()
    }

    @objc private func sleep() {
        sleeping = true
        coordinator.local("スリープ前にMacに戻りました")
        tap.stop()
    }

    @objc private func wake() { sleeping = false; checkSafety() }
    @objc private func lock() { locked = true; sleep() }
    @objc private func unlock() { locked = false; wake() }

    private var permitted: Bool { AXIsProcessTrusted() && CGPreflightListenEventAccess() }

    private func checkSafety() {
        coordinator.checkTimeout()
        let ax = AXIsProcessTrusted(), input = CGPreflightListenEventAccess()
        if accessible != ax { accessible = ax }
        if monitoring != input { monitoring = input }
        let secure = IsSecureEventInputEnabled()
        let bluetooth = CBManager.authorization == .allowedAlways
        if bluetoothAllowed != bluetooth { bluetoothAllowed = bluetooth }
        let shouldRun = ax && input && !secure && !locked && !sleeping
        if !shouldRun || !tap.active {
            if coordinator.mode != .local {
                coordinator.local(secure ? "保護入力のためMacに戻りました" : "入力監視が停止しました")
            }
            if !shouldRun {
                if captureRequested { tap.stop() }
                captureRequested = false
            } else if !captureRequested || capture {
                captureRequested = true
                tap.start()
            }
        }
        if capture != tap.active { capture = tap.active }
    }

    func refreshConnection() {
        let p = ble.peripheral
        if ble.readyPeer != nil && (p.isAdvertising || ble.scanner.isScanning) { ble.stopAdvertising() }
        advertising = p.isAdvertising
        candidates = ble.pairing ? ble.candidates.sorted { $0.uuidString < $1.uuidString } : []
        coordinator.connectionChanged()
        ready = coordinator.peer != nil
        checkSafety()
        if ready { status = "Bluetooth 接続済み" }
        else if p.state == .unauthorized || CBManager.authorization == .denied { status = "Bluetoothの許可が必要" }
        else if p.state == .poweredOff { status = "Bluetooth オフ" }
        else if p.state == .unsupported { status = "Bluetooth 非対応" }
        else if let error = p.lastError { status = error }
        else if !candidates.isEmpty { status = "登録する端末を選択してください" }
        else if let id = settings.peer, p.suspended.contains(id) { status = "端末が一時停止中" }
        else if advertising {
            status = p.inputIDs.isEmpty ? "接続待ち · 広告中" : "キーボードとマウスの購読待ち"
        } else { status = "未接続" }
    }

    func startPairing() {
        message = nil
        ble.start()
        refreshConnection()
    }

    func cancelPairing() {
        ble.stopAdvertising()
        refreshConnection()
    }

    func register(_ id: UUID) {
        guard ble.pairing, ble.selected == nil, ble.candidates.contains(id) else { return }
        settings.peer = id
        ble.selected = id
        refreshConnection()
    }

    func forget() {
        coordinator.local()
        coordinator.drain(coordinator.generation)
        ble.selected = nil
        settings.peer = nil
        for id in ble.scanner.connected.union(ble.scanner.connecting) { ble.scanner.disconnect(id) }
        cancelPairing()
    }

    func toggle() { coordinator.toggle() }

    func previewReturn() {
        guard !remote else { return }
        returnIndicator.show(name: name, shortcut: settings.emergency, preview: true)
    }

    @objc private func screensChanged() {
        if remote { returnIndicator.show(name: name, shortcut: settings.emergency) }
    }

    private func routeChanged(_ reason: String?) {
        let wasRemote = remote
        router.reset(leavingRemote: wasRemote && !coordinator.remote)
        tap.setCursorHidden(coordinator.remote && settings.hideCursor)
        remote = coordinator.remote
        message = reason
        if coordinator.peer == nil && ready {
            ready = false
            status = "送信できません。再接続してください"
        }
        guard remote != wasRemote else { return }
        if remote {
            returnIndicator.show(name: name, shortcut: settings.emergency)
        } else {
            returnIndicator.hide()
        }
        guard settings.hud, reason == nil || settings.notify else { return }
        let destination = remote ? name : "Mac"
        DispatchQueue.main.async { [weak self, remote] in
            guard let self, self.remote == remote else { return }
            hud.show(reason ?? destination, remote: remote, warning: reason != nil)
        }
    }

    func showWelcome() {
        if welcome == nil {
            let controller = NSHostingController(rootView: WelcomeView(model: self))
            let window = NSWindow(contentViewController: controller)
            window.title = "SideHop"
            window.styleMask = [.titled, .closable, .fullSizeContentView]
            window.titleVisibility = .hidden
            window.titlebarAppearsTransparent = true
            window.isReleasedWhenClosed = false
            window.center()
            welcome = window
        }
        NSApp.activate(ignoringOtherApps: true)
        welcome?.makeKeyAndOrderFront(nil)
    }

    func finishWelcome() {
        settings.onboarded = true
        welcome?.close()
    }

    func setLogin(_ enabled: Bool) {
        do {
            if enabled { try SMAppService.mainApp.register() }
            else { try SMAppService.mainApp.unregister() }
        } catch { message = error.localizedDescription }
        login = SMAppService.mainApp.status
        if login == .requiresApproval { SMAppService.openSystemSettingsLoginItems() }
    }
}

@MainActor private final class SwitchHUD {
    private let panel = NSPanel(contentRect: .zero, styleMask: [.nonactivatingPanel, .borderless],
                                backing: .buffered, defer: true)
    private var dismissal: Task<Void, Never>?

    func show(_ text: String, remote: Bool, warning: Bool) {
        dismissal?.cancel()
        panel.level = .statusBar
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.ignoresMouseEvents = true
        panel.backgroundColor = .clear
        panel.isOpaque = false
        let label = Label(text, systemImage: remote ? "iphone" : "laptopcomputer")
            .font(.title3.weight(.medium)).lineLimit(2).padding(.horizontal, 24).padding(.vertical, 18)
            .glassEffect(.regular, in: .capsule)
        let view = NSHostingView(rootView: label)
        panel.contentView = view
        panel.setContentSize(view.fittingSize)
        panel.center()
        panel.orderFrontRegardless()
        dismissal = Task {
            try? await Task.sleep(for: .milliseconds(warning ? 1800 : 800))
            if !Task.isCancelled { panel.orderOut(nil) }
        }
    }
}
