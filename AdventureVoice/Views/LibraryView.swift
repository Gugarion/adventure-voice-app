import SwiftUI
import UniformTypeIdentifiers

/// The Library: universes and their stories, plus standalone stories, with New story and Import under +, and
/// Join a friend's game pinned underneath. Backups and iCloud sync are in Settings > Stories and backups.
/// Story notes are imported without ever being displayed.
struct LibraryView: View {
    @EnvironmentObject var settings: AppSettings
    @State private var stories = StoryStore.shared.stories()
    @State private var universes = StoryStore.shared.universes()
    @State private var showSettings = false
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
    @State private var renamingStory: StoryMeta?
    @State private var renamingUniverse: UniverseMeta?
    @State private var renameText = ""
    @State private var tables: [UUID: (friends: Int, waiting: Int)] = [:]   // stories played with friends
    @State private var universeNews: Set<UUID> = []                        // stories whose universe has a newer version
    @State private var showTutorial = false
    @State private var openedUniverse: OpenedUniverse?        // a universe file being previewed
    @State private var sharingUniverseOf: StoryMeta?           // making a universe file from this story
    @State private var curated: [UniverseLibrary.Opened] = []
    @Environment(\.windows) private var windows
    @ObservedObject private var guide = TourGuide.shared
    @State private var welcome = !UserDefaults.standard.bool(forKey: "welcome.seen") && StoryStore.shared.stories().isEmpty

    /// Which universe a new story starts in (nil universe = standalone or pick in the sheet).
    struct NewStoryTarget: Identifiable {
        let id = UUID()
        var universe: UniverseMeta?
    }

    /// One universe's stories, split out of `body` so the compiler checks it in time.
    @ViewBuilder private func universeSection(_ u: UniverseMeta) -> some View {
        Section {
            ForEach(stories.filter { $0.universeID == u.id }) { storyRow($0) }
            Button("New story in \(u.name)", systemImage: "plus") { newStoryIn = NewStoryTarget(universe: u) }
        } header: {
            HStack {
                let shared = StoryStore.shared.libraryInfo(for: u).map { !$0.own } ?? false
                Label(shared ? "\(u.name) (shared)" : u.name, systemImage: shared ? "globe.americas.fill" : "globe")
                Spacer()
                Menu {
                    Button("Rename", systemImage: "pencil") { renameText = u.name; renamingUniverse = u }
                    Button("Universe notes (no spoilers)", systemImage: "book") { notesFor = u }
                    // A universe file is made from its most recent story, which holds the looks and pictures.
                    if let latest = stories.filter({ $0.universeID == u.id }).max(by: { $0.updated < $1.updated }) {
                        Button("Share universe...", systemImage: "square.and.arrow.up") { sharingUniverseOf = latest }
                    }
                    Button("Delete universe", systemImage: "trash", role: .destructive) { pendingUniverseDelete = u }
                } label: { Image(systemName: "ellipsis.circle").frame(minWidth: 44, minHeight: 44) }
                .accessibilityLabel("Actions for \(u.name)")
            }
        }
    }

