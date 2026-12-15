import SwiftUI
import UniformTypeIdentifiers

/// Shared universes on the iPhone: making a universe file from a story, previewing one before it's added, and
/// the curated universes that come with the app (Engine/UniverseLibrary.swift does the work).
extension UTType {
    /// A shared universe file. Declared in the app's Info.plist (project.yml) so Files, Mail and AirDrop hand
    /// it to the app instead of unpacking it.
    static let universeFile = UTType(filenameExtension: UniverseManifest.fileExtension, conformingTo: .data) ?? .data
}

/// The host phone's designed and recorded voices, for an export.
enum UniverseVoices {
    static var access: UniverseLibrary.VoiceAccess {
        var a = UniverseLibrary.VoiceAccess()
        a.isRecorded = { id in CustomVoices.voice(id)?.kind == .recorded }
        a.designed = { id in
            guard let v = CustomVoices.voice(id), v.kind == .designed, let uuid = UUID(uuidString: id),
                  let clip = try? Data(contentsOf: CustomVoices.sampleURL(uuid)) else { return nil }
            let e = JSONEncoder(); e.dateEncodingStrategy = .iso8601
            guard let info = try? e.encode(v) else { return nil }
            return (info, clip)
        }
        return a
    }

    /// Designed voices that came with a universe become this phone's own voices, so its stories can speak in them.
    static func adopt(from u: UniverseMeta) {
        let folder = StoryStore.shared.seedDir(u).appendingPathComponent("voices", isDirectory: true)
        let files = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
        let d = JSONDecoder(); d.dateDecodingStrategy = .iso8601
        for info in files where info.pathExtension == "json" {
            guard let data = try? Data(contentsOf: info), var v = try? d.decode(CustomVoice.self, from: data),
                  v.kind == .designed, CustomVoices.voice(v.id.uuidString) == nil else { continue }
            let clip = info.deletingPathExtension().appendingPathExtension("wav")
            guard FileManager.default.fileExists(atPath: clip.path) else { continue }
            v.shareWithTable = nil
            v.fromTable = nil
            try? FileManager.default.createDirectory(at: CustomVoices.dir(v.id), withIntermediateDirectories: true)
            try? FileManager.default.copyItem(at: clip, to: CustomVoices.sampleURL(v.id))
            try? CustomVoices.save(v)
        }
    }
}

/// Curated universes bundled with the app (Resources/*.atworld), ours to give away under their license.
enum CuratedUniverses {
    static func bundled() -> [UniverseLibrary.Opened] {
        let urls: [URL] = (Bundle.main.urls(forResourcesWithExtension: UniverseManifest.fileExtension, subdirectory: nil) ?? []).map { $0 as URL }
        return urls.compactMap { url in (try? Data(contentsOf: url)).flatMap { try? UniverseLibrary.open($0) } }
            .sorted { $0.manifest.title < $1.manifest.title }
    }

    /// Bundled universes not on this phone yet, or newer than the copy here.
    static func offered(store: StoryStore = .shared) -> [UniverseLibrary.Opened] {
        let have = Dictionary(store.universes().compactMap { u in store.libraryInfo(for: u).map { ($0.manifest.id, $0.manifest.version) } },
                              uniquingKeysWith: { a, _ in a })
        return bundled().filter { o in (have[o.manifest.id] ?? 0) < o.manifest.version }
    }
}

/// A universe file someone is about to look at, for `.window(item:)`.
struct OpenedUniverse: Identifiable {
    let id = UUID()
    var opened: UniverseLibrary.Opened
    var curated = false
}

// MARK: Preview

/// What's in a universe file, before it's added: only the setting, never spoilers.
struct UniversePreviewView: View {
    let item: OpenedUniverse
    /// Called with the universe once it's on this phone, and whether to start a story in it now.
    var onDone: (UniverseMeta, Bool) -> Void = { _, _ in }
    @Environment(\.dismiss) private var dismiss
    @State private var installed: UniverseLibrary.Installed?
    @State private var problem: String?

    private var m: UniverseManifest { item.opened.manifest }
    private var existing: LibraryInfo? {
        StoryStore.shared.universes().compactMap { StoryStore.shared.libraryInfo(for: $0) }.first { $0.manifest.id == m.id }
    }

