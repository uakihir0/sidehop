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
        if model.remote { Text("Escを1秒長押しでMacに戻る") }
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
        VStack(spacing: 0) {
            HStack(spacing: 14) {
                HopMark(size: 52)
                VStack(alignment: .leading, spacing: 2) {
                    Text("SideHop").font(.system(size: 27, weight: .bold, design: .rounded))
                    Text("Macのキーボードとトラックパッドを、隣のiPhoneへ。")
                        .foregroundStyle(.secondary)
                }
                Spacer()
                SettingsLink { Image(systemName: "gearshape").frame(width: 24, height: 24) }
                    .buttonStyle(.glass).buttonBorderShape(.circle)
                    .help("設定").accessibilityLabel("設定")
            }.padding(.horizontal, 24).padding(.top, 14).padding(.bottom, 10)
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    SettingGroup { Permissions(model: model) }
                    SettingGroup {
                        PairingView(model: model)
                        Text(model.ready
                             ? "iPhoneでメモを開き、入力先を切り替えて文字入力とクリックを試してください。"
                             : "iPhoneの「設定 → アクセシビリティ → タッチ」でAssistiveTouchをオンにし、Bluetooth設定で「SideHop」かMac名を選んでください。")
                            .foregroundStyle(.secondary).font(.callout)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    HStack {
                        Text("切り替え")
                        KeyCaps(shortcut: model.settings.toggle)
                        Spacer()
                        Text("Macに強制復帰")
                        KeyCaps(shortcut: model.settings.emergency)
                    }.padding(.horizontal, 5)
                    HStack {
                        Label("Escを1秒長押しでMacに戻れます", systemImage: "arrow.uturn.backward.circle.fill")
                            .font(.body.weight(.medium))
                        Spacer()
                        Button("復帰表示を試す") { model.previewReturn() }
                            .buttonStyle(.glass).disabled(model.remote)
                    }.padding(.horizontal, 5)
                    Label("転送先は選択した1台だけです。入力を記録せず、インターネットも使いません。", systemImage: "lock")
                        .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                        .padding(.horizontal, 5)
                }.padding(.horizontal, 24).padding(.vertical, 10)
            }.scrollBounceBehavior(.basedOnSize)
            HStack {
                Label("起動時はこのMacを操作します", systemImage: "laptopcomputer")
                    .foregroundStyle(.secondary).font(.callout)
                Spacer()
                Button("メニューバーへ") { model.finishWelcome() }
                    .controlSize(.large).buttonStyle(.glassProminent)
            }.padding(.horizontal, 24).padding(.bottom, 19).padding(.top, 6)
        }
        .frame(width: 554, height: 574)
        .background { HopBackground() }
    }
}

struct Permissions: View {
    @ObservedObject var model: AppModel
    var body: some View {
        permission("アクセシビリティ", "accessibility", .blue, model.accessible, "Accessibility") {
            _ = AXIsProcessTrustedWithOptions(["AXTrustedCheckOptionPrompt": true] as CFDictionary)
        }
        Divider()
        permission("入力監視", "keyboard", .indigo, model.monitoring, "ListenEvent") {
            _ = CGRequestListenEventAccess()
        }
        Divider()
        permission("Bluetooth", "antenna.radiowaves.left.and.right", .teal, model.bluetoothAllowed, "Bluetooth") {
            if CBManager.authorization == .notDetermined { model.ble.scanner.start() }
        }
        if !model.accessible || !model.monitoring || !model.bluetoothAllowed {
            Text("入力の切り替えと二重入力の防止に必要です。許可が反映されない場合はSideHopを再起動してください。")
                .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
    }

    private func permission(_ title: String, _ symbol: String, _ color: Color, _ granted: Bool, _ pane: String,
                            request: @escaping () -> Void) -> some View {
        HStack {
            SettingLabel(title, symbol, color)
            Spacer()
            if granted {
                Label("許可済み", systemImage: "checkmark.circle.fill")
                    .foregroundStyle(.green).font(.callout.weight(.medium))
            } else {
                Button("許可する…") {
                    request()
                    if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_" + pane) {
                        NSWorkspace.shared.open(url)
                    }
                }.buttonStyle(.glass).accessibilityLabel(title + "を許可")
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
                Image(systemName: "iphone")
                    .font(.system(size: 26, weight: .medium)).foregroundStyle(.secondary)
                    .frame(width: 30)
                VStack(alignment: .leading, spacing: 2) {
                    Text(model.settings.peer == nil ? "iPhone" : model.name).font(.headline).lineLimit(1)
                    Text(model.status).foregroundStyle(model.ready ? Color.green : .secondary)
                        .font(.callout).fixedSize(horizontal: false, vertical: true)
                }
                Spacer()
                if model.advertising {
                    Button("停止") { model.cancelPairing() }.buttonStyle(.glass)
                } else if !model.ready {
                    Button(model.settings.peer == nil ? "デバイスを追加" : "再接続") { model.startPairing() }
                        .buttonStyle(.glassProminent)
                }
            }
            if !model.candidates.isEmpty {
                Text("iPhoneで接続を承認した端末だけを登録してください。識別できない場合は登録を中止してください。")
                    .font(.caption).fixedSize(horizontal: false, vertical: true)
                ForEach(model.candidates, id: \.self) { id in
                    HStack {
                        Text(id.uuidString).font(.caption.monospaced())
                        Spacer()
                        Button("登録") { model.register(id) }.buttonStyle(.glassProminent)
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
        VStack(alignment: .leading, spacing: 12) {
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
                Button("再検索") { scanner.startScan() }.buttonStyle(.glass)
                Spacer()
                Button("閉じる") { dismiss() }.buttonStyle(.glassProminent).keyboardShortcut(.defaultAction)
            }
        }.frame(width: 450, height: 350).padding(22).background { HopBackground() }
            .onAppear { scanner.startScan() }.onDisappear { scanner.stopScan() }
    }
}