    /// The stories and universes, split out of `body` so the compiler checks it in time.
    private var libraryList: some View {
        List {
            if settings.apiKey.isEmpty {
                Section {
                    Button("Add your Anthropic API key") { showSettings = true }
                } footer: { Text("To run your own stories the app needs your API key once. Joining a friend's game doesn't.") }
            }
    
            // Until the basics are finished or skipped on this phone (GuidedTours).
            if TourRules.offersTutorial(guide.progress) && !TestLaunch.layoutGallery {
                Section {
                    Button("Play the tutorial", systemImage: "graduationcap") { showTutorial = true }
                    Button("Not now", systemImage: "xmark") { guide.skipTutorial() }
                } header: {
                    Text("New here?")
                } footer: {
                    Text("A short made-up story that shows the basics. No API key, no cost. It's always in Settings > Guided tours.")
                }
            }

            ForEach(universes) { u in universeSection(u) }
    
            let standalone = stories.filter { s in s.universeID == nil || !universes.contains { $0.id == s.universeID } }
            if !standalone.isEmpty {
                Section(universes.isEmpty ? "Stories" : "Standalone stories") {
                    ForEach(standalone) { storyRow($0) }
                }
            }
    
            if !curated.isEmpty {
                Section {
                    ForEach(curated, id: \.manifest.id) { o in
                        Button { openedUniverse = OpenedUniverse(opened: o, curated: true) } label: {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(o.manifest.title).font(.headline)
                                if !o.manifest.blurb.isEmpty { Text(o.manifest.blurb).font(.caption).foregroundStyle(.secondary).lineLimit(2) }
                            }
                        }
                    }
                } header: {
                    Text("Curated universes")
                } footer: {
                    Text("Ready-made worlds from us. Add one, then start your own stories in it.")
                }
            }

            let bundled = StoryStore.bundledBibles().filter { b in !stories.contains(where: { $0.title == b.title }) }
            if !bundled.isEmpty {
                Section("Ready to play") {
                    ForEach(bundled, id: \.title) { b in
                        Button("Install \u{201C}\(b.title)\u{201D}", systemImage: "book.closed") {
                            StoryStore.shared.createStory(title: b.title, bible: b.text)
                            refresh()
                        }
                    }
                }
            }
            if let m = backupMessage {
                Text(m).font(.footnote).foregroundStyle(.secondary)
            }
        }
        .overlay {
            if stories.isEmpty && universes.isEmpty {
                ContentUnavailableView {
                    Label("No stories yet", systemImage: "book")
                } description: {
                    Text("Start one with the + button, or join a friend's game.")
                } actions: {
                    Button("New story") { newStoryIn = NewStoryTarget(universe: nil) }.pill(prominent: true)
                }
            }
        }
    }

    var body: some View {
        NavigationStack(path: $path) {
            libraryList
            // Joining is one tap away, pinned under the list.
            .safeAreaInset(edge: .bottom) {
                Button { invite = nil; joiningTable = true } label: {
                    Label("Join a friend's game", systemImage: "person.3").frame(maxWidth: .infinity)
                }
                .pill()
                .controlSize(.large)
                .padding(.horizontal)
                .padding(.bottom, 8)
                .background(.bar)
            }
            .navigationTitle("Library")
            .navigationDestination(for: StoryMeta.self) { s in
                PlayView(session: GameSession(story: s, settings: settings))
                    .onDisappear(perform: refresh)
            }
            .toolbar {
                ToolbarItem(placement: .primaryAction) {
                    Menu {
                        Button("New story", systemImage: "sparkles") { newStoryIn = NewStoryTarget(universe: nil) }
                        Button("Import a story from a file", systemImage: "square.and.arrow.down") { importing = true }
                        Button("Open a universe file", systemImage: "globe") {
                            windows.importFile([.universeFile]) { openUniverseFile($0) }
                        }
                    } label: { Image(systemName: "plus").accessibilityLabel("New story") }
                }
                ToolbarItem(placement: .secondaryAction) {
                    Button { showSettings = true } label: { Label("Settings", systemImage: "gearshape") }
                }
            }
            .alert("Rename story", isPresented: Binding(get: { renamingStory != nil }, set: { if !$0 { renamingStory = nil } })) {
                TextField("Title", text: $renameText)
                Button("Rename") {
                    if var s = renamingStory, let name = LibraryRules.cleanName(renameText) {
                        s.title = name
                        StoryStore.shared.save(s)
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
            .task { refresh() }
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
                if case .failure(let e) = result { backupMessage = "Couldn't save the backup: \(e.localizedDescription)" }
                else { backupMessage = "Backup saved." }
            }
            .window(item: $newStoryIn) { target in
                NewStorySheet(initialUniverse: target.universe, universes: universes) { story in
                    refresh()
                    path.append(story)
                }
            }
            .window(item: $notesFor) { u in UniverseNotesView(universe: u) }
            .window(item: $openedUniverse, onDismiss: refresh) { item in
                UniversePreviewView(item: item) { u, start in
                    refresh()
                    if start {
                        Task {
                            try? await Task.sleep(nanoseconds: 500_000_000)
                            newStoryIn = NewStoryTarget(universe: u)
                        }
                    }
                }
            }
            .window(item: $sharingUniverseOf, onDismiss: refresh) { s in ShareUniverseView(story: s).environmentObject(settings) }
            .onReceive(DeepLinks.shared.$universeFile.compactMap { $0 }) { url in
                DeepLinks.shared.universeFile = nil
                openUniverseFile(url)
            }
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
                    pendingUniverseDelete = nil
                    refresh()
                }
                Button("Cancel", role: .cancel) { pendingUniverseDelete = nil }
            } message: { _ in
                Text("This deletes the shared universe notes. Its stories are kept and become standalone. It can't be undone.")
            }
        }
    }

    private func storyRow(_ s: StoryMeta) -> some View {
        let table = tables[s.id]
        let tableLine = table.flatMap { LibraryRules.tableLine(friends: $0.friends, movesWaiting: $0.waiting) }
        let actions = storyActions(s)
        return NavigationLink(value: s) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(s.title).font(.headline)
                    // A newer version of its universe is waiting; nothing changes until the host updates from the story menu.
                    if universeNews.contains(s.id) {
                        Label("Universe update", systemImage: "arrow.down.circle").font(.caption).foregroundStyle(.theme(.accent))
                    }
                    HStack(spacing: 4) {
                        Text(SessionZero.label(chapter: s.chapter, complete: s.chapterComplete, setup: s.inSessionZero == true))
                        Text("·")
                        Text(s.updated, format: .relative(presentation: .named))
                        if let tableLine {
                            Text("·")
                            Label(tableLine, systemImage: "person.2.fill").labelStyle(.titleAndIcon)
                        }
                    }
                    .font(.caption).foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
                RowActionsButton(name: s.title, actions: actions)
            }
        }
        .rowActions(s.title, actions, button: false)
    }

    /// A story row's actions. Delete asks on the screen's root (pendingDelete), naming the story.
    private func storyActions(_ s: StoryMeta) -> [RowAction] {
        let moves = [RowAction(title: "None (standalone)", systemImage: "circle", disabled: s.universeID == nil) { move(s, to: nil) }]
            + universes.map { u in RowAction(title: u.name, systemImage: "globe", disabled: s.universeID == u.id, key: u.id.uuidString) {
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
        var s = story
        s.universeID = universe?.id
        StoryStore.shared.save(s)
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
            backupMessage = error.localizedDescription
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
            backupMessage = error.localizedDescription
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

    private func refresh() {
        stories = StoryStore.shared.stories()
        universes = StoryStore.shared.universes()
        curated = CuratedUniverses.offered()
        universeNews = Set(stories.filter { StoryStore.shared.universeUpdateWaiting(for: $0) }.map(\.id))
        var t: [UUID: (friends: Int, waiting: Int)] = [:]
        for s in stories {
            let party = StoryStore.shared.party(for: s)
            let friends = party.players.filter { $0.deviceID != nil }.count
            if friends > 0 || party.cloudShareURL != nil { t[s.id] = (friends: friends, waiting: party.ownTimeMoves.count) }
        }
        tables = t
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
    @State private var eras: [UniverseEra] = []      // the chosen universe's, when there are two or more
    @State private var era = ""
    @State private var quickStart = false
    @State private var withFriends = false
    @State private var rules: TableRules?         // set in the optional wizard, saved with the new story
    @State private var settingRules = false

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
                if !eras.isEmpty { EraPicker(eras: eras, choice: $era) }
                Section {
                    Toggle("Start with friends", isOn: $withFriends)
                } footer: {
                    Text(withFriends
                         ? "The story opens in a lobby: invite friends, then start. You set up the story together by voting, everyone makes their character at the same time on their own phone, then the DM ties the characters together."
                         : "Play on your own, or add friends at any time.")
                }
                Section {
                    Picker("Setup", selection: $quickStart) {
                        Text("Full setup (about 10 questions)").tag(false)
                        Text("Quick start (3 questions)").tag(true)
                    }
                    .pickerStyle(.inline)
                    .labelsHidden()
                } header: {
                    Text("How the DM sets it up")
                } footer: {
                    Text(quickStart
                         ? "The DM asks only the essentials (your character, hard lines, length) and fills in the rest."
                         : "The DM walks you through a full session zero: your character, genre, inspirations, the opening, must-haves, hard lines, moments you hope for, how dangerous and puzzling it should be, and how long. Then it asks a few questions to shape the plot.")
                }
                Section {
                    Button(rules == nil ? "Set table rules" : "Change table rules", systemImage: "slider.horizontal.below.rectangle") {
                        settingRules = true
                    }
                } footer: {
                    Text(rules == nil
                         ? "Optional. Pace, tone, difficulty and more, with sliders. Skip it and the DM asks you instead. You can change them any time from the story's menu."
                         : "Set. The DM won't ask about these again. You can change them any time from the story's menu.")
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
            .onChange(of: choice) {
                eras = universes.first { $0.id.uuidString == choice }.map { StoryStore.shared.timeline(for: $0).choices } ?? []
                era = eras.first?.id ?? ""
            }
            .window(isPresented: $settingRules) { TableRulesWizard(rules: rules ?? TableRules()) { rules = $0 } }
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
            bible: "", universe: universe, era: era.isEmpty ? nil : era,
            openingNote: quickStart ? "Quick start." : nil)
        if withFriends { story.lobby = true; store.save(story) }
        if let rules { store.saveTableRules(rules, for: story) }
        dismiss()
        onCreate(story)
    }
}
