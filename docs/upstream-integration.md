# Phase 0 — darwin-bt-remote

2026-12-31 JST に upstream の e64cae983b8816e7e2f067e79025ffc49faf7e2d を取得。macOS 27.2.1 arm64、Xcode 27.3、Swift 6.4.4 で macOS Release ビルド、アドホック署名、署名検証、起動に成功。初回の BLE Guide を確認した。再現は上記 SHA の別作業ツリーで行う。

```sh
export CI_PRIMARY_REPOSITORY_PATH="$PWD"
./ci_scripts/ci_post_clone.sh
xcodebuild -project BTRemote.xcodeproj -scheme BTRemote -configuration Release \
  -destination 'platform=macOS' -derivedDataPath .build/DerivedData CODE_SIGNING_ALLOWED=NO build
codesign --force --sign - --entitlements BTRemote/entitlements.plist .build/DerivedData/Build/Products/Release/BTRemote.app
```

- 上流 build.sh の iOS、lint、配布は対象外。上流の生成スクリプトは XcodeGen と端末検索用の Nordic JSON を使う。上流アプリは macOS 13 以上で App Sandbox と Bluetooth entitlement が有効。
- BTHIDKit は Swift 6 のローカル Package（macOS 12 以上）。Combo と HIDReports はアプリ側。既定経路は BLE。HIDPeripheral は MainActor で CBPeripheralManager を操作。HIDCentral は同一 Apple Account など iPhone から見えない場合の Mac 発の接続にも使う。Classic は使用しない。
- Battery → Device Information → HID の順。サービス UUID は 128 bit、広告は 1812。Report Map と通知に暗号化を要求。2A4D の区別には 2908 の ID と種別が必要。マウス ID 1 は 3 ボタン、X/Y/縦ホイール各 ±127。横方向のフィールドはない。キーボード ID 2 は修飾 8 bit + 予約 + 6 キー。Protocol Mode は Report 固定、上流 Control Point は read のみ。
- 上流 send は全 activeRecipients へ通知し、read と次の購読用に最終値を共有する。pendingBroadcast は 1 件で上書きされる。subscribedCentrals は UUID 単位のため同じ 2A4D の購読を区別できない。SideHop では送信先指定、ID 別購読、混雑通知が必要。入力内容を共通キャッシュに載せない。
- DirectInputController は cgSessionEventTap、headInsertEventTap、defaultTap でセッション全体を捕捉する。Control + Option で解除。上流の画面で転送を止めても BLE を止める必要はない。コード上の確認と実機試験は区別する。

## 実機結果

この Mac で上流の Low Energy モードと広告開始、購読端末 1 台を確認。ユーザーが iPhone でポインタ移動と文字入力の成功を確認したので、基本 2 種の入力に関して Go と判断した。検証後に上流アプリを終了。機種・iOS 詳細、修飾キー、JIS、クリック、スクロール、グローバルな Direct Input、再接続、スリープ、SideHop 自体の試験はこの結果に含まない。

## SideHop での変更

- main のルートにライセンスと上流 BTHIDKit を取り込んだ。上流の履歴は upstream/main から参照できる。旧 BTRemote UI、iOS ターゲット、機器名データベースは SideHop に含めていない。
- Combo の広告名を SideHop に変更し、Classic 用 SDP を外した。Report Map、Report ID、初期レポート、暗号化要件、サービスと特性の順は維持した。HIDReports のキー定義を拡張した。
- HIDPeripheral の inputIDs と notify で Report ごとの購読確認と CBCentral 一台宛ての通知を行う。購読時の初期通知も新規購読者に限定する。共通の read キャッシュは初期値のまま。既存 send と pendingBroadcast は SideHop の転送経路で使わない。Control Point の書き込みが届いた場合は Suspend を反映するが、上流の read 特性を残しておりホストからの書き込みは保証できない。
- BTHIDKit の MainActor 制約に合わせ、イベント判定と通知処理を同一のシリアル実行環境に置いた。タップ内で送信せず最大 128 件のキューに入れ、メインキューで後から最大 16 件ずつ取り出す。混雑時は writable 通知を待ち、250 ms のタイムアウトでローカルへ戻す。モード変更と再接続で世代を更新する。MainActor 自体が混雑した場合の遅延は実測が必要。
- SideHop はサンドボックス外の個人用ビルド。権限と Secure Input を確認し、CGEventTap を有効化する。操作先と押下状態はメモリ内のみ。再起動時の再接続はユーザー操作で開始する。
