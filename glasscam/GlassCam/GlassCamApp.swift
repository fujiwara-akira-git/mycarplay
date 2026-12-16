import MWDATCore
import SwiftUI

@main
struct GlassCamApp: App {
  init() {
    // SDK の初期化はアプリ起動時に 1 回だけ。
    do {
      try Wearables.configure()
    } catch {
      NSLog("[GlassCam] Wearables.configure failed: \(error)")
    }
  }

  var body: some Scene {
    WindowGroup {
      ContentView()
        // 登録・権限の承認後、Meta AI アプリはこの URL でアプリに戻ってくる。
        .onOpenURL { url in
          guard
            let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems,
            items.contains(where: { $0.name == "metaWearablesAction" })
          else { return }
          Task {
            do {
              _ = try await Wearables.shared.handleUrl(url)
            } catch {
              NSLog("[GlassCam] handleUrl failed: \(error)")
            }
          }
        }
    }
  }
}
