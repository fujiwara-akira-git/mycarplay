import Foundation

/// ドラレコの通信方式。ER20 は未確認で、AIT 系(MiVue 866 と同じ)が本命。
public enum CameraKind: String, Sendable, Codable {
  /// HTTP /cgi-bin/Config.cgi?action=dir で一覧、/SD/... からダウンロード
  case ait
  /// HTTP /?custom=1&cmd=3015 で一覧、/CARDV/... などからダウンロード
  case novatek

  public var label: String {
    switch self {
    case .ait: "AIT 系 CGI"
    case .novatek: "Novatek 系"
    }
  }
}

/// ドラレコ上のフォルダの種類。AIT 系の action=dir の property 名と同じ。
public enum FileCategory: String, CaseIterable, Sendable, Identifiable, Codable {
  case normal = "Normal"
  case event = "Event"
  case parking = "Parking"
  case photo = "Photo"

  public var id: String { rawValue }

  public var label: String {
    switch self {
    case .normal: "通常"
    case .event: "イベント"
    case .parking: "駐車"
    case .photo: "写真"
    }
  }
}

/// ドラレコ上の 1 ファイル。
public struct DashcamFile: Identifiable, Hashable, Sendable {
  /// カメラ上のパス。必ず "/" で始まる(例: /SD/Normal/F/FILE240101-120000F.MP4)。
  public var path: String
  /// バイト数。カメラが返さないときは nil。
  public var size: Int64?
  /// カメラが返す日時の文字列(例: 2026-12-16 12:00:00)。
  public var time: String?
  public var category: FileCategory

  public init(path: String, size: Int64? = nil, time: String? = nil, category: FileCategory) {
    self.path = path.hasPrefix("/") ? path : "/" + path
    self.size = size
    self.time = time
    self.category = category
  }

  public var id: String { path }

  public var name: String {
    path.split(separator: "/").last.map(String.init) ?? path
  }

  /// 拡張子(大文字)。
  public var fileExtension: String {
    (name as NSString).pathExtension.uppercased()
  }

  public var isVideo: Bool {
    ["MP4", "MOV", "TS", "AVI", "M4V"].contains(fileExtension)
  }

  public var isPhoto: Bool {
    ["JPG", "JPEG", "HEIC", "PNG"].contains(fileExtension)
  }

  /// 並べ替え用のキー。日時があれば日時、なければ名前。
  public var sortKey: String { (time ?? "") + name }
}
