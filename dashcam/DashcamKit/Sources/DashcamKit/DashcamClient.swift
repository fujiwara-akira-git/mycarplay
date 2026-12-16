import Foundation

public enum DashcamError: LocalizedError, Sendable {
  case notFound(tried: [String])
  case http(Int)
  case badURL(String)
  case badResponse(String)
  case busy

  public var errorDescription: String? {
    switch self {
    case .notFound(let tried):
      "ドラレコが見つかりません(試した IP: \(tried.joined(separator: ", ")))。"
        + "iPhone が ER20 の Wi-Fi につながっているか確認してください。"
    case .http(let code): "ドラレコが HTTP \(code) を返しました。"
    case .badURL(let s): "URL を作れません: \(s)"
    case .badResponse(let s): "ドラレコの応答が一覧の形ではありません: \(s)"
    case .busy: "別のダウンロードが進行中です。"
    }
  }
}

/// ドラレコとの通信。読み取り専用で、設定の変更や削除はしない。
public struct DashcamClient: Sendable, Hashable {
  /// "192.72.1.1" や、Mac の模擬サーバー用の "127.0.0.1:8080"。
  public let host: String
  public let kind: CameraKind

  public init(host: String, kind: CameraKind) {
    self.host = host
    self.kind = kind
  }

  /// 試す IP の既定値。ER20 の実機で分かったら先頭に足す。
  public static let defaultHosts = [
    "192.72.1.1",  // MiVue 866 など AIT 系
    "192.168.0.1",  // Rider DC Pro
    "192.168.1.254",  // Novatek 系に多い
    "192.168.42.1",
  ]

  // MARK: - 接続先の自動判定

  /// hosts を順に試し、AIT 系か Novatek 系として応答した最初のものを返す。
  public static func detect(hosts: [String], timeout: TimeInterval = 3) async throws -> DashcamClient {
    var tried: [String] = []
    for host in hosts where !host.isEmpty && !tried.contains(host) {
      tried.append(host)
      if let kind = await probe(host: host, timeout: timeout) {
        return DashcamClient(host: host, kind: kind)
      }
    }
    throw DashcamError.notFound(tried: tried)
  }

  static func probe(host: String, timeout: TimeInterval) async -> CameraKind? {
    let session = URLSession(configuration: .dashcam(requestTimeout: timeout))
    defer { session.finishTasksAndInvalidate() }

    if let url = URL(string: "http://\(host)/cgi-bin/Config.cgi?action=get&property=status"),
      let (data, resp) = try? await session.data(from: url),
      (resp as? HTTPURLResponse)?.statusCode == 200,
      AITParser.isOK(data)
    {
      return .ait
    }
    if let url = URL(string: "http://\(host)/?custom=1&cmd=3012"),
      let (data, resp) = try? await session.data(from: url),
      (resp as? HTTPURLResponse)?.statusCode == 200,
      String(decoding: data, as: UTF8.self).range(of: "<Function>", options: .caseInsensitive) != nil
    {
      return .novatek
    }
    return nil
  }

  // MARK: - 情報

  /// ファームウェアの版。取れなければ nil。
  public func firmwareVersion() async -> String? {
    switch kind {
    case .ait:
      let key = "Vendor.DeviceInfo.Version.Firmware"
      guard let data = try? await get("/cgi-bin/Config.cgi?action=get&property=\(key)") else {
        return nil
      }
      let props = AITParser.properties(data)
      return props[key] ?? props.values.first
    case .novatek:
      guard let data = try? await get("/?custom=1&cmd=3012") else { return nil }
      return RecordExtractor.records(in: data, recordTag: "Function").first?["string"]
    }
  }

  // MARK: - 一覧

  /// 指定した種類のファイル一覧。新しい順。
  public func list(_ category: FileCategory, pageSize: Int = 50, maxFiles: Int = 3000) async throws
    -> [DashcamFile]
  {
    let files: [DashcamFile]
    switch kind {
    case .ait:
      files = try await listAIT(category, pageSize: pageSize, maxFiles: maxFiles)
    case .novatek:
      let data = try await get("/?custom=1&cmd=3015")
      try Self.requireXML(data, root: "LIST")
      files = NovatekParser.parseFileList(data).filter { $0.category == category }
    }
    return Array(files.sorted { $0.sortKey > $1.sortKey }.prefix(maxFiles))
  }

  private func listAIT(_ category: FileCategory, pageSize: Int, maxFiles: Int) async throws
    -> [DashcamFile]
  {
    var all: [DashcamFile] = []
    var seen = Set<String>()
    var from = 0
    while all.count < maxFiles {
      let data = try await get(
        "/cgi-bin/Config.cgi?action=dir&property=\(category.rawValue)&format=all&count=\(pageSize)&from=\(from)")
      try Self.requireXML(data, root: "DCIM")
      let page = AITParser.parseDir(data, category: category)
      let fresh = page.filter { seen.insert($0.path).inserted }
      all += fresh.prefix(maxFiles - all.count)
      // from を無視して同じものを返すカメラがあるので、新しいものがなければ止める。
      if page.count < pageSize || fresh.isEmpty { break }
      from += page.count
    }
    return all
  }

  /// 一覧の応答が XML でなければ(カメラ側のエラー文など)空の一覧とみなさずエラーにする。
  static func requireXML(_ data: Data, root: String) throws {
    let text = String(decoding: data.prefix(4096), as: UTF8.self)
    guard text.range(of: "<\(root)", options: .caseInsensitive) != nil else {
      throw DashcamError.badResponse(
        String(text.prefix(80)).replacingOccurrences(of: "\n", with: " "))
    }
  }

  // MARK: - ダウンロード

  public func downloadURL(for file: DashcamFile) throws -> URL {
    let encoded = file.path.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? file.path
    guard let url = URL(string: "http://\(host)\(encoded)") else {
      throw DashcamError.badURL(file.path)
    }
    return url
  }

  // MARK: - 共通

  func get(_ pathAndQuery: String) async throws -> Data {
    guard let url = URL(string: "http://\(host)\(pathAndQuery)") else {
      throw DashcamError.badURL(pathAndQuery)
    }
    let session = URLSession(configuration: .dashcam(requestTimeout: 10))
    defer { session.finishTasksAndInvalidate() }
    let (data, resp) = try await session.data(from: url)
    if let code = (resp as? HTTPURLResponse)?.statusCode, code != 200 {
      throw DashcamError.http(code)
    }
    return data
  }
}

extension URLSessionConfiguration {
  /// ドラレコ向けの設定。キャッシュなし、Cookie なし、待たずに失敗させる。
  static func dashcam(requestTimeout: TimeInterval, resourceTimeout: TimeInterval = 60)
    -> URLSessionConfiguration
  {
    let c = URLSessionConfiguration.ephemeral
    c.timeoutIntervalForRequest = requestTimeout
    c.timeoutIntervalForResource = resourceTimeout
    c.waitsForConnectivity = false
    c.httpMaximumConnectionsPerHost = 1
    c.requestCachePolicy = .reloadIgnoringLocalCacheData
    return c
  }
}
