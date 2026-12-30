import BTHIDKit
import CoreBluetooth
import SwiftUI

@main struct SideHopApp: App {
    @NSApplicationDelegateAdaptor(AppModel.self) private var model

    var body: some Scene {
        MenuBarExtra {
            MenuContent(model: model)
        } label: {
            Label("SideHop", systemImage: model.remote ? "iphone" : "laptopcomputer")
        }
        Settings { SettingsView(model: model) }
    }
}

struct MenuContent: View {
    @ObservedObject var model: AppModel

    var body: some View {
        Text("SideHop")
        Button { model.toggle() } label: {
            Label(model.remote ? "このMac" : "このMac  ✓", systemImage: "laptopcomputer")
        }.disabled(!model.remote)
        Button { model.toggle() } label: {
            Label(model.name + (model.remote ? "  ✓" : ""), systemImage: "iphone")
        }.disabled(!model.ready || !model.capture || model.remote)
        Text(model.status)
        if let message = model.message { Text(message) }
        if model.ready && !model.capture { Text("入力権限と保護入力を確認してください") }
        Divider()
        Button("切り替え    " + model.settings.toggle.label) { model.toggle() }
            .disabled((!model.ready || !model.capture) && !model.remote)
        Button(model.settings.peer == nil ? "デバイスを追加…" : "接続と権限…") { model.showWelcome() }
        SettingsLink { Text("設定…") }.keyboardShortcut(",")
        Divider()
        Button("SideHopを終了") { NSApp.terminate(nil) }.keyboardShortcut("q")
    }
}

struct WelcomeView: View {
    @ObservedObject var model: AppModel
    var body: some View {
        ScrollView {
            guide
        }.frame(width: 520, height: 556)
    }

    private var guide: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 14) {
                Image(systemName: "macbook.and.iphone").font(.system(size: 38)).foregroundStyle(.tint)
                VStack(alignment: .leading, spacing: 3) {
                    Text("SideHop").font(.largeTitle.bold())
                    Text("Macのキーボードとトラックパッドを、隣のiPhoneへ。")
                }
            }
            Text("入力は転送中だけ、選択した1台にBluetoothで送ります。インターネットは使わず、入力内容も記録しません。")
                .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            Divider()
            Text("1　Macの入力権限").font(.headline)
            Permissions(model: model)
            Text("2　iPhoneを接続").font(.headline)
            Text("「設定 → アクセシビリティ → タッチ → AssistiveTouch」をオンにし、デバイスまたはBluetooth設定で「SideHop」かMac名を選択します。")
                .fixedSize(horizontal: false, vertical: true)
            PairingView(model: model)
            Divider()
            Text("3　メモで文字入力とクリックを確認").font(.headline)
            HStack(spacing: 24) {
                Label("切り替え   " + model.settings.toggle.label, systemImage: "arrow.left.arrow.right")
                Label("Macに戻る   " + model.settings.emergency.label, systemImage: "escape")
            }.font(.body.weight(.medium))
            HStack {
                Text("起動時の操作先は常にMacです。").foregroundStyle(.secondary)
                Spacer()
                Button("メニューバーへ") { model.finishWelcome() }.buttonStyle(.borderedProminent)
            }
        }.padding(24).frame(width: 520)
    }
}

struct Permissions: View {
    @ObservedObject var model: AppModel
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            permission("アクセシビリティ", model.accessible, "Accessibility") {
                _ = AXIsProcessTrustedWithOptions(["AXTrustedCheckOptionPrompt": true] as CFDictionary)
            }
            permission("入力監視", model.monitoring, "ListenEvent") { _ = CGRequestListenEventAccess() }
            permission("Bluetooth", model.bluetoothAllowed, "Bluetooth") {
                if CBManager.authorization == .notDetermined { model.ble.scanner.start() }
            }
            Text("切り替えキーの検出とMac側の二重入力防止に使います。許可後に再起動が必要な場合があります。")
                .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
    }

    private func permission(_ title: String, _ granted: Bool, _ pane: String,
                            request: @escaping () -> Void) -> some View {
        HStack {
            Label(title, systemImage: granted ? "checkmark.circle.fill" : "circle")
                .foregroundStyle(granted ? Color.green : .primary)
            Spacer()
            if granted { Text("許可済み").foregroundStyle(.secondary) }
            else {
                Button("許可する…") {
                    request()
                    if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_" + pane) {
                        NSWorkspace.shared.open(url)
                    }
                }
            }
        }
    }
}

struct PairingView: View {
    @ObservedObject var model: AppModel
    @State private var showScanner = false

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack {
                Label(model.status, systemImage: model.ready ? "checkmark.circle.fill" : "antenna.radiowaves.left.and.right")
                Spacer()
                if model.advertising {
                    Button("停止") { model.cancelPairing() }
                } else if !model.ready {
                    Button(model.settings.peer == nil ? "デバイスを追加" : "再接続") { model.startPairing() }
                        .buttonStyle(.borderedProminent)
                }
            }
            if !model.candidates.isEmpty {
                Text("iPhoneで接続を承認した端末だけを登録してください。識別できない場合は登録を中止してください。")
                    .font(.caption).fixedSize(horizontal: false, vertical: true)
                ForEach(model.candidates, id: \.self) { id in
                    HStack {
                        Text(id.uuidString).font(.caption.monospaced())
                        Spacer()
                        Button("登録") { model.register(id) }
                    }
                }
            }
            if model.advertising {
                Button("同じApple Accountなどで見つからない場合はMacから検索…") { showScanner = true }
                    .buttonStyle(.link)
            }
        }
        .sheet(isPresented: $showScanner) { ScannerView(scanner: model.ble.scanner) }
    }
}

private struct ScannerView: View {
    @ObservedObject var scanner: HIDCentral
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        VStack(alignment: .leading) {
            Text("近くのBluetoothデバイス").font(.title2.bold())
            Text("自分のiPhoneを選択してください。入力先の登録は接続後に行います。")
            List(scanner.discovered.filter { $0.isConnectable != false }) { device in
                HStack {
                    VStack(alignment: .leading) {
                        Text(device.name)
                        Text(device.id.uuidString).font(.caption.monospaced()).foregroundStyle(.secondary)
                    }
                    Spacer()
                    if scanner.connected.contains(device.id) { Text("接続済み") }
                    else if scanner.connecting.contains(device.id) {
                        Button("キャンセル") { scanner.disconnect(device.id) }
                    } else {
                        Button("接続") { scanner.connect(device.id) }
                    }
                }
            }
            if let error = scanner.lastError { Text(error).foregroundStyle(.red) }
            HStack {
                Button("再検索") { scanner.startScan() }
                Spacer()
                Button("閉じる") { dismiss() }.keyboardShortcut(.defaultAction)
            }
        }.frame(width: 450, height: 350).padding()
            .onAppear { scanner.startScan() }.onDisappear { scanner.stopScan() }
    }
}
