import Foundation

/// 1 ファイルを進み具合つきでダウンロードする。中断(Task のキャンセル)にも対応。
///
/// ドラレコの HTTP サーバーは非力なので、同時に 1 本だけ流す前提。
/// 1 つのインスタンスで同時に 2 本は流せない(重ねて呼ぶとエラー)。
public final class FileDownloader: NSObject, URLSessionDownloadDelegate, @unchecked Sendable {
  public typealias Progress = @Sendable (_ received: Int64, _ expected: Int64) -> Void

  private let lock = NSLock()
  private var continuation: CheckedContinuation<URL, Error>?
  private var task: URLSessionDownloadTask?
  private var destination: URL?
  private var onProgress: Progress?
  private var cancelled = false

  public override init() {}

  /// url を destination に保存する。destination に同名があれば置き換える。
  public func download(from url: URL, to destination: URL, progress: Progress? = nil) async throws
    -> URL
  {
    let config = URLSessionConfiguration.dashcam(
      requestTimeout: 30, resourceTimeout: 60 * 60)
    let session = URLSession(configuration: config, delegate: self, delegateQueue: nil)
    defer { session.finishTasksAndInvalidate() }

    return try await withTaskCancellationHandler {
      try await withCheckedThrowingContinuation { (cont: CheckedContinuation<URL, Error>) in
        let task = session.downloadTask(with: url)
        let state: (busy: Bool, cancelled: Bool) = self.lock.withLock {
          if self.continuation != nil { return (true, false) }
          self.continuation = cont
          self.task = task
          self.destination = destination
          self.onProgress = progress
          return (false, self.cancelled)
        }
        if state.busy {
          cont.resume(throwing: DashcamError.busy)
        } else if state.cancelled {
          // キャンセルが task を作る前に届いていた場合
          self.finish(.failure(CancellationError()))
        } else {
          task.resume()
        }
      }
    } onCancel: {
      let task = self.lock.withLock {
        self.cancelled = true
        return self.task
      }
      task?.cancel()
    }
  }

  private func finish(_ result: Result<URL, Error>) {
    let cont = lock.withLock {
      let c = continuation
      continuation = nil
      return c
    }
    cont?.resume(with: result)
  }

  // MARK: - URLSessionDownloadDelegate

  /// リダイレクトには従わない(ドラレコ以外の宛先に要求を送らないため)。
  public func urlSession(
    _ session: URLSession, task: URLSessionTask,
    willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest
  ) async -> URLRequest? {
    nil
  }

  public func urlSession(
    _ session: URLSession, downloadTask: URLSessionDownloadTask, didWriteData bytesWritten: Int64,
    totalBytesWritten: Int64, totalBytesExpectedToWrite: Int64
  ) {
    let p = lock.withLock { onProgress }
    p?(totalBytesWritten, totalBytesExpectedToWrite)
  }

  public func urlSession(
    _ session: URLSession, downloadTask: URLSessionDownloadTask,
    didFinishDownloadingTo location: URL
  ) {
    // location はこのメソッドを抜けると消えるので、ここで移す。
    if let code = (downloadTask.response as? HTTPURLResponse)?.statusCode, code != 200 {
      finish(.failure(DashcamError.http(code)))
      return
    }
    guard let dest = lock.withLock({ destination }) else { return }
    do {
      let fm = FileManager.default
      try fm.createDirectory(
        at: dest.deletingLastPathComponent(), withIntermediateDirectories: true)
      if fm.fileExists(atPath: dest.path) { try fm.removeItem(at: dest) }
      try fm.moveItem(at: location, to: dest)
      finish(.success(dest))
    } catch {
      finish(.failure(error))
    }
  }

  public func urlSession(
    _ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?
  ) {
    // 成功時は didFinishDownloadingTo で終わっているので、ここは失敗だけ。
    if let error { finish(.failure(error)) }
  }
}
