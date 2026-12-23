import SwiftUI

/// A place's views on its name page (picture-foundation record §9): up to three spots the place is seen from, which
/// the DM names for a wide shot. A painted one waits as a draft until the host keeps it.
struct PlaceViewsSection: View {
    @ObservedObject var session: GameSession
    let key: String

    var body: some View {
        if let e = session.visualGuide.entry(key), e.kind == "place" {
            let url = { (p: Plate) in StoryStore.shared.imageURL(p.file, story: session.story) }
            let views = PlateRules.views(of: e)
            let drafts = PlateRules.viewDrafts(of: e)
            let painting = session.artJobs.contains { $0.key == key && $0.plate == .view }
            let canPaint = session.canAddView(key)
            if !views.isEmpty || !drafts.isEmpty || painting || canPaint {
                PlaceViewsList(place: e.name, views: views.map { ($0, url($0)) }, drafts: drafts.map { ($0, url($0)) },
                               painting: painting, canPaint: canPaint,
                               paint: { session.paintView(key, label: $0) },
                               keep: { session.keepView($0, on: key) },
                               remove: { session.removeView($0, on: key) },
                               rename: { session.renameView($0, on: key, label: $1) })
            }
        }
    }
}

/// The views section itself, from plain values, so the layout gallery can show it too.
struct PlaceViewsList: View {
    let place: String
    let views: [(plate: Plate, url: URL)]
    let drafts: [(plate: Plate, url: URL)]
    let painting: Bool
    let canPaint: Bool
    let paint: (String) -> Void
    let keep: (String) -> Void
    let remove: (String) -> Void
    let rename: (String, String) -> Void
    @Environment(\.windows) private var windows

    var body: some View {
        Section {
            ForEach(drafts, id: \.plate.id) { d in
                VStack(alignment: .leading, spacing: 6) {
                    picture(d.url, d.plate)
                    Text("New view: \(d.plate.label ?? "")").font(.headline).oneLine()
                    ButtonRow {
                        Button("Keep", systemImage: "checkmark") { keep(d.plate.id) }.pill(prominent: true)
                        Button("Drop", systemImage: "xmark") { remove(d.plate.id) }.pill()
                    }
                }
                .fullSeparator()
            }
            ForEach(views, id: \.plate.id) { v in
                VStack(alignment: .leading, spacing: 6) {
                    picture(v.url, v.plate)
                    Text(v.plate.label ?? "").font(.headline).oneLine()
                }
                .fullSeparator()
                .rowActions(v.plate.label ?? "this view", [
                    RowAction(title: "Rename", systemImage: "pencil") {
                        windows.show {
                            ViewNameWindow(title: "Rename view", button: "Rename", start: v.plate.label ?? "") { rename(v.plate.id, $0) }
                        }
                    },
                    .remove(ask: "Remove this view?", message: "The DM can't pick it for a wide shot any more.") { remove(v.plate.id) },
                ])
            }
            if painting {
                Label { Text("Painting a view...") } icon: { ProgressView().controlSize(.small) }
            }
            if canPaint {
                Button("Paint a view...", systemImage: "binoculars") {
                    windows.show { ViewNameWindow(title: "Paint a view", button: "Paint", start: "") { paint($0) } }
                }
            }
        } header: {
            Text("Views")
        } footer: {
            Text("Up to \(PlateRules.maxViews) spots this place is seen from. The DM picks one for a wide shot here, so the place looks the same every time. A wide picture of it in the story can be kept as a view too.")
        }
    }

    private func picture(_ url: URL, _ p: Plate) -> some View {
        StoredImage(url: url, fit: true, viewable: true, description: "\(place), \(p.label ?? "view")")
            .frame(maxWidth: .infinity).frame(height: 180)
    }
}

/// Asks where a view is seen from: "the north hill", "the harbour wall", "inside the great hall".
struct ViewNameWindow: View {
    let title: String
    let button: String
    let start: String
    let done: (String) -> Void
    @State private var text = ""
    @Environment(\.dismiss) private var dismiss

    private var ready: Bool { !PlateRules.viewLabel(text).isEmpty }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Such as: the north hill", text: $text)
                } footer: {
                    Text("Where the picture is seen from. The DM uses this name to pick it.")
                }
            }
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button(button) { done(text); dismiss() }.disabled(!ready)
                }
            }
        }
        .onAppear { if text.isEmpty { text = start } }
    }
}
