import DashcamKit
import Observation
import SwiftUI

/// 接続 → 一覧 → 選択 → 転送 → 保存 をまとめたモデル。
@Observable
@MainActor
final class TransferModel {
  // 接続
  var client: DashcamClient?
  var firmware: String?
  var isConnecting = false

  // 一覧
  var category: FileCategory = .normal
  var files: [DashcamFile] = []
  var isLoading = false
  var selection = Set<String>()

  // 転送
  var isTransferring = false
  var currentName = ""
  var currentReceived: Int64 = 0
  var currentExpected: Int64 = 0
  var doneCount = 0
  var totalCount = 0

  /// 画面の下に出す一言。
  var message = ""

  // 設定(UserDefaults に保存)
  var destination: SaveDestination {
    didSet { defaults.set(destination.rawValue, forKey: Keys.destination) }
  }
  /// 自動判定より先に試す接続先(例: 192.72.1.1、模擬サーバーなら 127.0.0.1:8080)。
  var customHost: String {
    didSet { defaults.set(customHost, forKey: Keys.customHost) }
  }
  /// 転送済みのファイル(カメラ上のパス)。一覧で印を付けるため。
  private(set) var transferred: Set<String> {
    didSet { defaults.set(Array(transferred), forKey: Keys.transferred) }
  }

  @ObservationIgnored private let defaults = UserDefaults.standard
  @ObservationIgnored private var transferTask: Task<Void, Never>?
  /// 一番新しい reload の番号。古い reload の結果は捨てる。
  @ObservationIgnored private var reloadGeneration = 0

  private enum Keys {
    static let destination = "destination"
    static let customHost = "customHost"
    static let transferred = "transferred"
    static let lastHost = "lastHost"
  }

  init() {
    destination =
      SaveDestination(rawValue: defaults.string(forKey: Keys.destination) ?? "") ?? .photos
    customHost = defaults.string(forKey: Keys.customHost) ?? ""
    transferred = Set(defaults.stringArray(forKey: Keys.transferred) ?? [])
  }

  // MARK: - 接続

  func connect() async {
    guard !isConnecting else { return }
    isConnecting = true
    defer { isConnecting = false }
    message = "ドラレコを探しています…"
    let custom = customHost.trimmingCharacters(in: .whitespaces)
    let hosts = [custom, defaults.string(forKey: Keys.lastHost) ?? ""] + DashcamClient.defaultHosts
    do {
      let found = try await DashcamClient.detect(hosts: hosts)
      defaults.set(found.host, forKey: Keys.lastHost)
      client = found
      message = "\(found.host) に接続しました(\(found.kind.label))"
      firmware = await found.firmwareVersion()
      await reload()
    } catch {
      message = error.localizedDescription
    }
  }

  func disconnect() {
    cancelTransfer()
    client = nil
    files = []
    selection = []
    firmware = nil
    message = ""
  }

  // MARK: - 一覧

  func reload() async {
    // 転送中はドラレコに別の要求を送らない(1 本しかさばけないカメラがあるため)
    guard let client, !isTransferring else { return }
    reloadGeneration += 1
    let generation = reloadGeneration
    isLoading = true
    defer { if generation == reloadGeneration { isLoading = false } }
    do {
      let list = try await client.list(category)
      guard generation == reloadGeneration else { return }
      files = list
      selection.formIntersection(list.map(\.id))
      if list.isEmpty { message = "\(category.label)のファイルはありません" }
    } catch {
      guard generation == reloadGeneration else { return }
      files = []
      selection = []
      message = "一覧を取得できません: \(error.localizedDescription)"
    }
  }

  func toggle(_ file: DashcamFile) {
    if selection.contains(file.id) {
      selection.remove(file.id)
    } else {
      selection.insert(file.id)
    }
  }

  func selectAll() { selection = Set(files.map(\.id)) }
  func selectNone() { selection = [] }
  func selectNotTransferred() { selection = Set(files.map(\.id).filter { !transferred.contains($0) }) }

  func isTransferred(_ file: DashcamFile) -> Bool { transferred.contains(file.id) }

  func forgetTransferred() { transferred = [] }

  var selectedBytes: Int64 {
    files.filter { selection.contains($0.id) }.compactMap(\.size).reduce(0, +)
  }

  // MARK: - 転送

  func startTransfer() {
    guard let client, !isTransferring else { return }
    // 古いものから順に送る(写真アプリでも時系列に並ぶように)
    let targets = files.filter { selection.contains($0.id) }.sorted { $0.sortKey < $1.sortKey }
    guard !targets.isEmpty else { return }
    let destination = destination

    isTransferring = true
    doneCount = 0
    totalCount = targets.count
    UIApplication.shared.isIdleTimerDisabled = true  // 転送中に画面が消えて止まらないように

    let staging = Saver.downloadsDirectory.appendingPathComponent(UUID().uuidString)
    transferTask = Task {
      defer { try? FileManager.default.removeItem(at: staging) }
      var savedToFilesInstead = 0
      var failed: [String] = []
      for file in targets {
        if Task.isCancelled { break }
        currentName = file.name
        currentReceived = 0
        currentExpected = file.size ?? 0
        do {
          let tmp = staging.appendingPathComponent(file.name)
          let url = try client.downloadURL(for: file)
          let downloaded = try await FileDownloader().download(from: url, to: tmp) { got, expected in
            Task { @MainActor in self.updateProgress(got, expected) }
          }
          let where_ = try await Saver.save(
            downloaded, isPhoto: file.isPhoto, folder: file.category.label, to: destination)
          if where_ != destination { savedToFilesInstead += 1 }
          transferred.insert(file.id)
          selection.remove(file.id)
          doneCount += 1
        } catch is CancellationError {
          break
        } catch let e as URLError where e.code == .cancelled {
          break
        } catch {
          NSLog("[DashcamTransfer] \(file.name) failed: \(error)")
          failed.append("\(file.name): \(error.localizedDescription)")
          if error is SaveError { break }  // 写真の権限がない場合は続けても同じ
        }
      }
      finishTransfer(savedToFilesInstead: savedToFilesInstead, failed: failed)
    }
  }

  private func updateProgress(_ got: Int64, _ expected: Int64) {
    currentReceived = got
    if expected > 0 { currentExpected = expected }
  }

  func cancelTransfer() {
    transferTask?.cancel()
  }

  private func finishTransfer(savedToFilesInstead: Int, failed: [String]) {
    var parts = ["\(doneCount) / \(totalCount) 件を転送しました"]
    if savedToFilesInstead > 0 {
      parts.append("うち \(savedToFilesInstead) 件は写真アプリが受け付けなかったのでファイルアプリに保存")
    }
    if !failed.isEmpty {
      parts.append("失敗 \(failed.count) 件: " + failed.joined(separator: " / "))
    }
    message = parts.joined(separator: "。")
    isTransferring = false
    currentName = ""
    transferTask = nil
    UIApplication.shared.isIdleTimerDisabled = false
  }
}
