import SwiftUI
import UniformTypeIdentifiers

/// Universes and their stories, plus standalone stories. Bibles are imported without ever being displayed.
struct LibraryView: View {
    @EnvironmentObject var settings: AppSettings
    @State private var stories = StoryStore.shared.stories()
    @State private var universes = StoryStore.shared.universes()
    @State private var showSettings = false
    @AppStorage(StorySync.enabledKey) private var syncStories = true
    @State private var importing = false
    @State private var exportDoc: BackupDocument?
    @State private var exportName = ""
    @State private var backupMessage: String?
    @State private var newStoryIn: NewStoryTarget?
    @State private var path: [StoryMeta] = []
    @State private var pendingDelete: StoryMeta?
    @State private var pendingUniverseDelete: UniverseMeta?
    @State private var notesFor: UniverseMeta?
    @State private var joiningTable = false
    @State private var invite: Invite?
    @State private var welcome = !UserDefaults.standard.bool(forKey: "welcome.seen") && StoryStore.shared.stories().isEmpty

    /// Which universe a new story starts in (nil universe = standalone or pick in the sheet).
    struct NewStoryTarget: Identifiable {
        let id = UUID()
        var universe: UniverseMeta?
    }

    var body: some View {
        NavigationStack(path: $path) {
            List {
                if settings.apiKey.isEmpty {
                    Section {
                        Button("Add your Anthropic API key") { showSettings = true }
                    } footer: { Text("To run your own stories the app needs your API key once. Joining a friend's game doesn't.") }
                }

                ForEach(universes) { u in
                    Section {
                        ForEach(stories.filter { $0.universeID == u.id }) { storyRow($0) }
                        Button("New story in \(u.name)", systemImage: "plus") { newStoryIn = NewStoryTarget(universe: u) }
                    } header: {
                        HStack {
                            Label(u.name, systemImage: "globe")
                            Spacer()
                            Menu {
                                Button("Universe notes (no spoilers)", systemImage: "book") { notesFor = u }
                                Button("Delete universe", systemImage: "trash", role: .destructive) { pendingUniverseDelete = u }
                            } label: { Image(systemName: "ellipsis.circle") }
                        }
                    }
                }

                let standalone = stories.filter { s in s.universeID == nil || !universes.contains { $0.id == s.universeID } }
                if !standalone.isEmpty {
                    Section {
                        ForEach(standalone) { storyRow($0) }
                    } header: {
                        Text(universes.isEmpty ? "Stories" : "Standalone stories")
                    } footer: {
                        Text("Swipe left on a story, or press and hold it, to delete it.")
                    }
                }

                Section {
                    Button("Join a friend's game", systemImage: "person.3") { invite = nil; joiningTable = true }
                } header: { Text("Play with friends") } footer: {
                    Text("No API key needed to join: the host's phone runs the story. To host, open a story, then Table in its menu.")
                }

                Section("Add") {
                    Button("New story", systemImage: "sparkles") { newStoryIn = NewStoryTarget(universe: nil) }
                    Button("Import a story bible file", systemImage: "square.and.arrow.down") { importing = true }
                    ForEach(StoryStore.bundledBibles(), id: \.title) { b in
                        if !stories.contains(where: { $0.title == b.title }) {
                            Button("Install \u{201C}\(b.title)\u{201D}") {
                                StoryStore.shared.createStory(title: b.title, bible: b.text)
                                refresh()
                            }
                        }
                    }
                }

                Section {
                    BackupControls(canBackUp: !(stories.isEmpty && universes.isEmpty), onRestore: refresh)
                    if let m = backupMessage { Text(m).font(.footnote).foregroundStyle(.secondary) }
                } header: { Text("Backups") } footer: {
                    Text("A backup is one file with your stories, their chapters, pictures, looks and voices, your universes, the voices you designed or recorded, and framework notes. Save it to Files, then import it into another copy of the app. Stories already on this phone are left as they are. Spoilers stay sealed: the file isn't readable at a glance, so don't go digging in it.")
                }

                Section {
                    Toggle("Sync stories with iCloud", isOn: $syncStories)
                        .onChange(of: syncStories) { _, on in if on { Task { await StorySync.shared.sync() } } }
                } footer: {
                    Text("Your stories and universes stay the same on all your devices signed in to your iCloud, in a private part of it only this app can read. The newest change wins. Undo history stays with each device. It uses your iCloud storage.")
                }

            }
            .navigationTitle("Adventures")
            .navigationDestination(for: StoryMeta.self) { s in
                PlayView(session: GameSession(story: s, settings: settings))
                    .onDisappear(perform: refresh)
            }
            .toolbar {
                Button { showSettings = true } label: { Image(systemName: "gearshape").accessibilityLabel("Settings") }
            }
            .sheet(isPresented: $showSettings) { SettingsView() }
            .fullScreenCover(isPresented: $joiningTable) { JoinTableView(invite: invite) }
            .onOpenURL(perform: openLink)
            .onReceive(DeepLinks.shared.$url.compactMap { $0 }) { openLink($0) }
            .onReceive(NotificationCenter.default.publisher(for: StorySync.changed)) { _ in refresh() }
            .fullScreenCover(isPresented: $welcome) {
                WelcomeView { choice in
                    UserDefaults.standard.set(true, forKey: "welcome.seen")
                    welcome = false
                    Task {
                        try? await Task.sleep(nanoseconds: 500_000_000)
                        switch choice {
                        case .ownStory: quickStart()
                        case .join: joiningTable = true
                        case nil: break
                        }
                    }
                }
                .environmentObject(settings)
            }
            .fileExporter(isPresented: Binding(get: { exportDoc != nil }, set: { if !$0 { exportDoc = nil } }),
                          document: exportDoc, contentType: .json, defaultFilename: exportName) { result in
                if case .failure(let e) = result { backupMessage = "Couldn't save the backup: \(e.localizedDescription)" }
                else { backupMessage = "Backup saved." }
            }
            .sheet(item: $newStoryIn) { target in
                NewStorySheet(initialUniverse: target.universe, universes: universes) { story in
                    refresh()
                    path.append(story)
                }
            }
            .sheet(item: $notesFor) { u in UniverseNotesView(universe: u) }
            .fileImporter(isPresented: $importing, allowedContentTypes: [.plainText, UTType(filenameExtension: "md") ?? .plainText]) { result in
                guard case .success(let url) = result else { return }
                let ok = url.startAccessingSecurityScopedResource()
                defer { if ok { url.stopAccessingSecurityScopedResource() } }
                guard let text = try? String(contentsOf: url, encoding: .utf8) else { return }
                let heading = text.split(separator: "\n").first { $0.hasPrefix("#") }
                let title = heading.map { $0.trimmingCharacters(in: CharacterSet(charactersIn: "# ")) }
                    ?? url.deletingPathExtension().lastPathComponent
                StoryStore.shared.createStory(title: title, bible: text)
                refresh()
            }
            .confirmationDialog(
                "Delete \u{201C}\(pendingDelete?.title ?? "")\u{201D}?",
                isPresented: Binding(get: { pendingDelete != nil }, set: { if !$0 { pendingDelete = nil } }),
                titleVisibility: .visible,
                presenting: pendingDelete
            ) { s in
                Button("Delete forever", role: .destructive) {
                    let party = StoryStore.shared.party(for: s)
                    if party.cloudShareURL != nil {         // a shared table ends with it
                        let phones = party.players.compactMap(\.deviceID)
                        Task { await CloudTables.shared.endTable(s.id, phones: phones) }
                    }
                    StoryStore.shared.delete(s)
                    pendingDelete = nil
                    refresh()
                }
                Button("Cancel", role: .cancel) { pendingDelete = nil }
            } message: { _ in
                Text("This wipes the story from your phone: the bible, every chapter, the visual guide and all its pictures. It can't be undone.")
            }
            .confirmationDialog(
                "Delete the universe \u{201C}\(pendingUniverseDelete?.name ?? "")\u{201D}?",
                isPresented: Binding(get: { pendingUniverseDelete != nil }, set: { if !$0 { pendingUniverseDelete = nil } }),
                titleVisibility: .visible,
                presenting: pendingUniverseDelete
            ) { u in
                Button("Delete universe", role: .destructive) {
                    StoryStore.shared.delete(u)
                    pendingUniverseDelete = nil
                    refresh()
                }
                Button("Cancel", role: .cancel) { pendingUniverseDelete = nil }
            } message: { _ in
                Text("This deletes the shared universe bible. Its stories are kept and become standalone. It can't be undone.")
            }
        }
    }

