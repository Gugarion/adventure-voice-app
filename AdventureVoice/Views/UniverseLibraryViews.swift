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
            guard let info = try? e.encode(v.untied) else { return nil }
            return (info, clip)
        }
        a.clipBytes = { id in
            guard let v = CustomVoices.voice(id), v.kind == .designed else { return 0 }
            return (try? CustomVoices.sampleURL(v.id).resourceValues(forKeys: [.fileSizeKey]))?.fileSize ?? 0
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
            v.madeFor = nil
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

    /// The bundled universes this phone can still add or update.
    static func offered(store: StoryStore = .shared) -> [UniverseLibrary.Opened] {
        let ours = bundled()
        for o in ours { UniverseLibrary.takeOver(o, store: store) }
        return ours.filter { UniverseLibrary.isOffered($0, store: store) }
    }
}

/// A universe file someone is about to look at, for `.window(item:)`.
struct OpenedUniverse: Identifiable {
    let id = UUID()
    var opened: UniverseLibrary.Opened
    var curated = false                              // came inside the app
    var plan: UniverseLibrary.Plan? = nil            // a sample's; otherwise worked out from what's on this phone

    var official: Bool { curated || opened.mark == .official }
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
    private var plan: UniverseLibrary.Plan { item.plan ?? UniverseLibrary.plan(for: item.opened, store: .shared, curated: item.curated) }
    private var maker: String {
        if item.official { return "Adventure Together" }
        return OfficialSeal.isOurName(m.penName) ? "Not named" : m.penName ?? "Not named"
    }
    /// What it was made from. Our name stands there only when the file is ours.
    private var ancestors: String {
        m.basedOn.map { a in
            guard let pen = a.penName, item.official || !OfficialSeal.isOurName(pen) else { return a.title }
            return "\(a.title) by \(pen)"
        }.joined(separator: ", ")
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
                    LabeledContent("Made by", value: maker)
                    LabeledContent("Update", value: "\(m.version)")
                    LabeledContent("License", value: m.license.label)
                    if !m.basedOn.isEmpty {
                        LabeledContent("Based on", value: ancestors)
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
                    count("Designs", m.counts.designs, m.highlights.designs)
                    if m.counts.pictures > 0 { LabeledContent("Pictures", value: "\(m.counts.pictures), painted already") }
                    if m.counts.voices > 0 { LabeledContent("Voices", value: "\(m.counts.voices)") }
                    if m.counts.sealed > 0 { Label("Plus some surprises only the DM sees", systemImage: "lock") }
                    if !m.highlights.style.isEmpty { LabeledContent("Art style", value: m.highlights.style) }
                }
                Section {
                    if let installed {
                        Button("Start a story here", systemImage: "sparkles") { finish(installed.universe, start: true) }
                        Button("Done", systemImage: "checkmark") { finish(installed.universe, start: false) }
                    } else {
                        offer(plan)
                    }
                    if let problem { Text(problem).font(.footnote).foregroundStyle(.secondary) }
                } footer: {
                    if let installed, installed.updated {
                        Text("Updated. New stories start from this update; stories already under way keep their own copy.")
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

    @ViewBuilder private func offer(_ plan: UniverseLibrary.Plan) -> some View {
        if plan.beside {
            Text("This file uses the id of one of our universes, but we didn't sign it. "
                 + (plan.universe == nil ? "It will be added as a separate universe." : "It's kept as a separate universe."))
        }
        switch plan.kind {
        case .add: Button("Add to my universes", systemImage: "square.and.arrow.down") { install() }
        case .update: Button("Get update \(m.version)", systemImage: "square.and.arrow.down") { install() }
        case .makeOfficial:
            Text("The copy you have isn't the official one. Adding this makes it official. Your stories in it stay.")
            Button("Add the official one", systemImage: "square.and.arrow.down") { install() }
        case .same, .older: Text("You already have this universe (update \(plan.have ?? m.version)).").foregroundStyle(.secondary)
        case .yours: Text("You made this one, so it stays as it is.").foregroundStyle(.secondary)
        }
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
    @State private var choices = UniverseLibrary.Choices()
    @State private var preview: [UniverseLibrary.LeftOut] = []
    @State private var made: URL?
    @State private var problem: String?
    @State private var kidsOnly = false
    private let previous: LibraryInfo?

    init(story: StoryMeta) {
        self.story = story
        let store = StoryStore.shared
        previous = store.universe(story.universeID).flatMap { store.libraryInfo(for: $0) }
        let o = UniverseLibrary.options(for: story, store: store)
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
                    ChangedInPlaySection(choices: choices, options: $options)
                    ReadyMadeSection(choices: choices, options: $options)
                    LeftOutSection(leftOut: preview)
                    creditSection
                    toneSection
                    makeSection
                }
            }
            .navigationTitle("Share universe")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { Button("Close") { dismiss() } }
            .task { load() }
            .onChange(of: options.readyMade) { refreshPreview() }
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

    private var creditSection: some View {
        Section("Credit") {
            TextField("Your pen name (optional)", text: Binding(get: { options.penName ?? "" }, set: { options.penName = $0 }))
            if OfficialSeal.isOurName(options.penName) { Text(UniverseLibrary.ourNameNotice).font(.footnote).foregroundStyle(.secondary) }
            Picker("License", selection: $options.license) {
                ForEach([UniverseManifest.License.shareRemix, .shareAsIs, .friendsOnly], id: \.self) { Text($0.label).tag($0) }
            }
            if let previous, previous.own, previous.unshared != true {
                TextField("What's new in this update", text: Binding(get: { options.whatsNew ?? "" }, set: { options.whatsNew = $0 }))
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
                    .disabled(LibraryRules.cleanName(options.title) == nil || OfficialSeal.isOurName(options.penName))
            }
            if let problem { Text(problem).font(.footnote).foregroundStyle(.secondary) }
        } footer: {
            Text("Send it by AirDrop, Messages, Mail or Files. Opening it on another phone shows a preview first.")
        }
    }

    private func load() {
        choices = UniverseLibrary.choices(in: story, store: .shared)
        refreshPreview()
    }

    private func refreshPreview() {
        preview = (try? UniverseLibrary.contents(of: story, store: .shared, options: options, voices: UniverseVoices.access))?.leftOut ?? []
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
