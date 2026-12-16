import Foundation
import Testing

@testable import DashcamKit

// tools/mock_er20.py を起動しているときだけ動く結合テスト。
//   python3 tools/mock_er20.py --port 8080 &
//   DASHCAM_MOCK=127.0.0.1:8080 swift test
// CI ではワークフローが模擬サーバーを立ててから実行する。

private let mockHost = ProcessInfo.processInfo.environment["DASHCAM_MOCK"]

@Test(.enabled(if: mockHost != nil))
func mockDetectListDownload() async throws {
  let host = try #require(mockHost)
  let client = try await DashcamClient.detect(hosts: ["127.0.0.2:1", host], timeout: 2)
  #expect(client.host == host)

  let files = try await client.list(.normal, pageSize: 4)
  // 模擬サーバーは Normal に 10 件持つ。ページ分割(4 件ずつ)をまたいで全部取れること。
  #expect(files.count == 10)
  #expect(files.first!.sortKey > files.last!.sortKey)

  let target = files.first!
  let dest = FileManager.default.temporaryDirectory
    .appendingPathComponent(UUID().uuidString)
    .appendingPathComponent(target.name)
  let box = ProgressBox()
  let saved = try await FileDownloader().download(
    from: try client.downloadURL(for: target), to: dest
  ) { got, _ in box.set(got) }
  let size = try FileManager.default.attributesOfItem(atPath: saved.path)[.size] as? Int64
  #expect(size == target.size)
  #expect(box.value == target.size)
}

@Test(.enabled(if: mockHost != nil))
func mockMissingFileIs404() async throws {
  let host = try #require(mockHost)
  // AIT / Novatek どちらの模擬サーバーでも、ないファイルは 404 になること
  let client = try await DashcamClient.detect(hosts: [host], timeout: 2)
  let dest = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
  await #expect(throws: DashcamError.self) {
    _ = try await FileDownloader().download(
      from: try client.downloadURL(for: DashcamFile(path: client.kind == .ait ? "/SD/none.MP4" : "/CARDV/MOVIE/none.MP4", category: .normal)),
      to: dest)
  }
}

private final class ProgressBox: @unchecked Sendable {
  private let lock = NSLock()
  private var v: Int64 = 0
  func set(_ x: Int64) { lock.withLock { v = x } }
  var value: Int64 { lock.withLock { v } }
}

@Test(.enabled(if: mockHost != nil))
func mockListRespectsMaxFiles() async throws {
  let host = try #require(mockHost)
  let client = try await DashcamClient.detect(hosts: [host], timeout: 2)
  let files = try await client.list(.normal, pageSize: 4, maxFiles: 6)
  #expect(files.count == 6)
}
