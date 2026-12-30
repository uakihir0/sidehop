import ServiceManagement
import SwiftUI

struct SettingsView: View {
    @ObservedObject var model: AppModel
    @State private var confirmForget = false

    var body: some View {
        TabView {
            Form {
                Section("一般") {
                    Toggle("ログイン時に起動", isOn: Binding(get: { model.login == .enabled }, set: model.setLogin))
                    Toggle("切り替え時に操作先を表示", isOn: $model.settings.hud)
                    Toggle("自動復帰の理由を表示", isOn: $model.settings.notify).disabled(!model.settings.hud)
                    if let message = model.message { Text(message).foregroundStyle(.secondary) }
                }
                ShortcutEditor(model: model)
                Section("情報") {
                    Text("SideHop " + (Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? ""))
                    Text("入力の記録、クリップボード取得、インターネット通信は行いません。")
                    HStack {
                        Button("AGPL-3.0-only") { open("LICENSE") }
                        Button("OSSの出典") { open("THIRD_PARTY_NOTICES.md") }
                    }
                }
            }.tabItem { Label("一般", systemImage: "gearshape") }
            Form {
                Section("トラックパッドとマウス") {
                    speed("ポインタ感度", $model.settings.pointerSpeed)
                    speed("スクロール速度", $model.settings.scrollSpeed)
                    Toggle("スクロール方向を反転", isOn: $model.settings.invertScroll)
                    Toggle("転送中はMacのカーソルを隠す", isOn: $model.settings.hideCursor)
                    Text("移動、3ボタン、ドラッグ、縦スクロールに対応します。").font(.caption)
                }
                Section("キーボード") {
                    Picker("配列", selection: $model.settings.layout) {
                        Text("自動").tag(Layout.automatic)
                        Text("JIS").tag(Layout.jis)
                        Text("US").tag(Layout.us)
                    }
                    Text("自動では英数・かななどのJIS専用キーも送信します。iPhone側のハードウェアキーボードも同じ配列に設定してください。Fn・メディアキー・Caps Lockは保証対象外です。")
                        .fixedSize(horizontal: false, vertical: true)
                }
            }.tabItem { Label("入力", systemImage: "keyboard") }
            Form {
                Section("接続先") {
                    TextField("表示名", text: $model.settings.name)
                    PairingView(model: model)
                    if let peer = model.settings.peer {
                        Text(peer.uuidString).font(.caption.monospaced())
                        Button("登録を解除…", role: .destructive) { confirmForget = true }
                            .confirmationDialog("SideHopの登録を解除しますか？", isPresented: $confirmForget) {
                                Button("登録を解除", role: .destructive) { model.forget() }
                            } message: { Text("OS側のペアリング情報は残ります。") }
                        Text("再ペアリング時は両方のBluetooth設定で登録を解除し、デバイスを追加し直してください。")
                    }
                }
                Section("権限") { Permissions(model: model) }
                Button("初回ガイドを開く") { model.showWelcome() }
            }.tabItem { Label("デバイス", systemImage: "iphone") }
        }.formStyle(.grouped).frame(width: 530, height: 510)
            .onAppear { NSApp.activate(ignoringOtherApps: true) }
    }

    private func speed(_ title: String, _ value: Binding<Double>) -> some View {
        HStack {
            Slider(value: value, in: 0.1...3, step: 0.1) { Text(title) }
            Text(String(format: "%.1f×", value.wrappedValue)).monospacedDigit()
        }
    }

    private func open(_ filename: String) {
        if let url = Bundle.main.resourceURL?.appendingPathComponent(filename) {
            NSWorkspace.shared.open([url], withApplicationAt: URL(fileURLWithPath: "/System/Applications/TextEdit.app"),
                                    configuration: NSWorkspace.OpenConfiguration(), completionHandler: nil)
        }
    }
}

private struct ShortcutEditor: View {
    @ObservedObject var model: AppModel
    @State private var toggle = Hotkey.toggle
    @State private var emergency = Hotkey.emergency

    var body: some View {
        Section("ショートカット") {
            row("切り替え", $toggle)
            row("強制復帰", $emergency)
            HStack {
                Text(toggle == emergency ? "同じショートカットは使えません" : "他のアプリと競合した場合は変更してください")
                    .font(.caption).foregroundStyle(toggle == emergency ? Color.red : .secondary)
                Spacer()
                Button("適用") {
                    var settings = model.settings
                    settings.toggle = toggle
                    settings.emergency = emergency
                    model.settings = settings
                }.disabled(toggle == emergency || model.remote)
            }
        }.onAppear { toggle = model.settings.toggle; emergency = model.settings.emergency }
    }

    private func row(_ label: String, _ key: Binding<Hotkey>) -> some View {
        LabeledContent(label) {
            Picker("修飾キー", selection: key.modifiers) {
                ForEach([5, 3, 6, 9, 10, 12, 7, 13, 14, 11, 15] as [UInt8], id: \.self) { mask in
                    Text(Hotkey(code: 49, modifiers: mask).label.replacingOccurrences(of: "Space", with: "")).tag(mask)
                }
            }.labelsHidden().frame(width: 104)
            Picker("キー", selection: key.code) {
                ForEach(Hotkey.names.keys.sorted(), id: \.self) { code in Text(Hotkey.names[code]!).tag(code) }
            }.labelsHidden().frame(width: 104)
        }
    }
}
