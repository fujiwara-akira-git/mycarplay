# GlassCam

Ray-Ban Meta(Blayzer Optics など)のカメラ映像を iPhone で受け取る最小サンプル。
Meta Wearables Device Access Toolkit(DAT)iOS 1.1.1 を使う。

できること:

- Meta AI アプリへの登録と解除
- カメラ権限の確認と要求
- 映像のライブプレビュー(解像度 360p / 504p / 720p、2〜30 fps を選べる)
- ストリーム中の静止画撮影
- グラスなしでの動作確認(Debug ビルドのモック。iPhone の背面カメラを代わりに流す)

## 必要なもの

- Mac と Xcode 26.4 以上
- iOS 17.2 以上の iPhone
- Meta AI アプリ V292 以上、グラスのファームウェア V130 以上
- Meta 開発者アカウント(本人確認済み)と、Meta AI アプリの Developer Mode

## ファイル構成

```
project.yml                  XcodeGen の定義(Xcode プロジェクトはここから作る)
GlassCam/GlassCamApp.swift   SDK 初期化、Meta AI からの戻り URL 処理
GlassCam/GlassCamModel.swift 登録・権限・セッション・映像受信
GlassCam/ContentView.swift   画面
GlassCam/MockGlasses.swift   グラスなしで試すためのモック(Debug のみ)
Support/Info.plist           MWDAT 設定、Bluetooth / ローカルネットワークの説明文
Support/GlassCam.entitlements Hotspot Configuration、Wi-Fi 情報
(リポジトリ直下の .github/workflows/glasscam.yml で GitHub 上のビルドを確認)
```

## Mac でのビルドと実行

1. XcodeGen を入れる。

   ```sh
   brew install xcodegen
   ```

2. このフォルダで Xcode プロジェクトを作って開く。

   ```sh
   xcodegen generate
   open GlassCam.xcodeproj
   ```

   初回は Swift Package(meta-wearables-dat-ios 1.1.1)の取得に少し時間がかかる。

3. Xcode でターゲット GlassCam の Signing & Capabilities を開き、Team に自分の Apple Developer チームを選ぶ。
   Bundle Identifier を `com.example.glasscam` から自分のもの(例: `com.<自分の名前>.glasscam`)に変える。
   毎回 `xcodegen generate` で上書きされないよう、`project.yml` の `PRODUCT_BUNDLE_IDENTIFIER` と `DEVELOPMENT_TEAM` も同じ値に書き換えておく。

4. iPhone を Mac につなぎ、実行先に選んで Run(⌘R)。
   初回は iPhone の「設定 > 一般 > VPN とデバイス管理」で開発元を信頼し、「設定 > プライバシーとセキュリティ > デベロッパモード」をオンにする必要がある。

### グラスなしで試す(モック)

5. アプリ下部の「モック(グラスなし)」をオンにする。登録済み・許可済みの状態になる。
6. 「映像を開始」を押すと、iPhone の背面カメラの映像がグラスの映像として流れる。

シミュレーターにはカメラがないため、モックも実機で試す。

### グラスで試す

7. Meta AI アプリの「設定 > アプリ情報」でバージョン番号を 5 回タップし、Developer Mode をオンにする。
8. GlassCam で「Meta AI アプリで登録」を押す。Meta AI アプリに切り替わるので承認すると、GlassCam に戻る。
9. 「映像を開始」を押す。初回はカメラ権限の承認で再び Meta AI アプリに切り替わる。
10. iPhone が「グラスの Wi-Fi に接続しますか」と聞いてきたら接続する。映像は Wi-Fi で届く。

## うまくいかないとき

| 症状 | 確認すること |
| --- | --- |
| 登録ボタンを押しても何も起きない | Meta AI アプリの Developer Mode、Meta 開発者アカウントの本人確認 |
| 登録後にアプリへ戻らない | Info.plist の `CFBundleURLSchemes` と `MWDAT > AppLinkURLScheme` が `glasscam` でそろっているか |
| `deviceNotConnected` で映像が来ない | ローカルネットワークの許可、グラスの Wi-Fi への参加、Hotspot Configuration の entitlement |
| `thermalHot` / `batteryLow` | グラスを冷ます、充電する |
| 別のアプリを登録したら GlassCam が外れた | Developer Mode では登録できるサードパーティアプリは 1 つだけ |
| 開始直後に止まる | グラスのヒンジを開いて装着しているか。タッチパッドを 1 回タップすると一時停止になる |

## 注意

- アプリを裏に回すと、映像が止まることがある(Meta の公式サンプルは裏に回ったらセッションを終える作り)。
- 映像は iPhone がグラスの Wi-Fi に参加して受け取る。その間は、ほかの Wi-Fi 機器(Wi-Fi 接続のドライブレコーダーなど)と同時につなげない見込み。
- MWDATMockDevice は Release ビルドにもリンクされるが、モックのコードは Debug ビルドにしか入らない。

## 参考

- [meta-wearables-dat-ios](https://github.com/facebook/meta-wearables-dat-ios)(公式サンプル CameraAccess を参考にした)
- [iOS への組み込みガイド](https://wearables.developer.meta.com/docs/develop/dat/build-integration-ios/)
