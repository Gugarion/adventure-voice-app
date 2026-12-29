import SwiftUI
import UniformTypeIdentifiers

/// What Home and All stories show, read again after every change: the titles at once, then the pictures.
@MainActor final class HomeModel: ObservableObject {
    @Published private(set) var shelf = HomeShelf.titles(store: .shared)
    @Published private(set) var curated: [UniverseLibrary.Opened] = []
    @Published private(set) var bundled: [(title: String, text: String)] = []
    @Published var message: String?
    /// Goes up with every refresh, for a universe's page: what it shows can change while the shelf stays the same.
    @Published private(set) var reads = 0
    private var loading = false, again = false

    func refresh() {
        shelf = HomeShelf.titles(store: .shared, before: shelf)
        curated = CuratedUniverses.offered()
        LibraryOnPhone.shared.read()
        let have = Set(shelf.stories.map(\.story.title))
        bundled = StoryStore.bundledBibles().filter { !have.contains($0.title) }
        reads += 1
        load()
    }

    /// One read at a time: a change during one is read right after it.
    private func load() {
        guard !loading else { again = true; return }
        loading = true
        Task {
            let full = await Task.detached(priority: .userInitiated) { HomeShelf.full(store: .shared, maySee: ChapterPages.everything) }.value
            loading = false
            if again { again = false; load(); return }
            if full != shelf { withAnimation(.easeInOut(duration: 0.25)) { shelf = full } }
        }
    }

    var ready: [ReadyToPlay] {
        curated.map { ReadyToPlay(id: $0.manifest.id.uuidString, title: $0.manifest.title, blurb: $0.manifest.blurb, kind: .universe) }
            + bundled.map { ReadyToPlay(id: $0.title, title: $0.title, kind: .story) }
    }
}

/// The app's first screen: Home, with All stories and the play screen behind it. Everything that opens over them opens
/// from here, so it works from both. Backups and iCloud sync are in Settings > Stories and backups. Story notes are
/// imported without ever being displayed.
struct HomeView: View {
    @EnvironmentObject var settings: AppSettings
    @StateObject private var model = HomeModel()
    @State private var showSettings = false
    @State private var importing = false
    @State private var exportDoc: BackupDocument?
    @State private var exportName = ""
    @State private var newStoryIn: NewStoryTarget?
    @State private var path = NavigationPath()
    @State private var universeOnScreen: UUID?               // whose page is on top
    @State private var pendingDelete: StoryMeta?
    @State private var pendingUniverseDelete: UniverseMeta?
    @State private var notesFor: UniverseMeta?
    @State private var startingPointFor: UniverseMeta?
    @State private var joiningTable = false
    @State private var invite: Invite?
    @State private var renamingStory: StoryMeta?
    @State private var renamingUniverse: UniverseMeta?
    @State private var renameText = ""
    @State private var makingUniverse = false
    @State private var showTutorial = false
    @State private var openedUniverse: OpenedUniverse?        // a universe file being previewed
    @State private var libraryEntry: UniverseCatalog.Entry?    // a universe of the library being looked at
    @ObservedObject private var library = LibraryOnPhone.shared
    @Environment(\.scenePhase) private var scenePhase
    @State private var sharingUniverseOf: StoryMeta?           // making a universe file from this story
    @Environment(\.windows) private var windows
    @ObservedObject private var guide = TourGuide.shared
    @State private var welcome = !UserDefaults.standard.bool(forKey: "welcome.seen") && StoryStore.shared.stories().isEmpty

    /// Which universe a new story starts in (nil universe = standalone or pick in the sheet).
    struct NewStoryTarget: Identifiable {
        let id = UUID()
        var universe: UniverseMeta?
    }

    /// The list of every story.
    struct AllStories: Hashable {}
    /// The list of every universe.
    struct AllUniverses: Hashable {}
    /// The finished universes to download.
    struct BrowseUniverses: Hashable {}

