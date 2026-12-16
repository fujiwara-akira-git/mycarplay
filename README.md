# mycarplay

車で使う自作の CarPlay 風アプリのためのリポジトリ。
使う機器は Mio ER20(ドライブレコーダー)、iPhone、Apple Watch、Ray-Ban Meta(Blayzer Optics)。

## 中身

| 場所 | 内容 |
| --- | --- |
| [glasscam/](glasscam/) | Meta グラスのカメラ映像を iPhone で受け取る最小サンプル(Meta Wearables DAT 1.1.1)。使い方は [glasscam/README.md](glasscam/README.md) |
| [tools/er20_check.sh](tools/er20_check.sh) | Mio ER20 の Wi-Fi で何が取れるかを MacBook から調べる読み取り専用スクリプト |
| [.github/workflows/glasscam.yml](.github/workflows/glasscam.yml) | GlassCam をシミュレーター向けに GitHub 上でビルドして確認する |
