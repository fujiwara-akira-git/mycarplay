import DashcamKit
import SwiftUI

struct ContentView: View {
  @State private var model = TransferModel()
  @State private var showSettings = false

  var body: some View {
    NavigationStack {
      Group {
        if model.client == nil {
          ConnectView(model: model)
        } else {
          FileListView(model: model)
        }
      }
      .navigationTitle("ドラレコ転送")
      .navigationBarTitleDisplayMode(.inline)
      .toolbar {
        ToolbarItem(placement: .topBarTrailing) {
          Button("設定", systemImage: "gearshape") { showSettings = true }
        }
      }
      .sheet(isPresented: $showSettings) {
        SettingsView(model: model)
      }
    }
  }
}

// MARK: - 接続前

private struct ConnectView: View {
  let model: TransferModel

  var body: some View {
    VStack(spacing: 24) {
      Image(systemName: "car.rear.and.tire.marks")
        .font(.system(size: 64))
        .foregroundStyle(.secondary)
      VStack(alignment: .leading, spacing: 8) {
        Text("1. ER20 の Wi-Fi をオンにする")
        Text("2. iPhone の設定 > Wi-Fi で ER20 につなぐ")
        Text("3. 下のボタンを押す")
      }
      .font(.callout)
      Button {
        Task { await model.connect() }
      } label: {
        if model.isConnecting {
          ProgressView().frame(maxWidth: .infinity)
        } else {
          Text("ドラレコに接続").frame(maxWidth: .infinity)
        }
      }
      .buttonStyle(.borderedProminent)
      .controlSize(.large)
      .disabled(model.isConnecting)
      if !model.message.isEmpty {
        Text(model.message)
          .font(.footnote)
          .foregroundStyle(.secondary)
          .multilineTextAlignment(.center)
      }
    }
    .padding(32)
  }
}

// MARK: - 一覧

private struct FileListView: View {
  @Bindable var model: TransferModel

  var body: some View {
    VStack(spacing: 0) {
      Picker("種類", selection: $model.category) {
        ForEach(FileCategory.allCases) { Text($0.label).tag($0) }
      }
      .pickerStyle(.segmented)
      .padding(.horizontal)
      .padding(.vertical, 8)
      .disabled(model.isTransferring)

      List(model.files) { file in
        FileRow(
          file: file,
          isSelected: model.selection.contains(file.id),
          isTransferred: model.isTransferred(file)
        )
        .contentShape(Rectangle())
        .onTapGesture {
          if !model.isTransferring { model.toggle(file) }
        }
      }
      .listStyle(.plain)
      .overlay {
        if model.isLoading {
          ProgressView()
        } else if model.files.isEmpty {
          ContentUnavailableView("ファイルがありません", systemImage: "film")
        }
      }
      .refreshable { await model.reload() }  // 転送中は reload 側で何もしない
    }
    .onChange(of: model.category) {
      model.selection = []
      Task { await model.reload() }
    }
    .toolbar {
      ToolbarItem(placement: .topBarLeading) {
        Menu("選択", systemImage: "checklist") {
          Button("すべて選択") { model.selectAll() }
          Button("未転送をすべて選択") { model.selectNotTransferred() }
          Button("選択を解除") { model.selectNone() }
        }
        .disabled(model.isTransferring)
      }
    }
    .safeAreaInset(edge: .bottom) {
      TransferBar(model: model)
    }
  }
}

private struct FileRow: View {
  let file: DashcamFile
  let isSelected: Bool
  let isTransferred: Bool

