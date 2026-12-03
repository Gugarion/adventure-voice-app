import SwiftUI

/// Settings > Pictures when the iPhone paints: download the picture model once, see its progress, or delete it.
struct PictureModelRow: View {
    @ObservedObject private var model = PictureModel.shared
    @AppStorage(PhonePainter.touchUpKey) private var touchUpFaces = true

    var body: some View {
        Group {
            if let p = model.progress {
                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Text("Downloading the picture model")
                        Spacer()
                        Button("Stop") { model.cancelDownload() }.font(.caption)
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
                Button("Delete picture model", role: .destructive) { model.delete() }
            } else {
                Button("Download picture model (\(PictureModel.downloadLabel))", systemImage: "arrow.down.circle") { model.download() }
                Text("Use Wi-Fi. It's downloaded once and stays on this iPhone.").font(.caption).foregroundStyle(.secondary)
            }
            if let problem = model.problem {
                Text(problem).font(.caption).foregroundStyle(.red)
            }
        }
        .onAppear { model.refresh() }
    }
}