    private var page: some View {
        HomePage(shelf: model.shelf, notices: notices, ready: model.ready, actions: actions)
            .navigationTitle("Home")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button { showSettings = true } label: { Image(systemName: "gearshape").accessibilityLabel("Settings") }
                }
                ToolbarItem(placement: .primaryAction) {
                    Menu {
                        Button("New story", systemImage: "sparkles") { newStoryIn = NewStoryTarget(universe: nil) }
                        Button("Make a universe", systemImage: "plus.circle", action: askUniverseName)
                        Button("Import a story from a file", systemImage: "square.and.arrow.down") { importing = true }
                        Button("Open a universe file", systemImage: "globe") {
                            windows.importFile([.universeFile]) { openUniverseFile($0) }
                        }
                    } label: { Image(systemName: "plus").accessibilityLabel("Add") }
                }
            }
    }

    private var notices: HomeNotices {
        // The tutorial is offered until the basics are finished or skipped on this phone (GuidedTours).
        HomeNotices(needsKey: settings.apiKey.isEmpty, offersTutorial: TourRules.offersTutorial(guide.progress),
                    message: model.message)
    }

    private var actions: HomeActions {
        HomeActions(
            open: { if path.isEmpty { path.append($0) } },         // a second tap while it opens does nothing
            story: storyActions,
            chapter: { n in
                guard let s = model.shelf.hero?.story else { return }
                windows.show { StoredChapterView(story: s, chapter: n) }
            },
            all: { if path.isEmpty { path.append(AllStories()) } },
            universe: { if path.isEmpty { path.append($0) } },
            universes: { if path.isEmpty { path.append(AllUniverses()) } },
            newStory: { newStoryIn = NewStoryTarget(universe: nil) },
            join: { invite = nil; joiningTable = true },
            addKey: { showSettings = true },
            closeMessage: { model.message = nil },
            tutorial: { showTutorial = true },
            skipTutorial: { guide.skipTutorial() },
            curated: seeCurated,
            install: { title in
                guard let b = model.bundled.first(where: { $0.title == title }) else { return }
                StoryStore.shared.createStory(title: b.title, bible: b.text)
                refresh()
            })
    }

    private var universeActions: UniverseActions {
        UniverseActions(
            newStory: { newStoryIn = NewStoryTarget(universe: $0) },
            rename: { renameText = $0.name; renamingUniverse = $0 },
            notes: { notesFor = $0 },
            share: { sharingUniverseOf = $0 },
            startingPoint: { startingPointFor = $0 },
            delete: { pendingUniverseDelete = $0 })
    }

    /// The preview of a universe that comes with the app.
    private func seeCurated(_ id: String) {
        guard let o = model.curated.first(where: { $0.manifest.id.uuidString == id }) else { return }
        openedUniverse = OpenedUniverse(opened: o, curated: true)
    }

    /// A universe in Browse, or a waiting update of one that's here.
    private func see(_ i: LibraryPages.Item) {
        switch i.source {
        case .site(let e): libraryEntry = e
        case .app:
            guard let o = CuratedUniverses.bundled().first(where: { $0.manifest.id == i.id }) else { return }
            openedUniverse = OpenedUniverse(opened: o, curated: true)
        }
    }

    /// "Download update 3" on a universe's page: its window shows how it goes.
    private func getUpdate(_ i: LibraryPages.Item) {
        if case .site(let e) = i.source { library.download?.start(e) }
        see(i)
    }

    /// A story starts once the window before it has closed.
    private func startStory(in u: UniverseMeta) {
        Task {
            try? await Task.sleep(nanoseconds: 500_000_000)
            newStoryIn = NewStoryTarget(universe: u)
        }
    }

    private func lookForUpdates() { library.lookForUpdates(firstStart: welcome) { !path.isEmpty || joiningTable || showTutorial } }

    private func askUniverseName() { renameText = ""; makingUniverse = true }

    /// A universe's page. It stays readable when the universe goes while it's open: deleting it from here leaves it.
    private func universePage(_ u: UniverseMeta) -> some View {
        let card = model.shelf.universes.first { $0.id == u.id }
        let newer = library.update(for: u)
        return UniverseScreen(card: card ?? HomeShelf.Universe(universe: u),
                              stories: model.shelf.stories.filter { $0.story.universeID == u.id }, reads: model.reads, gone: card == nil,
                              newer: newer, note: library.note(for: u), story: storyActions, actions: universeActions,
                              seeNewer: { if let newer { getUpdate(newer) } })
            .onAppear { universeOnScreen = u.id }
            .onDisappear { if universeOnScreen == u.id { universeOnScreen = nil } }
    }

    @ViewBuilder private func play(_ s: StoryMeta) -> some View {
        StoryDoor(story: s) { PlayView(session: GameSession(story: s, settings: settings)) }.onDisappear(perform: refresh)
    }

    var body: some View {
        NavigationStack(path: $path) {
            page
                .navigationDestination(for: StoryMeta.self) { play($0) }
                .navigationDestination(for: AllStories.self) { _ in
                    AllStoriesView(shelf: model.shelf, message: model.message, story: storyActions, universe: universeActions,
                                   open: { path.append($0) })
                }
                .navigationDestination(for: AllUniverses.self) { _ in
                    UniverseListView(universes: model.shelf.universes,
                                     browseLine: LibraryPages.browseLine(online: library.isOnline, updates: library.items.filter { $0.update != nil }.count),
                                     open: { if path.count == 1 { path.append($0) } },         // as on Home: one page per tap
                                     browse: { if path.count == 1 { path.append(BrowseUniverses()) } }, make: askUniverseName)
                }
                .navigationDestination(for: BrowseUniverses.self) { _ in BrowseView(library: library, list: library.catalog, see: see) }
                .navigationDestination(for: UniverseMeta.self) { universePage($0) }
                .navigationDestination(for: UniversePictures.self) { p in
                    UniversePicturesScreen(universe: p.universe,
                                           stories: model.shelf.stories.map(\.story).filter { $0.universeID == p.universe.id })
                }
        }
        .alert("Make a universe", isPresented: $makingUniverse) {
            TextField("Name", text: $renameText)
            Button("Make it") {
                guard let name = LibraryRules.cleanName(renameText) else { return }
                let u = StoryStore.shared.createUniverse(name: name)
                refresh()
                path.append(u)
            }
            .disabled(LibraryRules.cleanName(renameText) == nil)
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Stories you start in it share its world, its history and its characters.")
        }
        .alert("Rename story", isPresented: Binding(get: { renamingStory != nil }, set: { if !$0 { renamingStory = nil } })) {
            TextField("Title", text: $renameText)
            Button("Rename") {
                if var s = renamingStory, let name = LibraryRules.cleanName(renameText) {
                    s.title = name
                    StoryStore.shared.save(s, played: false)
                    refresh()
                }
                renamingStory = nil
            }
            Button("Cancel", role: .cancel) { renamingStory = nil }
        }
        .alert("Rename universe", isPresented: Binding(get: { renamingUniverse != nil }, set: { if !$0 { renamingUniverse = nil } })) {
            TextField("Name", text: $renameText)
            Button("Rename") {
                if var u = renamingUniverse, let name = LibraryRules.cleanName(renameText) {
                    u.name = name
                    StoryStore.shared.save(u)
                    refresh()
                }
                renamingUniverse = nil
            }
            Button("Cancel", role: .cancel) { renamingUniverse = nil }
        }
        .window(isPresented: $showSettings, onDismiss: refresh) { SettingsView() }
        .fullWindow(isPresented: $joiningTable) { JoinTableView(invite: invite) }
        .fullWindow(isPresented: $showTutorial) { TutorialView(settings: settings).environmentObject(settings) }
        .onOpenURL { DeepLinks.shared.open($0) }
        .onContinueUserActivity(NSUserActivityTypeBrowsingWeb) { DeepLinks.shared.open($0) }
        .onReceive(DeepLinks.shared.$invite.compactMap { $0 }) { openLink($0) }
        .onReceive(NotificationCenter.default.publisher(for: StorySync.changed)) { _ in refresh() }
        .task {
            refresh()
            lookForUpdates()
        }
        .onChange(of: scenePhase) { _, phase in if phase == .active { lookForUpdates() } }
        .fullWindow(isPresented: $welcome) {
            WelcomeView { choice in
                UserDefaults.standard.set(true, forKey: "welcome.seen")
                welcome = false
                Task {
                    try? await Task.sleep(nanoseconds: 500_000_000)
                    switch choice {
                    case .ownStory: quickStart()
                    case .join: joiningTable = true
                    case .tutorial: showTutorial = true
                    case nil: break
                    }
                }
            }
            .environmentObject(settings)
        }
        .fileExporter(isPresented: Binding(get: { exportDoc != nil }, set: { if !$0 { exportDoc = nil } }),
                      document: exportDoc, contentType: .json, defaultFilename: exportName) { result in
            if case .failure(let e) = result { model.message = "Couldn't save the backup: \(e.localizedDescription)" }
            else { model.message = "Backup saved." }
        }
        .window(item: $newStoryIn) { target in
            NewStorySheet(initialUniverse: target.universe, universes: model.shelf.universes.map(\.universe)) { story in
                refresh()
                path.append(story)
            }
        }
        .window(item: $notesFor, onDismiss: refresh) { u in UniverseNotesView(universe: u) }
        .window(item: $openedUniverse, onDismiss: refresh) { item in
            UniversePreviewView(item: item) { u, start in
                refresh()
                if start { startStory(in: u) }
            }
        }
        .window(item: $libraryEntry, onDismiss: refresh) { e in
            if let download = library.download { LibraryUniverseView(entry: e, library: library, download: download, start: startStory) }
        }
        .window(item: $sharingUniverseOf, onDismiss: refresh) { s in ShareUniverseView(story: s).environmentObject(settings) }
        .window(item: $startingPointFor, onDismiss: refresh) { u in StartingPointView(universe: u, onSaved: refresh) }
        .onReceive(DeepLinks.shared.$universeFile.compactMap { $0 }) { url in
            DeepLinks.shared.universeFile = nil
            openUniverseFile(url)
        }
        .fileImporter(isPresented: $importing, allowedContentTypes: [.plainText, UTType(filenameExtension: "md") ?? .plainText]) { result in
            guard case .success(let url) = result else { return }
            let ok = url.startAccessingSecurityScopedResource()
            defer { if ok { url.stopAccessingSecurityScopedResource() } }
            guard let text = try? String(contentsOf: url, encoding: .utf8) else { return }
            StoryStore.shared.importStory(text, fileName: url.deletingPathExtension().lastPathComponent)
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
                CustomVoices.sweep()
                Themes.shared.forget(story: s.id)        // the player's own theme pick for it goes too
                pendingDelete = nil
                refresh()
            }
            Button("Cancel", role: .cancel) { pendingDelete = nil }
        } message: { _ in
            Text("This wipes the story from your phone: its story notes, every chapter, its looks and all its pictures. It can't be undone.")
        }
        .confirmationDialog(
            "Delete the universe \u{201C}\(pendingUniverseDelete?.name ?? "")\u{201D}?",
            isPresented: Binding(get: { pendingUniverseDelete != nil }, set: { if !$0 { pendingUniverseDelete = nil } }),
            titleVisibility: .visible,
            presenting: pendingUniverseDelete
        ) { u in
            Button("Delete universe", role: .destructive) {
                StoryStore.shared.delete(u)
                CustomVoices.sweep()
                pendingUniverseDelete = nil
                if universeOnScreen == u.id, !path.isEmpty { path.removeLast() }
                refresh()
            }
            Button("Cancel", role: .cancel) { pendingUniverseDelete = nil }
        } message: { u in
            Text("This deletes the universe\(StoryStore.shared.startingPoint(u) == nil ? " and its notes" : ", its notes and its starting point"). Its stories are kept with their looks and pictures, and become standalone. It can't be undone.")
        }
    }

    /// A story's actions, on Home and in All stories. Delete asks on the screen's root (pendingDelete), naming the story.
    private func storyActions(_ s: StoryMeta) -> [RowAction] {
        let moves = [RowAction(title: "None (standalone)", systemImage: "circle", disabled: s.universeID == nil) { move(s, to: nil) }]
            + model.shelf.universes.map(\.universe).map { u in RowAction(title: u.name, systemImage: "globe", disabled: s.universeID == u.id, key: u.id.uuidString) {
                move(s, to: u)
            } }
        return [
            RowAction(title: "Rename", systemImage: "pencil") { renameText = s.title; renamingStory = s },
            RowAction(title: "Back up", systemImage: "square.and.arrow.up") { export(s) },
            RowAction(title: "Move to universe", systemImage: "globe", inSwipe: false, choices: moves),
            RowAction(title: "Share as a universe...", systemImage: "globe", inSwipe: false) { sharingUniverseOf = s },
            .removeAsked("Delete") { pendingDelete = s },
        ]
    }

    private func move(_ story: StoryMeta, to universe: UniverseMeta?) {
        StoryStore.shared.move(story, to: universe)
        refresh()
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
            model.message = error.localizedDescription
        }
    }

    /// A universe file picked in Files or opened from another app: checked, then previewed.
    private func openUniverseFile(_ url: URL) {
        let ok = url.startAccessingSecurityScopedResource()
        defer {
            if ok { url.stopAccessingSecurityScopedResource() }
            // iOS hands a file from Mail or AirDrop over as a copy in the app's own Inbox: once read, that copy
            // goes (no orphaned data). A file picked in place from Files is never touched.
            let inbox = URL.documentsDirectory.appendingPathComponent("Inbox", isDirectory: true).standardizedFileURL.path + "/"
            if url.standardizedFileURL.path.hasPrefix(inbox) { try? FileManager.default.removeItem(at: url) }
        }
        do {
            openedUniverse = OpenedUniverse(opened: try UniverseLibrary.open(url: url))
        } catch {
            model.message = error.localizedDescription
        }
        welcome = false
    }

    /// A join link (already read by JoinLink): open the join screen with it.
    private func openLink(_ i: Invite) {
        invite = i
        welcome = false
        UserDefaults.standard.set(true, forKey: "welcome.seen")
        joiningTable = true
    }

    private func refresh() { model.refresh() }
}
