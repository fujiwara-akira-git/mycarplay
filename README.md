# mycarplay

車で使う自作の CarPlay 風アプリのためのリポジトリ。
使う機器は Mio ER20(ドライブレコーダー)、iPhone、Apple Watch、Ray-Ban Meta(Blayzer Optics)。

## 中身

| 場所 | 内容 |
| --- | --- |
| [glasscam/](glasscam/) | Meta グラスのカメラ映像を iPhone で受け取る最小サンプル(Meta Wearables DAT 1.1.1)。使い方は [glasscam/README.md](glasscam/README.md) |
| [dashcam/](dashcam/) | ER20 の録画を一覧して、選んだものを iPhone(写真 / ファイル)に転送するアプリ。使い方は [dashcam/README.md](dashcam/README.md) |
| [tools/er20_check.sh](tools/er20_check.sh) | Mio ER20 の Wi-Fi で何が取れるかを MacBook から調べる読み取り専用スクリプト |
| [tools/mock_er20.py](tools/mock_er20.py) | 模擬 ER20。車に行かずに Mac で転送アプリを試すため |
| [.github/workflows/dashcam.yml](.github/workflows/dashcam.yml) | 転送アプリのテストとビルドを GitHub 上で確認する |
| [.github/workflows/glasscam.yml](.github/workflows/glasscam.yml) | GlassCam をシミュレーター向けに GitHub 上でビルドして確認する |
