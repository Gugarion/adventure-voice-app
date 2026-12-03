import SwiftUI

/// Settings > Storage: the picture model, with its size, and a way to delete it.
struct PictureModelStorageRow: View {
    @ObservedObject private var model = PictureModel.shared
    @State private var size: Int64?
    @State private var confirm = false

    var body: some View {
        Group {
            if model.downloaded {
                LabeledContent("FLUX.2 klein", value: size.map(ModelStorage.label) ?? "...")
                Button("Delete picture model", role: .destructive) { confirm = true }
                    .confirmationDialog("Delete the picture model?", isPresented: $confirm, titleVisibility: .visible) {
                        Button("Delete", role: .destructive) { model.delete(); size = nil }
                    } message: {
                        Text("Pictures on this iPhone stop until it's downloaded again (\(PictureModel.downloadLabel)).")
                    }
            } else {
                Text("Not downloaded.").foregroundStyle(.secondary)
            }
        }
        .task {
            model.refresh()
            guard let folder = PictureModel.folder else { return }
            size = await Task.detached { ModelStorage.size(of: folder) }.value
        }
    }
}

/// Settings > Pictures when the iPhone paints: download the picture model once, see its progress, or delete it.
struct PictureModelRow: View {
    @ObservedObject private var model = PictureModel.shared
    @State private var askMobile = false
    @AppStorage(PhonePainter.touchUpKey) private var touchUpFaces = true

    var body: some View {
        Group {
            if let p = model.progress {
                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Text("Downloading the picture model")
                        Spacer()
                        Button("Stop") { model.cancelDownload() }.buttonStyle(.bordered)
                    }
                    ProgressView(value: p)
                    Text("\(Int(p * 100))% of \(PictureModel.downloadLabel). The story carries on meanwhile.")
                        .font(.caption).foregroundStyle(.secondary)
                }
            } else if model.downloaded {
                LabeledContent("Picture model", value: "Downloaded")
                VStack(alignment: .leading, spacing: 4) {
                    Toggle("Touch up faces", isOn: $touchUpFaces)
                    Text("Paints each small face in a picture or character sheet again, larger, so eyes come out right. Adds about half a minute per face (two at most).")
                        .font(.caption).foregroundStyle(.secondary)
                }
                ReactionFaceToggles()
            } else {
                Button("Download picture model (\(PictureModel.downloadLabel))", systemImage: "arrow.down.circle") {
                    if DataSaver.mayDownloadBig { model.download() } else { askMobile = true }
                }
                .confirmationDialog("Download \(PictureModel.downloadLabel) on mobile data?", isPresented: $askMobile, titleVisibility: .visible) {
                    Button("Download now") { model.download(overMobile: true) }
                    Button("Wait for Wi-Fi", role: .cancel) {}
                } message: {
                    Text("This iPhone isn't on Wi-Fi. It may use a lot of your data plan.")
                }
                Text("Use Wi-Fi. It's downloaded once and stays on this iPhone.").font(.caption).foregroundStyle(.secondary)
            }
            if let problem = model.problem {
                Text(problem).font(.caption).foregroundStyle(.red)
            }
        }
        .onAppear { model.refresh() }
    }
}
