import ServiceManagement
import SwiftUI

struct SettingsView: View {
    private enum Pane: String, CaseIterable {
        case general = "一般", input = "入力", devices = "デバイス"
    }

    @ObservedObject var model: AppModel
    @State private var pane = Pane.general
    @State private var confirmForget = false
    @State private var shortcuts = Preferences()

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 11) {
                HopMark()
                Text("SideHop").font(.system(size: 22, weight: .bold, design: .rounded))
                Spacer()
                Picker("設定", selection: $pane) {
                    ForEach(Pane.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                }
                .labelsHidden().pickerStyle(.segmented).controlSize(.large)
                .frame(width: 262)
            }
            .padding(.horizontal, 24).padding(.top, 14).padding(.bottom, 10)

            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    switch pane {
                    case .general: general
                    case .input: input
                    case .devices: devices
                    }
                }
                .padding(.horizontal, 24).padding(.top, 8).padding(.bottom, 22)
            }
            .scrollBounceBehavior(.basedOnSize)
        }
        .toggleStyle(.switch)
        .frame(width: 554, height: 500)
        .background { HopBackground() }
        .onAppear {
            shortcuts = model.settings
            NSApp.activate(ignoringOtherApps: true)
        }
    }

    @ViewBuilder private var general: some View {
        SettingGroup {
            Toggle(isOn: Binding(get: { model.login == .enabled }, set: model.setLogin)) {
                SettingLabel("ログイン時に起動", "power", .blue).frame(maxWidth: .infinity, alignment: .leading)
            }
            Divider()
            Toggle(isOn: $model.settings.hud) {
                SettingLabel("切り替え時に操作先を表示", "rectangle.on.rectangle", .indigo).frame(maxWidth: .infinity, alignment: .leading)
            }
            Divider()
            Toggle(isOn: $model.settings.notify) {
                SettingLabel("Macに自動で戻った理由を表示", "bell.fill", .orange).frame(maxWidth: .infinity, alignment: .leading)
            }.disabled(!model.settings.hud)
            if let message = model.message { Text(message).foregroundStyle(.secondary) }
        }

        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("ショートカット").font(.headline)
                Spacer()
                Button("復帰表示を試す") { model.previewReturn() }
                    .buttonStyle(.glass).disabled(model.remote)
            }.padding(.horizontal, 4)
            SettingGroup {
                shortcutRow("入力先を切り替える", "arrow.left.arrow.right", $shortcuts.toggle)
                Divider()
                shortcutRow("Macに強制復帰", "escape", $shortcuts.emergency)
                Divider()
                Label("転送中は戻り方を常に表示します。Escを1秒長押しでも戻れます。", systemImage: "info.circle")
                    .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                if shortcuts.toggle == shortcuts.emergency {
                    Text("異なるショートカットを選んでください。").foregroundStyle(.red)
                } else if shortcuts.toggle != model.settings.toggle || shortcuts.emergency != model.settings.emergency {
                    HStack {
                        Spacer()
                        Button("取り消す") { shortcuts = model.settings }.buttonStyle(.glass)
                        Button("変更を適用") {
                            var updated = model.settings
                            updated.toggle = shortcuts.toggle
                            updated.emergency = shortcuts.emergency
                            model.settings = updated
                        }.buttonStyle(.glassProminent).disabled(model.remote)
                    }
                }
            }
        }
        VStack(alignment: .leading, spacing: 9) {
            Label("入力の記録やクリップボードの取得、インターネット通信は行いません。", systemImage: "lock")
            HStack(spacing: 12) {
                Text("SideHop " + (Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? ""))
                Spacer()
                Button("AGPL-3.0-only") { open("LICENSE") }
                Button("OSSの出典") { open("THIRD_PARTY_NOTICES.md") }
            }.buttonStyle(.link)
        }
        .font(.callout).foregroundStyle(.secondary).padding(.horizontal, 5)
    }

    private func shortcutRow(_ label: String, _ symbol: String, _ key: Binding<Hotkey>) -> some View {
        HStack {
            Label(label, systemImage: symbol).labelStyle(.titleAndIcon)
            Spacer()
            KeyCaps(shortcut: key.wrappedValue)
            Menu("変更") {
                Picker("修飾キー", selection: key.modifiers) {
                    ForEach([5, 3, 6, 9, 10, 12, 7, 13, 14, 11, 15] as [UInt8], id: \.self) { mask in
                        Text(Hotkey(code: 49, modifiers: mask).modifierLabel).tag(mask)
                    }
                }
                Picker("キー", selection: key.code) {
                    ForEach(Hotkey.names.keys.sorted(), id: \.self) { code in Text(Hotkey.names[code]!).tag(code) }
                }
            }
            .menuStyle(.borderlessButton).fixedSize()
            .accessibilityLabel(label + "ショートカットを変更")
            .help("他のアプリと競合する場合は修飾キーまたはキーを変更できます")
        }
    }

    @ViewBuilder private var input: some View {
        SettingGroup {
            speed("ポインタ感度", "cursorarrow", $model.settings.pointerSpeed)
            Divider()
            speed("スクロール速度", "arrow.up.arrow.down", $model.settings.scrollSpeed)
            Divider()
            Toggle(isOn: $model.settings.invertScroll) {
                Text("スクロール方向を反転").frame(maxWidth: .infinity, alignment: .leading)
            }
            Divider()
            Toggle(isOn: $model.settings.hideCursor) {
                Text("転送中はMacのカーソルを隠す").frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        SettingGroup {
            HStack {
                SettingLabel("キーボード配列", "keyboard", .indigo)
                Spacer()
                Picker("配列", selection: $model.settings.layout) {
                    Text("自動").tag(Layout.automatic)
                    Text("JIS").tag(Layout.jis)
                    Text("US").tag(Layout.us)
                }.labelsHidden().pickerStyle(.segmented).frame(width: 182)
            }
            Text("「自動」では英数・かなも送信します。iPhoneのハードウェアキーボードをMacと同じ配列に設定してください。")
                .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
        Text("マウスは3ボタン、ドラッグ、縦スクロールに対応します。Fn・メディアキー・Caps Lockの動作は保証していません。")
            .font(.callout).foregroundStyle(.secondary).padding(.horizontal, 5)
    }

    @ViewBuilder private var devices: some View {
        SettingGroup {
            PairingView(model: model)
            Divider()
            TextField("表示名", text: $model.settings.name).textFieldStyle(.roundedBorder)
            if let peer = model.settings.peer {
                HStack {
                    Text(peer.uuidString).font(.caption.monospaced()).foregroundStyle(.secondary)
                    Spacer()
                    Button("登録を解除…", role: .destructive) { confirmForget = true }
                        .confirmationDialog("SideHopの登録を解除しますか？", isPresented: $confirmForget) {
                            Button("登録を解除", role: .destructive) { model.forget() }
                        } message: { Text("OS側のペアリング情報は残ります。") }
                }
                Text("再ペアリング時は両方のBluetooth設定で登録を解除し、デバイスを追加し直してください。")
                    .font(.callout).foregroundStyle(.secondary)
            }
        }
        SettingGroup { Permissions(model: model) }
        Button("接続ガイドを開く") { model.showWelcome() }.buttonStyle(.glass)
    }

    private func speed(_ title: String, _ symbol: String, _ value: Binding<Double>) -> some View {
        HStack {
            SettingLabel(title, symbol)
            Spacer()
            Slider(value: value, in: 0.1...3, step: 0.1) { Text(title) }
                .labelsHidden().frame(width: 211)
            Text(String(format: "%.1f×", value.wrappedValue)).monospacedDigit().frame(width: 40)
        }
    }

    private func open(_ filename: String) {
        if let url = Bundle.main.resourceURL?.appendingPathComponent(filename) {
            NSWorkspace.shared.open([url], withApplicationAt: URL(fileURLWithPath: "/System/Applications/TextEdit.app"),
                                    configuration: NSWorkspace.OpenConfiguration(), completionHandler: nil)
        }
    }
}
