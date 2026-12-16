import MWDATCamera
import MWDATCore
import Observation
import SwiftUI

/// 登録 → カメラ権限 → セッション開始 → カメラ追加 → 映像受信 を 1 か所にまとめたモデル。
@Observable
@MainActor
final class GlassCamModel {
  var registration: RegistrationState = Wearables.shared.registrationState
  var frame: UIImage?
  var status = "待機中"
  var isRunning = false

  // 解像度とフレームレート。high は 720x1280、medium は 504x896、low は 360x640。
  var resolution: StreamingResolution = .medium
  var frameRate: UInt = 24

  @ObservationIgnored private let wearables = Wearables.shared
  @ObservationIgnored private var session: DeviceSession?
  @ObservationIgnored private var camera: MWDATCamera.Camera?
  @ObservationIgnored private let sessionTokens = ListenerTokenBag()
  @ObservationIgnored private let streamTokens = ListenerTokenBag()

  init() {
    let stream = wearables.registrationStateStream()
    Task { [weak self] in
      for await state in stream {
        self?.registration = state
      }
    }
  }

  // MARK: - 登録

  func register() async {
    do {
      try await wearables.startRegistration()  // Meta AI アプリに切り替わる
    } catch {
      status = "登録に失敗: \(error)"
    }
  }

  func unregister() async {
    stop()
    do {
      try await wearables.startUnregistration()
    } catch {
      status = "登録解除に失敗: \(error)"
    }
  }

  // MARK: - 映像

  func start() async {
    guard !isRunning else { return }
    isRunning = true
    do {
      // 1. カメラ権限。未許可なら Meta AI アプリで許可してもらう。
      if try await wearables.checkPermissionStatus(.camera) != .granted {
        status = "Meta AI アプリでカメラを許可してください"
        guard try await wearables.requestPermission(.camera) == .granted else {
          status = "カメラ権限がありません"
          isRunning = false
          return
        }
      }

      // 2. デバイスセッションを作って started まで待つ。
      let newSession = try wearables.createSession(
        deviceSelector: AutoDeviceSelector(wearables: wearables))
      session = newSession
      newSession.errorPublisher.listen { [weak self] error in
        Task { @MainActor in self?.status = "セッションエラー: \(error)" }
      }.store(in: sessionTokens)

      let states = newSession.stateStream()
      status = "グラスに接続中…"
      try newSession.start()
      var started = false
      for await state in states {
        if state == .started { started = true; break }
        if state == .stopped { break }
      }
      guard started else {
        status = "セッションを開始できませんでした"
        cleanup()
        return
      }

      // 3. カメラを追加してストリーム開始。
      let config = StreamConfiguration(videoCodec: .raw, resolution: resolution, frameRate: frameRate)
      guard let newCamera = try newSession.addCamera(config: config) else {
        status = "カメラを作れませんでした"
        cleanup()
        return
      }
      camera = newCamera
      observe(newCamera.stream)
      newCamera.stream.start()
    } catch {
      status = "エラー: \(error)"
      cleanup()
    }
  }

  func stop() {
    camera?.stop()
    session?.stop()
    cleanup()
    status = "停止しました"
  }

  /// ストリーム中に静止画を撮る(JPEG)。結果は photoDataPublisher で届く。
  func capturePhoto() {
    guard let camera, camera.stream.capturePhoto(format: .jpeg) else {
      status = "写真を撮れませんでした"
      return
    }
  }

  var lastPhoto: CapturedPhoto?

  private func observe(_ stream: MWDATCamera.Stream) {
    stream.videoFramePublisher.listen { [weak self] frame in
      let image = frame.makeUIImage()
      Task { @MainActor in self?.frame = image }
    }.store(in: streamTokens)

    stream.statePublisher.listen { [weak self] state in
      Task { @MainActor in self?.status = "ストリーム: \(state)" }
    }.store(in: streamTokens)

    stream.errorPublisher.listen { [weak self] error in
      Task { @MainActor in self?.status = "ストリームエラー: \(error.localizedDescription)" }
    }.store(in: streamTokens)

    stream.photoDataPublisher.listen { [weak self] photo in
      let image = UIImage(data: photo.data)
      Task { @MainActor in self?.lastPhoto = image.map(CapturedPhoto.init) }
    }.store(in: streamTokens)
  }

  private func cleanup() {
    streamTokens.clear()
    sessionTokens.clear()
    camera = nil
    session = nil
    frame = nil
    isRunning = false
  }
}

/// 撮った写真をシートで表示するための入れ物。
struct CapturedPhoto: Identifiable {
  let id = UUID()
  let image: UIImage
}