    var body: some View {
        NavigationStack {
            List {
                if let data = item.opened.cover, let image = UIImage(data: data) {
                    Section {
                        Image(uiImage: image).resizable().scaledToFit()
                            .clipShape(RoundedRectangle(cornerRadius: 12))
                            .accessibilityLabel("Cover of \(m.title)")
                    }
                }
                Section {
                    if !m.blurb.isEmpty { Text(m.blurb) }
                    LabeledContent("Made by", value: item.curated ? "Adventure Together" : (m.penName ?? "Not named"))
                    LabeledContent("Version", value: "\(m.version)")
                    LabeledContent("License", value: m.license.label)
                    if !m.basedOn.isEmpty {
                        LabeledContent("Based on", value: m.basedOn.map { $0.title + ($0.penName.map { " by \($0)" } ?? "") }.joined(separator: ", "))
                    }
                    if let w = m.whatsNew, !w.isEmpty { LabeledContent("What's new", value: w) }
                }
                if m.isFanWorld {
                    Section {
                        Label("Fan world, based on \(m.fanSources.joined(separator: ", "))", systemImage: "person.2.wave.2")
                    } footer: {
                        Text("Made by a fan, not by the owners of those universes. Share it with friends only, and never sell it.")
                    }
                }
                Section("Tone") {
                    ForEach(m.tone.lines, id: \.0) { LabeledContent($0.0, value: $0.1) }
                    if let c = m.ceiling { Label(c.label + ": every table here keeps to it", systemImage: "figure.and.child.holdinghands") }
                }
                Section("What's inside") {
                    count("Peoples and kinds", m.counts.kinds, m.highlights.kinds)
                    count("Houses and realms", m.highlights.houses.count, m.highlights.houses)
                    count("Places", m.counts.places, m.highlights.places)
                    count("Characters", m.counts.people, m.highlights.people)
                    count("Shared designs", m.counts.designs, m.highlights.designs)
                    if m.counts.pictures > 0 { LabeledContent("Pictures", value: "\(m.counts.pictures), painted already") }
                    if m.counts.voices > 0 { LabeledContent("Voices", value: "\(m.counts.voices)") }
                    if m.counts.sealed > 0 { Label("Plus some surprises only the DM sees", systemImage: "lock") }
                    if !m.highlights.style.isEmpty { LabeledContent("Art style", value: m.highlights.style) }
                }
                Section {
                    if let installed {
                        Button("Start a story here", systemImage: "sparkles") { finish(installed.universe, start: true) }
                        Button("Done", systemImage: "checkmark") { finish(installed.universe, start: false) }
                    } else if let have = existing, have.manifest.version >= m.version {
                        Text("You already have this universe (version \(have.manifest.version)).").foregroundStyle(.secondary)
                    } else {
                        Button(existing == nil ? "Add to my universes" : "Update to version \(m.version)", systemImage: "square.and.arrow.down") { install() }
                    }
                    if let problem { Text(problem).font(.footnote).foregroundStyle(.secondary) }
                } footer: {
                    if let installed, installed.updated {
                        Text("Updated. New stories start from this version; stories already under way keep their own copy.")
                    } else {
                        Text("Adding it makes a universe you can start stories in. Its pictures are ready, so nobody waits for painting.")
                    }
                }
            }
            .tourCard()                                // the shared universes tour, the first time (TourViews)
            .navigationTitle(m.title)
            .toolbar { Button("Close") { dismiss() } }
        }
        .onAppear { TourGuide.shared.trigger(.openedUniverse) }
        .onDisappear { TourGuide.shared.leave(.universes) }
    }

    @ViewBuilder private func count(_ label: String, _ n: Int, _ names: [String]) -> some View {
        if n > 0 || !names.isEmpty {
            VStack(alignment: .leading, spacing: 2) {
                LabeledContent(label, value: "\(max(n, names.count))")
                if !names.isEmpty { Text(names.joined(separator: ", ")).font(.caption).foregroundStyle(.secondary) }
            }
        }
    }

    private func install() {
        do {
            let result = try UniverseLibrary.install(item.opened, store: .shared, curated: item.curated)
            UniverseVoices.adopt(from: result.universe)
            installed = result
            problem = nil
        } catch {
            problem = error.localizedDescription
        }
    }

    private func finish(_ u: UniverseMeta, start: Bool) {
        onDone(u, start)
        dismiss()
    }
}

// MARK: Making a universe file

