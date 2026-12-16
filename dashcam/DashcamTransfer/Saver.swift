import Foundation
import Photos

/// 転送したファイルの保存先。
enum SaveDestination: String, CaseIterable, Identifiable {
  /// 写真アプリ(動画・写真として)
  case photos
  /// ファイルアプリの「このiPhone内 > ドラレコ転送」
  case files

  var id: String { rawValue }

  var label: String {
    switch self {
    case .photos: "写真アプリ"
    case .files: "ファイルアプリ"
    }
  }
}

enum SaveError: LocalizedError {
  case photosDenied

  var errorDescription: String? {
    switch self {
    case .photosDenied: "写真への追加が許可されていません(設定 > ドラレコ転送 > 写真)。"
    }
  }
}

enum Saver {
  /// ダウンロード途中のファイルを置く場所。
  static var downloadsDirectory: URL {
    FileManager.default.temporaryDirectory.appendingPathComponent("downloads", isDirectory: true)
  }

  /// ファイルアプリに見える保存先(Documents/<種類>/)。
  static func filesDirectory(for folder: String) -> URL {
    URL.documentsDirectory.appendingPathComponent(folder, isDirectory: true)
  }

  /// file を destination に保存する。保存できたら元の一時ファイルは消える。
  /// 写真アプリが受け付けない形式なら、ファイルアプリに保存して .files を返す。
  static func save(_ file: URL, isPhoto: Bool, folder: String, to destination: SaveDestination)
    async throws -> SaveDestination
  {
    if destination == .photos {
      do {
        try await saveToPhotos(file, isPhoto: isPhoto)
        try? FileManager.default.removeItem(at: file)
        return .photos
      } catch SaveError.photosDenied {
        throw SaveError.photosDenied
      } catch {
        NSLog("[DashcamTransfer] Photos rejected \(file.lastPathComponent): \(error)")
        // 形式が合わないなど。ファイルアプリに回す。
      }
    }
    try saveToFiles(file, folder: folder)
    return .files
  }

  private static func saveToPhotos(_ file: URL, isPhoto: Bool) async throws {
    let status = await PHPhotoLibrary.requestAuthorization(for: .addOnly)
    guard status == .authorized || status == .limited else { throw SaveError.photosDenied }
    try await PHPhotoLibrary.shared().performChanges {
      let options = PHAssetResourceCreationOptions()
      options.originalFilename = file.lastPathComponent
      options.shouldMoveFile = false
      PHAssetCreationRequest.forAsset()
        .addResource(with: isPhoto ? .photo : .video, fileURL: file, options: options)
    }
  }

  private static func saveToFiles(_ file: URL, folder: String) throws {
    let fm = FileManager.default
    let dir = filesDirectory(for: folder)
    try fm.createDirectory(at: dir, withIntermediateDirectories: true)
    // 同名があっても消さず、「名前 2.MP4」のように別名で置く。
    let base = file.deletingPathExtension().lastPathComponent
    let ext = file.pathExtension
    var dest = dir.appendingPathComponent(file.lastPathComponent)
    var n = 2
    while fm.fileExists(atPath: dest.path) {
      dest = dir.appendingPathComponent("\(base) \(n)").appendingPathExtension(ext)
      n += 1
    }
    try fm.moveItem(at: file, to: dest)
  }
}
