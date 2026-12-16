import MWDATCamera
import MWDATCore
import SwiftUI

struct ContentView: View {
  @State private var model = GlassCamModel()
  @State private var mockEnabled = false

  var body: some View {
    VStack(spacing: 12) {
      preview
      Text(model.status)
        .font(.footnote)
        .foregroundStyle(.secondary)
        .multilineTextAlignment(.center)

      if model.registration == .registered {
        settings
        HStack(spacing: 12) {
          if model.isRunning {
            Button("停止", role: .destructive) { model.stop() }
            Button("写真") { model.capturePhoto() }
          } else {
            Button("映像を開始") { Task { await model.start() } }
          }
        }
        .buttonStyle(.borderedProminent)
        Button("登録を解除") { Task { await model.unregister() } }
          .font(.footnote)
      } else {
        Button("Meta AI アプリで登録") { Task { await model.register() } }
          .buttonStyle(.borderedProminent)
          .disabled(model.registration == .registering)
      }

      #if DEBUG
      Toggle("モック(グラスなし)", isOn: $mockEnabled)
        .font(.footnote)
        .disabled(model.isRunning)
        .onChange(of: mockEnabled) { _, on in
          do {
            if on { try MockGlassesSupport.enable() } else { MockGlassesSupport.disable() }
          } catch {
            model.status = "モックを有効にできません: \(error)"
            mockEnabled = false
          }
        }
      #endif
    }
    .padding()
    .sheet(item: $model.lastPhoto) { item in
      Image(uiImage: item.image).resizable().scaledToFit().padding()
    }
  }

  private var preview: some View {
    ZStack {
      Rectangle().fill(.black)
      if let image = model.frame {
        Image(uiImage: image).resizable().scaledToFit()
      } else {
        Text("映像なし").foregroundStyle(.white.opacity(0.6))
      }
    }
    .aspectRatio(9.0 / 16.0, contentMode: .fit)
    .clipShape(RoundedRectangle(cornerRadius: 12))
  }

  private var settings: some View {
    HStack {
      Picker("解像度", selection: $model.resolution) {
        Text("低 360p").tag(StreamingResolution.low)
        Text("中 504p").tag(StreamingResolution.medium)
        Text("高 720p").tag(StreamingResolution.high)
      }
      Picker("fps", selection: $model.frameRate) {
        ForEach([UInt(2), 7, 15, 24, 30], id: \.self) { Text("\($0) fps").tag($0) }
      }
    }
    .pickerStyle(.menu)
    .disabled(model.isRunning)
  }
}