/// Makes a universe file from a story: what to include, what changed in play, who's a player, credit and tone.
struct ShareUniverseView: View {
    let story: StoryMeta
    @EnvironmentObject var settings: AppSettings
    @Environment(\.dismiss) private var dismiss
    @State private var options: UniverseLibrary.ExportOptions
    @State private var changed: [WorldEntry] = []
    @State private var changedHidden = 0
    @State private var players: [VisualEntry] = []
    @State private var preview: [UniverseLibrary.LeftOut] = []
    @State private var made: URL?
    @State private var problem: String?
    @State private var kidsOnly = false
    private let previous: LibraryInfo?

    init(story: StoryMeta) {
        self.story = story
        let store = StoryStore.shared
        let u = store.universe(story.universeID)
        previous = u.flatMap { store.libraryInfo(for: $0) }
        var o = UniverseLibrary.ExportOptions(title: u?.name ?? story.title)
        if let p = previous {
            o.blurb = p.manifest.blurb
            o.penName = p.manifest.penName
            o.tone = p.manifest.tone
            o.ceiling = p.manifest.ceiling
            if p.own { o.license = p.manifest.license }
        }
        _options = State(initialValue: o)
        _kidsOnly = State(initialValue: o.ceiling == .kidsOnly)
    }

    /// A universe that came from someone else and doesn't allow resharing.
    private var reshareBlocked: Bool { previous.map { !$0.own && !$0.manifest.license.allowsReshare } ?? false }

    var body: some View {
        NavigationStack {
            Form {
                if reshareBlocked {
                    Section {
                        Text("This universe's maker asked for it to be kept just for friends, so it can't be shared again from here.")
                    }
                } else {
                    nameSection
                    includeSection
                    if !changed.isEmpty || changedHidden > 0 { changedSection }
                    if !players.isEmpty { playersSection }
                    if !preview.isEmpty { privacySection }
                    creditSection
                    toneSection
                    makeSection
                }
            }
            .navigationTitle("Share universe")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { Button("Close") { dismiss() } }
            .task { load() }
        }
    }

    private var nameSection: some View {
        Section {
            TextField("Name", text: $options.title)
            TextField("What it's about (a line or two)", text: $options.blurb, axis: .vertical).lineLimit(2...5)
        } header: {
            Text("Universe")
        } footer: {
            Text("A universe file carries the setting: peoples, places, houses, designs, looks, voices and pictures. Never your story, your players or anything from a photo.")
        }
    }

    private var includeSection: some View {
        Section {
            Picker("DM secrets", selection: $options.secrets) {
                Text("Leave out").tag(UniverseManifest.SecretMode.settingOnly)
                Text("Seal for the DM").tag(UniverseManifest.SecretMode.sealed)
            }
            ForEach(UniverseManifest.PictureGroup.allCases) { g in
                Toggle(g.label, isOn: Binding(get: { options.pictures.contains(g) },
                                              set: { if $0 { options.pictures.insert(g) } else { options.pictures.remove(g) } }))
            }
        } header: {
            Text("What to include")
        } footer: {
            Text(options.secrets == .sealed
                 ? "Sealed secrets go only to the DM; the host never sees them. Sealed keeps secrets out of sight, not out of reach: someone determined could read the file."
                 : "Shared pictures mean everyone sees the same characters, kinds and places, and nobody waits for them to be painted. Story scenes are never shared.")
        }
    }

    private var changedSection: some View {
        Section {
            ForEach(changed) { e in
                Picker(e.name, selection: Binding(get: { options.changed[e.id] ?? .leaveOut }, set: { options.changed[e.id] = $0 })) {
                    ForEach(UniverseRules.ChangedChoice.allCases, id: \.self) { Text($0.label).tag($0) }
                }
            }
            if changedHidden > 0 {
                Text(changedHidden == 1 ? "1 entry you haven't discovered yet is left out."
                                        : "\(changedHidden) entries you haven't discovered yet are left out.")
                    .foregroundStyle(.secondary)
            }
        } header: {
            Text("Changed in your story")
        } footer: {
            Text("These changed during play (a death, a fall). Left out by default, so the next group isn't spoiled. Set back makes them as they began.")
        }
    }

    private var playersSection: some View {
        Section {
            ForEach(players) { p in
                Toggle("Include \(p.name) as a ready-made character", isOn: Binding(
                    get: { options.readyMade.contains(p.key) },
                    set: { if $0 { options.readyMade.insert(p.key) } else { options.readyMade.remove(p.key) }; refreshPreview() }))
            }
        } header: {
            Text("Player characters")
        } footer: {
            Text("Left out unless you include them. A ready-made character keeps their looks and dossier, nothing of the player.")
        }
    }

