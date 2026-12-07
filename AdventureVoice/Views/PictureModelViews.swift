import SwiftUI

/// Settings > Storage: the picture model, with its size, and a way to delete it.
struct PictureModelStorageRow: View {
    @ObservedObject private var model = PictureModel.shared
    @State private var size: Int64?
    @Environment(\.windows) private var windows

    var body: some View {
        Group {
            if model.downloaded {
                LabeledContent("FLUX.2 klein", value: size.map(ModelStorage.label) ?? "...")
                Button("Delete picture model", role: .destructive) {
                    windows.ask(Question(title: "Delete the picture model?",
                                         message: "Pictures on this iPhone stop until it's downloaded again (\(PictureModel.downloadLabel)).",
                                         choices: [.init(title: "Delete", role: .destructive) { model.delete(); size = nil }, .cancel()]))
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
    @Environment(\.windows) private var windows
    @AppStorage(PhonePainter.touchUpKey) private var touchUpFaces = true
    @AppStorage(PhonePainter.smallerKey) private var smaller = false

    var body: some View {
        Group {
            if let p = model.progress {
                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Text("Downloading the picture model")
                        Spacer()
                        Button("Stop") { model.cancelDownload() }.pill()
                    }
                    ProgressView(value: p)
                    Text("\(Int(p * 100))% of \(PictureModel.downloadLabel). The story carries on meanwhile.")
                        .font(.caption).foregroundStyle(.secondary)
                }
            } else if model.downloaded {
                LabeledContent("Picture model", value: "Downloaded")
                VStack(alignment: .leading, spacing: 4) {
                    Toggle("Touch up faces", isOn: $touchUpFaces)
                    Text("Paints each small face in a picture or character sheet again, larger, so eyes come out right. Adds about half a minute per face (two in a scene, three on a character sheet).")
                        .font(.caption).foregroundStyle(.secondary)
                }
                smallerToggle
            } else {
                Button("Download picture model (\(PictureModel.downloadLabel))", systemImage: "arrow.down.circle") {
                    if DataSaver.mayDownloadBig { model.download() } else {
                        windows.ask(Question(title: "Download \(PictureModel.downloadLabel) on mobile data?",
                                             message: "This iPhone isn't on Wi-Fi. It may use a lot of your data plan.",
                                             choices: [.init(title: "Download now") { model.download(overMobile: true) },
                                                       .cancel("Wait for Wi-Fi")]))
                    }
                }
                Text("Use Wi-Fi. It's downloaded once and stays on this iPhone.").font(.caption).foregroundStyle(.secondary)
            }
            if let problem = model.problem {
                Text(problem).font(.caption).foregroundStyle(.theme(.alert))
            }
        }
        .onAppear { model.refresh() }
    }

    /// Lower quality only when the player chooses it, after being told what it costs.
    private var smallerToggle: some View {
        VStack(alignment: .leading, spacing: 4) {
            Toggle("Smaller pictures", isOn: Binding(get: { smaller }, set: { on in if on { askSmaller() } else { smaller = false } }))
            if PhonePainter.keepsGettingInterrupted && !smaller {
                Text("Pictures stopped partway twice because the app was closed while painting. If it keeps happening, smaller pictures need less memory.")
                    .font(.caption).foregroundStyle(.theme(.alert))
            }
            Text(smaller ? "Pictures are painted smaller and less detailed, without the face touch-up. Turn this off for full quality."
                         : "Off: every picture is painted at full quality.")
                .font(.caption).foregroundStyle(.secondary)
        }
    }

    private func askSmaller() {
        windows.ask(Question(title: "Paint lower-quality pictures?",
                             message: "Pictures and character sheets will be smaller and less detailed, figures may look squat, and faces won't be touched up. Only worth it if pictures keep stopping for lack of memory.",
                             choices: [.init(title: "Use smaller pictures") { smaller = true }, .cancel("Keep full quality")]))
    }
}