    private func storyRow(_ s: StoryMeta) -> some View {
        NavigationLink(value: s) {
            VStack(alignment: .leading) {
                Text(s.title).font(.headline)
                Text("Chapter \(s.chapter)\(s.chapterComplete ? " complete" : "")")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
            Button("Delete", systemImage: "trash", role: .destructive) { pendingDelete = s }
        }
        .contextMenu {
            Button("Export this story", systemImage: "square.and.arrow.up") { export(s) }
            Button("Delete story", systemImage: "trash", role: .destructive) { pendingDelete = s }
        }
    }

    /// The welcome screen's "Start a story": a standalone quick-start story, opened straight away.
    private func quickStart() {
        let story = StoryStore.shared.createStory(title: "New adventure", bible: "", openingNote: "Quick start.")
        refresh()
        path.append(story)
    }

    private func export(_ story: StoryMeta?) {
        do {
            exportName = StoryBackup.filename(for: story)
            exportDoc = BackupDocument(data: try StoryBackup.export(only: story))
        } catch {
            backupMessage = error.localizedDescription
        }
    }

    /// An invite or rejoin link: open the join screen with it.
    private func openLink(_ url: URL) {
        guard let i = Invite(url) else { return }
        invite = i
        welcome = false
        UserDefaults.standard.set(true, forKey: "welcome.seen")
        joiningTable = true
    }

    private func refresh() {
        stories = StoryStore.shared.stories()
        universes = StoryStore.shared.universes()
    }
}

/// Starts a new story: standalone, in an existing universe, or in a brand-new universe.
private struct NewStorySheet: View {
    let initialUniverse: UniverseMeta?
    let universes: [UniverseMeta]
    var onCreate: (StoryMeta) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var title = ""
    @State private var choice = "none"          // "none", "new", or a universe id
    @State private var newUniverseName = ""
    @State private var quickStart = false
    @State private var withFriends = false

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Working title (optional)", text: $title)
                }
                Section {
                    Picker("Universe", selection: $choice) {
                        Text("None (standalone)").tag("none")
                        ForEach(universes) { Text($0.name).tag($0.id.uuidString) }
                        Text("New universe...").tag("new")
                    }
                    if choice == "new" {
                        TextField("Universe name", text: $newUniverseName)
                    }
                } footer: {
                    Text("Stories in the same universe share a world, its history and its characters. The DM weaves in what happened in the other stories.")
                }
                Section {
                    Toggle("Start with friends", isOn: $withFriends)
                } footer: {
                    Text(withFriends
                         ? "The story opens in a lobby: invite friends, then start. You set up the story together by voting, everyone makes their character at the same time on their own phone, then the DM ties the characters together."
                         : "Play on your own, or add friends at any time.")
                }
                Section {
                    Toggle("Quick start", isOn: $quickStart)
                } footer: {
                    Text(quickStart
                         ? "The DM asks only the essentials (your character, hard lines, length) and fills in the rest."
                         : "The DM walks you through a full session zero: your character, genre, inspirations, the opening, must-haves, hard lines, moments you hope for, how dangerous and puzzling it should be, and how long. Then it asks a few questions to shape the plot.")
                }
            }
            .navigationTitle("New story")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Start") { create() }
                        .disabled(choice == "new" && newUniverseName.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
            .onAppear { if let u = initialUniverse { choice = u.id.uuidString } }
        }
    }

    private func create() {
        let store = StoryStore.shared
        var universe: UniverseMeta?
        if choice == "new" {
            universe = store.createUniverse(name: newUniverseName.trimmingCharacters(in: .whitespaces))
        } else if choice != "none" {
            universe = universes.first { $0.id.uuidString == choice }
        }
        var story = store.createStory(
            title: title.trimmingCharacters(in: .whitespaces).isEmpty ? "New adventure" : title,
            bible: "", universe: universe,
            openingNote: quickStart ? "Quick start." : nil)
        if withFriends { story.lobby = true; store.save(story) }
        dismiss()
        onCreate(story)
    }
}
