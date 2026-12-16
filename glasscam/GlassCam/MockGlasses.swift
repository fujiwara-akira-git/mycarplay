#if DEBUG
import MWDATMockDevice

/// グラスなしで動作確認するためのモック。iPhone の背面カメラをグラスの映像として流す。
/// 有効にすると「登録済み・カメラ許可済み」の状態から始まる。シミュレーターにはカメラがないので実機で使う。
enum MockGlassesSupport {
  static func enable() throws {
    let kit = MockDeviceKit.shared
    kit.enable()
    let glasses = try kit.pairGlasses(model: .rayBanMeta)
    glasses.powerOn()
    glasses.unfold()
    glasses.don()
    glasses.services.camera.setCameraFeed(cameraFacing: .back)
  }

  static func disable() {
    MockDeviceKit.shared.disable()
  }

  static var isEnabled: Bool { MockDeviceKit.shared.isEnabled }
}
#endif
