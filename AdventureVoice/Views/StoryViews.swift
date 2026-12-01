import SwiftUI

/// The bible with the DM Vault cut out. The full bible is never shown anywhere in the app.
struct StoryNotesView: View {
    let story: StoryMeta
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                Text(StoryStore.playerView(of: StoryStore.shared.bible(for: story)))
                    .font(.callout)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding()
            }
            .navigationTitle("Story notes")
            .toolbar { Button("Done") { dismiss() } }
        }
    }
}

/// The universe bible with its Universe Vault cut out.
struct UniverseNotesView: View {
    let universe: UniverseMeta
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                let text = StoryStore.playerView(of: StoryStore.shared.universeBible(universe))
                Text(text.isEmpty ? "The DM writes this universe's notes during the first story's session zero." : text)
                    .font(.callout)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding()
            }
            .navigationTitle(universe.name)
            .toolbar { Button("Done") { dismiss() } }
        }
    }
}

/// Fixed looks for characters, places and vehicles. The player can edit a look or pin a reference picture.
struct VisualGuideView: View {
    @ObservedObject var session: GameSession
    @Environment(\.dismiss) private var dismiss
    @State private var editing: VisualEntry?

    var body: some View {
        NavigationStack {
            List {
                Section("Art style") {
                    Text(session.visualGuide.style.isEmpty ? "The DM sets this when the story starts." : session.visualGuide.style)
                }
                ForEach(["character", "place", "vehicle", "object"], id: \.self) { kind in
                    let items = session.visualGuide.entries.filter { $0.kind == kind }
                    if !items.isEmpty {
                        Section(kind.capitalized + "s") {
                            ForEach(items) { e in
                                Button { editing = e } label: {
                                    HStack(alignment: .top) {
                                        if let ref = e.referenceImage {
                                            StoredImage(url: StoryStore.shared.imageURL(ref, story: session.story))
                                                .frame(width: 56, height: 56)
                                        }
                                        VStack(alignment: .leading) {
                                            Text(e.name).font(.headline)
                                            Text(e.look).font(.caption).foregroundStyle(.secondary)
                                            if session.paintingSheets.contains(e.key) {
                                                Label("Painting a reference sheet...", systemImage: "paintbrush")
                                                    .font(.caption2).foregroundStyle(.secondary)
                                            }
                                        }
                                    }
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                }
            }
            .navigationTitle("Looks")
            .toolbar { Button("Done") { dismiss() } }
            .sheet(item: $editing) { e in LookEditor(session: session, entry: e) }
        }
    }
}

private struct LookEditor: View {
    @ObservedObject var session: GameSession
    let entry: VisualEntry
    @State private var look = ""
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                Section("Fixed look") {
                    TextField("Look", text: $look, axis: .vertical).lineLimit(3...8)
                }
                let current = session.visualGuide.entry(entry.key)
                if entry.kind == "character" {
                    Section {
                        if let photo = current?.photo {
                            StoredImage(url: StoryStore.shared.imageURL(photo, story: session.story), fit: true, viewable: true)
                                .frame(maxWidth: .infinity).frame(height: 180)
                        }
                        CharacterPhotoButtons(hasPhoto: current?.photo != nil) { jpeg in
                            session.updateLook(key: entry.key, look: look)
                            session.setPhoto(jpeg, forEntry: entry.key)
                        }
                        if current?.photo != nil {
                            if session.canMakeSheets, !session.paintingSheets.contains(entry.key) {
                                Button("Redraw from the photo", systemImage: "paintbrush") {
                                    session.updateLook(key: entry.key, look: look)
                                    session.redrawFromPhoto(entry.key)
                                }
                            }
                            Button("Remove photo", systemImage: "trash", role: .destructive) { session.removePhoto(key: entry.key) }
                        }
                    } header: {
                        Text("Drawn from a photo")
                    } footer: {
                        Text(session.canMakeSheets
                             ? "Your PC draws \(entry.name) to look like the person in the photo, and the look above is rewritten to match. The photo stays on this phone."
                             : "Drawing from a photo needs your PC (ComfyUI with Qwen Edit). Until then the look above is rewritten to match the photo, and pictures follow it. The photo stays on this phone.")
                    }
                }
                if session.canMakeSheets || current?.referenceImage != nil {
                    Section {
                        if let ref = current?.referenceImage {
                            StoredImage(url: StoryStore.shared.imageURL(ref, story: session.story), fit: true, viewable: true)
                                .frame(maxWidth: .infinity).frame(height: 220)
                        }
                        if session.paintingSheets.contains(entry.key) {
                            HStack { ProgressView().controlSize(.small); Text("Your PC is painting the sheet...").font(.caption) }
                        } else if session.canMakeSheets {
                            Button(current?.sheet == true ? "Re-roll the reference sheet" : "Draw a reference sheet",
                                   systemImage: "paintbrush") {
                                session.updateLook(key: entry.key, look: look)
                                session.makeSheet(for: entry.key)
                            }
                        }
                    } header: {
                        Text(current?.sheet == true ? "Reference sheet" : "Reference")
                    } footer: {
                        Text(session.canMakeSheets
                             ? "Scenes are painted from this picture, so \(entry.name) looks the same every time. To replace it, re-roll, or tap a picture below."
                             : "Scenes are drawn to match this picture.")
                    }
                }
                Section("Use a scene as the reference") {
                    let pics = session.illustrations.filter { $0.cast.contains(entry.key) || $0.place == entry.key }
                    if pics.isEmpty { Text("Pictures with \(entry.name) in them will show up here.").font(.caption) }
                    ScrollView(.horizontal) {
                        HStack {
                            ForEach(pics) { p in
                                StoredImage(url: session.imageURL(p))
                                    .frame(width: 110, height: 110)
                                    .overlay(alignment: .topTrailing) {
                                        if session.visualGuide.entry(entry.key)?.referenceImage == p.file {
                                            Image(systemName: "checkmark.circle.fill").foregroundStyle(.orange).padding(4)
                                        }
                                    }
                                    .onTapGesture { session.useAsReference(p, for: entry.key) }
                            }
                        }
                    }
                }
            }
            .navigationTitle(entry.name)
            .onAppear { look = entry.look }
            .onChange(of: session.visualGuide.entry(entry.key)?.look) { _, new in if let new { look = new } }   // rewritten from a photo
            .toolbar {
                Button("Save") { session.updateLook(key: entry.key, look: look); dismiss() }
            }
        }
    }
}

/// A timeline of the chosen picture for each scene, chapter by chapter.
struct MemoriesView: View {
    @ObservedObject var session: GameSession
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        let chosen = session.illustrations.filter(\.chosen).sorted { ($0.chapter, $0.turn) < ($1.chapter, $1.turn) }
        let chapters = Array(Set(chosen.map(\.chapter))).sorted()
        NavigationStack {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 20) {
                    if chosen.isEmpty { Text("Illustrated scenes will collect here as you play.").foregroundStyle(.secondary) }
                    ForEach(chapters, id: \.self) { ch in
                        Text("Chapter \(ch)").font(.title2.bold())
                        ForEach(chosen.filter { $0.chapter == ch }) { p in
                            VStack(alignment: .leading, spacing: 6) {
                                StoredImage(url: session.imageURL(p), fit: true, viewable: true).frame(height: 260)
                                Text(p.scene).font(.callout)
                                Text(p.created, style: .date).font(.caption2).foregroundStyle(.secondary)
                            }
                        }
                    }
                }
                .padding()
            }
            .navigationTitle("Pictures")
            .toolbar { Button("Done") { dismiss() } }
        }
    }
}
