// swift-tools-version: 6.0
// ドラレコとの通信部分(一覧の取得・解析・ダウンロード)。
// UI を含まないので、Mac で `swift test` だけで確認できる。
import PackageDescription

let package = Package(
  name: "DashcamKit",
  platforms: [.iOS(.v17), .macOS(.v14)],
  products: [
    .library(name: "DashcamKit", targets: ["DashcamKit"])
  ],
  targets: [
    .target(name: "DashcamKit"),
    .testTarget(name: "DashcamKitTests", dependencies: ["DashcamKit"]),
  ]
)
