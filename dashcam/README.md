# ドラレコ転送(DashcamTransfer)

Mio ER20 の録画を iPhone で一覧して、選んだものを iPhone に転送するアプリ。
保存先は写真アプリかファイルアプリ(「このiPhone内 > ドラレコ転送」)を選べる。

## できること

- ER20 の Wi-Fi につないだ iPhone から、ドラレコを自動で探して接続
- 種類(通常 / イベント / 駐車 / 写真)ごとの一覧。新しい順
- タップで選択、「すべて選択」「未転送をすべて選択」
- 選んだファイルを 1 本ずつダウンロードして保存。進み具合の表示と中止
- 転送済みの印(同じものを二度送らないように)
- 写真アプリが受け付けない形式は、自動でファイルアプリ側に保存

カメラへの書き込み(設定変更・削除・録画停止)は一切しない。

## ER20 の通信方式について(未確認)

ER20 の通信方式はまだ実機で確かめていない。このアプリは次の 2 方式に対応していて、つないだときに自動で判定する。

| 方式 | 一覧 | ダウンロード | 主な IP |
| --- | --- | --- | --- |
| AIT 系 CGI(本命。MiVue 866 と同じと推測) | `/cgi-bin/Config.cgi?action=dir&property=Normal&format=all&count=50&from=0` | `/SD/...` | 192.72.1.1、192.168.0.1 |
| Novatek 系 | `/?custom=1&cmd=3015` | `/CARDV/...` | 192.168.1.254 |

車内で `tools/er20_check.sh` を実行した結果(zip)が届いたら、IP・一覧の形・フォルダ名をここに合わせて直す。
直す場所はほぼ `DashcamKit/Sources/DashcamKit/` の中だけ。

## ファイル構成

```
project.yml                              XcodeGen の定義
DashcamKit/                              通信部分(Swift Package。Mac で swift test できる)
  Sources/DashcamKit/DashcamClient.swift   接続先の判定、一覧、ダウンロード URL
  Sources/DashcamKit/FileListParser.swift  AIT / Novatek の応答の解析
  Sources/DashcamKit/FileDownloader.swift  進み具合つきダウンロード
  Tests/DashcamKitTests/                   解析のテストと、模擬ドラレコ相手の結合テスト
DashcamTransfer/                         アプリ本体(SwiftUI)
  TransferModel.swift                      接続 → 一覧 → 選択 → 転送 → 保存
  Saver.swift                              写真アプリ / ファイルアプリへの保存
  ContentView.swift                        画面
Support/Info.plist                       ローカル http の許可、写真への追加の説明文
../tools/mock_er20.py                    模擬ドラレコ(Mac で試すため)
```

## Mac でのビルドと実行

1. XcodeGen を入れる(GlassCam で入れていれば不要)。

   ```sh
   brew install xcodegen
   ```

2. プロジェクトを作って開く。

   ```sh
   cd dashcam
   xcodegen generate
   open DashcamTransfer.xcodeproj
   ```

3. `project.yml` の `PRODUCT_BUNDLE_IDENTIFIER` と `DEVELOPMENT_TEAM` を自分のものにする
   (または Xcode の Signing & Capabilities で Team を選ぶ)。

4. iPhone をつないで Run。

## 車に行かずに試す(Mac の模擬ドラレコ)

```sh
python3 tools/mock_er20.py                 # 127.0.0.1:8080 で起動
```

- シミュレーターで試す: アプリの設定 > 接続先 に `127.0.0.1:8080` を入れて「ドラレコに接続」。
  ダミーのファイルは中身が動画ではないので、写真アプリには入らずファイルアプリ側に保存される。
- 本物の動画で試す: `python3 tools/mock_er20.py --videos ~/Movies/テスト` で、そのフォルダの MP4 / JPG を一覧に出す。
- 実機の iPhone から試す: `--bind 0.0.0.0` で起動し、接続先に Mac の IP と `:8080` を入れる(同じ Wi-Fi で)。
- Novatek 系の真似: `--kind novatek`。

通信部分のテスト:

```sh
python3 tools/mock_er20.py &               # 別のターミナルでも可
cd dashcam/DashcamKit
DASHCAM_MOCK=127.0.0.1:8080 swift test
```

GitHub では `.github/workflows/dashcam.yml` が同じテストとアプリのビルドを毎回実行する。

## 車での使い方

1. ER20 の Wi-Fi をオンにして、iPhone の設定 > Wi-Fi で ER20 につなぐ
   (「インターネット未接続」と出てもそのままでよい)。
2. アプリで「ドラレコに接続」。初回は「ローカルネットワーク」の許可を求められるので許可する。
   許可した直後は失敗することがあるので、もう一度押す。
3. 種類を選び、送りたいファイルをタップして、下のボタンで転送。
4. 転送中は画面を開いたままにする(閉じるとダウンロードが止まる)。

## 分かっていないこと・注意

- ER20 が本当に AIT 系か、IP がどれかは未確認。見つからないときは、設定の「接続先」に
  iPhone の設定 > Wi-Fi > ER20 の (i) に出る「ルーター」の IP を入れて試す。
- ドラレコの Wi-Fi は遅く、1 分の動画(100〜200 MB 程度)で 1 本あたり数十秒〜数分かかる見込み。
- 録画中でもダウンロードできるかは未確認。MiVue Pro アプリが再生のときに録画を止めているなら、
  同じことが必要になるかもしれない(このアプリはカメラの状態を変えないので、その場合は一覧が空になるか失敗する)。
- ドラレコの Wi-Fi につながっている間に、モバイル通信でネット(地図など)が使えるかは未確認。
- サムネイル表示、GPS(NMEA)ファイルの同時取得はまだない。