    private var privacySection: some View {
        Section {
            ForEach(preview) { Label($0.line, systemImage: "hand.raised") }
        } header: {
            Text("Left out for privacy")
        } footer: {
            Text("Anything drawn from a real person never leaves your phone.")
        }
    }

    private var creditSection: some View {
        Section("Credit") {
            TextField("Your pen name (optional)", text: Binding(get: { options.penName ?? "" }, set: { options.penName = $0 }))
            Picker("License", selection: $options.license) {
                ForEach([UniverseManifest.License.shareRemix, .shareAsIs, .friendsOnly], id: \.self) { Text($0.label).tag($0) }
            }
            if previous?.own == true {
                TextField("What's new in this version", text: Binding(get: { options.whatsNew ?? "" }, set: { options.whatsNew = $0 }))
            }
        }
    }

    private var toneSection: some View {
        Section {
            tonePicker("Violence", \.violence)
            tonePicker("Dark themes", \.dark)
            tonePicker("Romance", \.romance)
            tonePicker("Horror", \.horror)
            Toggle("Kids only", isOn: $kidsOnly)
        } header: {
            Text("Tone")
        } footer: {
            Text(kidsOnly ? "Every table in this universe keeps it suitable for young kids, and nobody can change that." : "Shown before anyone adds the universe.")
        }
    }

    private func tonePicker(_ label: String, _ key: WritableKeyPath<UniverseManifest.ToneLabels, Int>) -> some View {
        Picker(label, selection: Binding(get: { options.tone[keyPath: key] }, set: { options.tone[keyPath: key] = $0 })) {
            ForEach(0..<4) { Text(UniverseManifest.ToneLabels.levels[$0]).tag($0) }
        }
    }

    private var makeSection: some View {
        Section {
            if let made {
                ShareLink(item: made) { Label("Share the universe file", systemImage: "square.and.arrow.up") }
            } else {
                Button("Make the universe file", systemImage: "shippingbox") { make() }
                    .disabled(LibraryRules.cleanName(options.title) == nil)
            }
            if let problem { Text(problem).font(.footnote).foregroundStyle(.secondary) }
        } footer: {
            Text("Send it by AirDrop, Messages, Mail or Files. Opening it on another phone shows a preview first.")
        }
    }

    private func load() {
        let store = StoryStore.shared
        (changed, changedHidden) = UniverseRules.changedInPlay(store.world(for: story), base: store.baseCanon(for: story)?.world)
        let keys = UniverseLibrary.playerKeys(story: story, store: store)
        players = store.visualGuide(for: story).entries.filter { keys.contains($0.key) && $0.photo == nil }
        refreshPreview()
    }

    private func refreshPreview() {
        let store = StoryStore.shared
        var list = UniverseLibrary.exportGuide(store.visualGuide(for: story), players: UniverseLibrary.playerKeys(story: story, store: store),
                                               readyMade: options.readyMade, pictures: options.pictures).leftOut
        let names = Dictionary(store.visualGuide(for: story).entries.map { ($0.key, $0.name) }, uniquingKeysWith: { a, _ in a })
        let voices = UniverseVoices.access
        for (key, p) in store.voices(for: story) where p.engine == .custom && voices.isRecorded(p.voice) {
            list.append(.init(name: names[key] ?? key, reason: .recordedVoice))
        }
        preview = list
    }

    private func make() {
        options.ceiling = kidsOnly ? .kidsOnly : nil
        options.appVersion = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? ""
        do {
            let out = try UniverseLibrary.export(story: story, store: .shared, options: options, voices: UniverseVoices.access)
            StoryStore.shared.markExported(out.manifest, from: story)
            let safe = out.manifest.title.components(separatedBy: CharacterSet(charactersIn: "/\\:?%*|\"<>")).joined()
            let folder = FileManager.default.temporaryDirectory.appendingPathComponent("universe-\(UUID().uuidString)", isDirectory: true)
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let url = folder.appendingPathComponent("\(safe).\(UniverseManifest.fileExtension)")
            try out.data.write(to: url, options: .atomic)
            made = url
            problem = nil
        } catch {
            problem = error.localizedDescription
        }
    }
}
