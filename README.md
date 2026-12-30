# SideHop

Macのキーボードとトラックパッドを、Bluetooth LEでiPhoneに切り替えるメニューバーアプリです。iPhoneには標準のキーボードと相対マウスとして接続します。専用アプリ、ネットワーク、USB機器は不要です。

| 操作 | 初期設定 |
|---|---|
| MacとiPhoneを切り替える | Control + Option + Space |
| 強制的にMacへ戻る | Control + Option + Esc |

## ローカルビルド

Apple Silicon、macOS 27.2.1、Xcode 27.3、Swift 6.4.4、XcodeGen で確認しました。対応環境は macOS 26 以降、ビルドには Xcode 26 以降が必要です。macOS 26 実機での動作は未確認です。XcodeGen がない場合は `brew install xcodegen` で導入してください。

```sh
swift test
./build.sh
open .build/DerivedData/Build/Products/Release/SideHop.app
```

build.sh は XcodeGen でプロジェクトを生成し、arm64 の Release をビルドします。署名、Bluetooth の利用目的とメニューバー専用設定を検証します。開発時は生成した SideHop.xcodeproj でも実行できます。常用する場合は終了後に .app をアプリケーションフォルダへコピーし、その場所から起動して権限を付与します。

個人用のアドホック署名が既定です。再ビルドや移動後に権限を付与し直す必要がある場合があります。手元のコード署名用 ID は `SIGNING_IDENTITY="Apple Development: …" ./build.sh` で指定できます。App Sandbox は無効です。公証・配布用の署名は行っていません。

## 最初の接続

1. 他の HID 広告アプリを終了し、SideHop を開きます。アクセシビリティ、入力監視、Bluetooth を許可してください。OS に求められた場合は SideHop を再起動します。
2. iPhone の「設定 → アクセシビリティ → タッチ → AssistiveTouch」をオンにします。Mac で「デバイスを追加」を押し、iPhone の「Bluetooth」または AssistiveTouch の「デバイス」から SideHop か Mac 名を選択し、双方でペアリングを確認します。
3. 同じ Apple Account で既に連携している場合など、一覧に出ないときは広告中に Mac から検索して自分の iPhone を選びます。検索画面を閉じると登録候補を確認できます。Mac 発の接続だけでは入力を転送できません。
4. キーボードとマウスの両方を購読した端末が候補に出ます。自分の iPhone の接続操作に対応する候補だけを「登録」してください。UUID は CoreBluetooth の識別子です。複数の候補を判別できない場合は停止し、他の機器を切断してやり直してください。
5. 「Bluetooth 接続済み」でも操作先は Mac です。iPhone でメモを開き、切り替えキーを押してすべて離します。操作先の表示を確認してから入力します。同じショートカットでもう一度 Mac に戻ります。

次回起動時はメニューバーのノートPCアイコン →「接続と権限…」→「再接続」を押します。登録情報は残ります。切り替えごとの接続操作は不要です。登録解除は SideHop の選択を消します。OS のボンディング情報は別管理です。識別子の変更や古い Report Map が疑われる場合は、両側の Bluetooth 設定から該当する登録を解除し、再ペアリングしてください。

## 対応範囲と復旧

- 内蔵および外付けのセッション入力を一括で切り替えます。文字列の記録、ネットワーク送信、クリップボード参照はしません。UserDefaults に設定と登録先を保存します。ログイン時の起動は SMAppService が管理します。
- 6 キーと左右修飾キーに対応します。リピートはホスト側に任せます。日本語入力は iPhone 側のハードウェアキーボード配列と IME を合わせてください。自動と JIS では英数・かな・円記号・ろを変換します。US では JIS 専用キーを無視します。
- マウスは相対移動、左・右・中ボタン、ドラッグ、縦スクロールです。上流の Report Map に水平ホイールがないため横スクロールは未対応です。特殊キー、システムジェスチャー、マルチタッチ、画面ミラーリングは対象外です。
- 転送中の通常のクリックも iPhone に送ります。Mac に戻るにはまず強制復帰キーを使ってください。入力監視停止時は Mac 操作に戻り、メニューバーから終了できます。必要であれば macOS の強制終了を使用してください。
- 購読解除、Bluetooth 停止、保護入力、権限喪失、スリープ、送信キュー超過などを検知すると転送を停止します。通知の受理から iPhone への到達、物理切断や iPhone のロックの即時検知、切断後のキー解放は保証できません。再購読時と転送開始時に解放状態を送ります。

## 検証と出典

`swift test` で HID 変換、JIS、左右修飾キー、切り替え 100 往復、誤送信防止、キュー順序、再送、障害復旧を検査します。100 往復は模擬通信での試験です。[実機試験表](docs/device-test-matrix.md) に確認済みの範囲と残りの手順を記録しています。

[jqssun/darwin-bt-remote](https://github.com/jqssun/darwin-bt-remote) の `e64cae983b8816e7e2f067e79025ffc49faf7e2d` を基にしています。[上流調査・変更点](docs/upstream-integration.md) と [第三者表記](THIRD_PARTY_NOTICES.md) を参照してください。[AGPL-3.0-only](LICENSE) が適用されます。