  var body: some View {
    HStack(spacing: 12) {
      Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
        .font(.title3)
        .foregroundStyle(isSelected ? Color.accentColor : .secondary)
      VStack(alignment: .leading, spacing: 2) {
        Text(file.time ?? file.name)
          .font(.body.monospacedDigit())
        HStack(spacing: 8) {
          if file.time != nil { Text(file.name) }
          if let size = file.size {
            Text(ByteCountFormatter.string(fromByteCount: size, countStyle: .file))
          }
        }
        .font(.caption)
        .foregroundStyle(.secondary)
      }
      Spacer()
      if isTransferred {
        Label("転送済み", systemImage: "iphone")
          .labelStyle(.iconOnly)
          .foregroundStyle(.green)
      }
      Image(systemName: file.isPhoto ? "photo" : "video")
        .foregroundStyle(.secondary)
    }
  }
}

// MARK: - 下の転送バー

private struct TransferBar: View {
  let model: TransferModel

  var body: some View {
    VStack(spacing: 8) {
      if model.isTransferring {
        VStack(alignment: .leading, spacing: 4) {
          Text("\(model.doneCount + 1) / \(model.totalCount)  \(model.currentName)")
            .font(.footnote.monospacedDigit())
            .lineLimit(1)
          if model.currentExpected > 0 {
            ProgressView(
              value: Double(model.currentReceived), total: Double(model.currentExpected))
          } else {
            ProgressView()
          }
          Text(
            "\(ByteCountFormatter.string(fromByteCount: model.currentReceived, countStyle: .file)) / "
              + ByteCountFormatter.string(fromByteCount: model.currentExpected, countStyle: .file)
          )
          .font(.caption2.monospacedDigit())
          .foregroundStyle(.secondary)
        }
        Button("中止", role: .destructive) { model.cancelTransfer() }
          .buttonStyle(.bordered)
      } else {
        if !model.message.isEmpty {
          Text(model.message)
            .font(.footnote)
            .foregroundStyle(.secondary)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        Button {
          model.startTransfer()
        } label: {
          Text(buttonTitle).frame(maxWidth: .infinity)
        }
        .buttonStyle(.borderedProminent)
        .controlSize(.large)
        .disabled(model.selection.isEmpty)
      }
    }
    .padding()
    .background(.bar)
  }

  private var buttonTitle: String {
    let n = model.selection.count
    guard n > 0 else { return "転送するファイルを選んでください" }
    let size = ByteCountFormatter.string(fromByteCount: model.selectedBytes, countStyle: .file)
    return "\(n) 件(\(size))を\(model.destination.label)へ"
  }
}

// MARK: - 設定

private struct SettingsView: View {
  @Bindable var model: TransferModel
  @Environment(\.dismiss) private var dismiss

  var body: some View {
    NavigationStack {
      Form {
        Section {
          Picker("保存先", selection: $model.destination) {
            ForEach(SaveDestination.allCases) { Text($0.label).tag($0) }
          }
        } footer: {
          Text("写真アプリが受け付けない形式のファイルは、ファイルアプリの「このiPhone内 > ドラレコ転送」に保存します。")
        }

        Section {
          TextField("自動(192.72.1.1 など)", text: $model.customHost)
            .keyboardType(.URL)
            .textInputAutocapitalization(.never)
            .autocorrectionDisabled()
        } header: {
          Text("接続先")
        } footer: {
          Text("空なら自動で探します。Mac の模擬サーバーで試すときは 127.0.0.1:8080。")
        }

        if let client = model.client {
          Section("接続中のドラレコ") {
            LabeledContent("IP", value: client.host)
            LabeledContent("方式", value: client.kind.label)
            LabeledContent("ファームウェア", value: model.firmware ?? "不明")
            Button("切断", role: .destructive) {
              model.disconnect()
              dismiss()
            }
            .disabled(model.isTransferring)
          }
        }

        Section {
          Button("転送済みの印を消す", role: .destructive) { model.forgetTransferred() }
        }
      }
      .navigationTitle("設定")
      .navigationBarTitleDisplayMode(.inline)
      .toolbar {
        ToolbarItem(placement: .confirmationAction) {
          Button("閉じる") { dismiss() }
        }
      }
    }
  }
}
