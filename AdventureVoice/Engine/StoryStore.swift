import Foundation

struct StoryMeta: Codable, Identifiable, Hashable {
    var id = UUID()
    var title: String
    var chapter = 1
    var chapterComplete = false
    var created = Date()
    var updated = Date()
    // Added in v0.4 (optional so older saved stories still load)
    var universeID: UUID?
    var universeSummary: String?      // the DM's spoiler-free summary for other stories in the universe
    var openingNote: String?          // extra words for the first "Begin Chapter 1" (e.g. quick start)
    var contextTokens: Int?           // how big this chapter's conversation was at the last turn, in tokens
    var narratorVoice: VoiceProfile?  // this story's own narrator; nil uses the default from Settings
    var lobby: Bool?                  // started with friends: waits in the lobby until the host starts it
    var inSessionZero: Bool?          // the setup talk is still going (SessionZero), for Home's line; nil once the story begins
}

/// A shared world that several stories (and series) can live in.
struct UniverseMeta: Codable, Identifiable, Hashable {
    var id = UUID()
    var name: String
    var created = Date()
    var updated = Date()
}

struct VisualEntry: Codable, Identifiable, Hashable {
    var key: String
    var kind: String
    var name: String
    var look: String
    /// File name (in the story's art folder) of an illustration the player picked as this entry's reference.
    var referenceImage: String?
    /// How a speaking character sounds, from the DM ("female, 40s, low and gravelly, Scottish").
    var voice: String?
    /// True when the reference picture is a reference sheet drawn on the PC (rather than a picked scene).
    var sheet: Bool? = nil
    /// A player's photo the character is drawn from (file in the art folder; stays on this phone).
    var photo: String? = nil
    /// Read only when an older story is opened: the chapter its last look change started and the looks before
    /// it. DossierMigration turns them into the anchor and restated layers and empties them.
    var since: Int? = nil
    var earlier: [LegacyLookEra]? = nil
    /// The designs the anchor showed, when an older story's look change also changed them.
    var anchorShares: [SharedUse]? = nil
    /// The key of this character's kind (a made-up people or species), whose shared look goes in front of theirs.
    var species: String? = nil
    /// How this character's reaction faces are drawn, when the DM has written it (Core/FaceRecipe.swift).
    var face: FaceRecipe? = nil
    /// The shared designs this entry wears or uses (a house sigil, a uniform, a building style), with where.
    var shares: [SharedUse]? = nil
    /// For a shared design: what it is (SharedDesignRules.Form), which decides how pictures show it.
    var form: String? = nil
    /// The dossier (Core/Dossier.swift): the look as first met, split into named traits (`look` is their text),
    /// the moment the story first showed it, the in-world year it was born, and its changes over time.
    var traits: [LookTrait]? = nil
    var firstMet: StoryMoment? = nil
    var born: Int? = nil
    var layers: [LookLayer]? = nil
    /// For a kind: its card (source, must-show traits, life stages, forms, rules, open questions).
    var card: KindCard? = nil
    /// For a shared design: who wears it among those linked through the world record ("serves", "member").
    var wornBy: [String]? = nil
    /// For a place: exterior, interior, landscape or settlement (PlaceRules.Setting).
    var setting: String? = nil
    /// Pictures of what this kind, building style or land looks like (Core/PlateRules.swift), one per role.
    var plates: [Plate]? = nil
    /// The body traits (BodyFacts.keys) nobody stated: filled in by the app, or an age from a shared file. Nil for
    /// a character from before the app filled them.
    var guessed: [String]? = nil
    /// The storyteller keeps their true age hidden: the look shows only how old they seem.
    var ageHidden: Bool? = nil
    /// The story once had them as a child and a correction took that away: no confirmation makes an adult's age count.
    var wasChild: Bool? = nil
    /// The pictures the host approved, each for the look it had then (Core/PictureMarks.swift).
    var approved: [PictureMark]? = nil
    var id: String { key }

    /// How this looks at a moment (Core/Dossier.swift): its anchor with the layers in effect then, and the
    /// reference picture to paint from (a layer's own sheet, or the anchor's). `card` and `clock` age a member
    /// of a kind; `viewer` leaves out an illusion that character sees through.
    func resolved(at m: StoryMoment, card: KindCard? = nil, clock: StoryClock? = nil, viewer: String? = nil,
                  without: Set<String> = []) -> ResolvedLook {
        DossierRules.resolve(anchor: anchorTraits, layers: layers ?? [], at: m, card: card, born: born, clock: clock, viewer: viewer, without: without)
    }

    /// The anchor as traits: the saved ones, or the whole look as one trait while it's still written as prose.
    var anchorTraits: [LookTrait] {
        if let traits, !traits.isEmpty { return traits }
        return look.isEmpty ? [] : [LookTrait(key: "look", text: look)]
    }

    /// The reference picture for a resolved look: the layer's own sheet when it has one, else the anchor's.
    func referenceImage(for r: ResolvedLook) -> String? {
        guard let id = r.sheetLayer else { return referenceImage }
        return layers?.first { $0.id == id }?.sheet ?? (r.replacedBy == nil ? referenceImage : nil)
    }

    /// An older story's later looks, oldest first.
    private var restatedLooks: [LookLayer] { (layers ?? []).filter { $0.paint == .restated }.sorted { $0.start < $1.start } }

    /// The shared designs in effect at a moment. `shares` are the newest look's, so what's put on or taken off shows
    /// from there on; an earlier look from an older story keeps the designs it had.
    func sharesAt(_ m: StoryMoment) -> [SharedUse] {
        let restated = restatedLooks
        if let r = restated.last(where: { $0.applies(at: m) }) {
            return (r.id == restated.last?.id ? shares : r.shares ?? shares) ?? []
        }
        if let first = restated.first, m < first.start, let s = anchorShares { return s }
        return shares ?? []
    }

    /// The designs only its earlier looks may show.
    var earlierShares: [SharedUse] { (anchorShares ?? []) + restatedLooks.dropLast().flatMap { $0.shares ?? [] } }
}

/// A picture asked for and not in yet, kept with the story until it arrives.
struct PendingArt: Codable, Hashable, Identifiable {
    var id = UUID()
    var promptID: String?         // ComfyUI's job id, once the PC has it
    var sent: Date? = nil          // when the PC took it, so the stats can tell waiting from painting
    var sentTo: String? = nil      // which address took it (PCReachRules.mark), in case the PC's address changes
    var tag = String(UUID().uuidString.prefix(8)).lowercased()   // part of the picture's file name on the PC
    var created = Date()
    // A scene's picture
    var chapter: Int?
    var turn: Int?
    var scene: String?
    var cast: [String]?
    var place: String?
    var shot: String? = nil
    var focus: [String]? = nil
    var view: String? = nil
    // Or a reference sheet
    var key: String?
    var look: String?
    /// For a change's own sheet: the layer's id on the entry `key` (Core/Dossier.swift).
    var layer: String? = nil
    // Or the picture for a world entry, by its id (`scene` holds its name)
    var world: String? = nil
    /// True when it redraws an older picture after a look or the art style changed.
    var redraw: Bool? = nil
    // A sheet the host compares before it's used (SheetFixes.swift): the edit and the picture it starts from
    // (nil for a repaint from scratch), what the player asked so far, and the look to save with it.
    var fix: String? = nil
    var base: String? = nil
    var draft: Bool? = nil
    var changes: [String]? = nil
    var newLook: String? = nil
    /// A plate for the entry `key` (Core/PlateRules.swift) instead of its sheet.
    var plate: Plate.Role? = nil
    /// How many times this picture was painted again because it failed the check (PictureCheckRules).
    var repaints: Int? = nil
    /// A mark of the words, art style and pictures a sheet was last painted from (FailedSheets.swift), so a change
    /// made meanwhile shows.
    var paintedFrom: String? = nil
    /// A view plate: where it is seen from ("from the north hill"), and the kept scene it is made from ("Keep as
    /// a view"), else it is painted from the place sheet.
    var viewLabel: String? = nil
    var fromPicture: String? = nil

    var label: String {
        if plate != nil { return "Plate" }
        return key != nil ? (fix != nil ? "Sheet fix" : "Reference sheet") : world != nil ? "Lore: \(scene ?? "")" : (scene.map(SceneShotRules.plain) ?? "A scene")
    }

    /// A scene's picture to paint.
    init(chapter: Int, turn: Int, scene line: SceneLine, redraw: Bool? = nil) {
        self.chapter = chapter
        self.turn = turn
        scene = line.scene
        cast = line.cast
        place = line.place
        shot = line.shot
        focus = line.focus
        view = line.view
        self.redraw = redraw
    }

    init(key: String? = nil, look: String? = nil, scene: String? = nil) {
        self.key = key
        self.look = look
        self.scene = scene
    }

    /// A sheet for the host to compare: a fix (`fix` from `base`) or a repaint from scratch.
    init(key: String, look: String, fix: String? = nil, base: String? = nil, draft: Bool, changes: [String], newLook: String) {
        self.key = key
        self.look = look
        self.fix = fix
        self.base = base
        self.draft = draft
        self.changes = changes
        self.newLook = newLook
    }

    var sceneLine: SceneLine {
        SceneLine(scene: scene ?? "", cast: cast ?? [], place: place, shot: shot, focus: focus ?? [], view: view)
    }
}

struct VisualGuide: Codable, Hashable {
    var style = ""
    var entries: [VisualEntry] = []
    /// The in-world calendar (Core/Dossier.swift), which ages characters by their kind's life stages.
    var clock: StoryClock? = nil

    init(style: String = "", entries: [VisualEntry] = [], clock: StoryClock? = nil) {
        self.style = style
        self.entries = entries
        self.clock = clock
    }

    func entry(_ key: String) -> VisualEntry? { entries.first { $0.key == key } }

    /// The kind (people or species) an entry belongs to, if it has one in the guide.
    func kind(of e: VisualEntry) -> VisualEntry? {
        guard let key = e.species, key != e.key, let k = entry(key), k.kind == KindRules.kind else { return nil }
        return k
    }

    /// An entry's look for pictures at a moment (nil: as first met, for its anchor sheet): its dossier resolved
    /// then (Core/Dossier.swift), with its kind's shared look in front unless a layer replaced the body
    /// (KindRules), the shared designs after it unless a layer took them off (its own, its kind's, then those it
    /// inherits through the world record's links: a knight of a house wears the house livery), and changes that
    /// sit on top last. Reaction faces leave the designs out (`designs: false`): a sigil there lands on the face.
    /// `ownSheet`: for their own reference sheet from words, the only picture whose words name a known adult's chest.
    /// `fromPhoto`: a photo shows the body, so what the app guessed about it stays out. A character's weight always
    /// does: the build says what a picture needs.
    func pictureLook(_ e: VisualEntry, at m: StoryMoment? = nil, world: World? = nil, designs: Bool = true,
                     viewer: String? = nil, ownSheet: Bool = false, fromPhoto: Bool = false) -> String {
        let k = kind(of: e)
        let r = resolved(e, at: m, viewer: viewer, without: Set(fromPhoto ? e.guessed ?? [] : []).union(e.kind == "character" ? ["weight"] : []))
        let own = e.kind == KindRules.kind ? KindRules.ownSheetLook(r.look, kindName: e.name)   // the kind's own sheet
            : e.kind == "character" ? BodyFacts.spoken(BodyFacts.unweighed(r.look)) : r.look
        let withKind = r.replacedBy == nil ? (k.map { KindRules.look(own, kindName: $0.name, kindLook: $0.look) } ?? own) : own
        var lines: [String] = []
        if designs, r.showsDesigns {
            let at = m ?? e.firstMet ?? StoryMoment(chapter: 1)
            let found = SharedDesignRules.designs(own: e.sharesAt(at), kind: k?.sharesAt(at) ?? [], entry: e.key) { key in
                guard let d = design(key) else { return nil }
                return (d.resolved(at: at).look, SharedDesignRules.Form(d.form))
            }
            let taken = Set(found.map { $0.form })
            let inherited = inheritedDesigns(e, world: world).filter { !taken.contains($0.form) }
            lines = [SharedDesignRules.look(withKind, designs: found + inherited, entryKind: e.kind)]
        } else {
            lines = [withKind]
        }
        if ownSheet, !fromPhoto, let chest = r.chest.flatMap({ BodyFacts.chestWords([$0]) }),
           AdultLooks.isKnownAdult(person(e, look: withKind, at: m)) {
            lines[0] += (lines[0].hasSuffix(".") ? " " : ". ") + chest
        }
        let text = DossierRules.pictureText(ResolvedLook(look: lines[0], onTop: r.onTop, showsDesigns: false), designs: [])
        return e.kind == "character" && !AdultLooks.isKnownAdult(person(e, look: withKind, at: m)) ? BodyFacts.plain(text) : text
    }

    /// What the story knows of a character at a moment, for AdultLooks. An age only a change gives, to someone first
    /// met without one, counts as guessed too.
    func person(_ e: VisualEntry, look: String, at m: StoryMoment?) -> AdultLooks.Person {
        let first = resolved(e, at: nil).look
        let known = e.born != nil || AdultLooks.ageIsKnown(.init(key: e.key, look: first, voice: e.voice))
        // As first met, someone has the age of that moment: a year of birth counts for their own sheet too.
        return .init(key: e.key, look: look, voice: e.voice, age: resolved(e, at: m ?? e.firstMet ?? StoryMoment(chapter: 1)).age,
                     ageGuessed: e.ageHidden == true || e.wasChild == true || e.guessed?.contains("age") == true || !known)
    }

    /// An entry's dossier resolved at a moment, aged by its kind's life stages on the story clock. Nil moment:
    /// the anchor as first met.
    func resolved(_ e: VisualEntry, at m: StoryMoment?, viewer: String? = nil, without: Set<String> = []) -> ResolvedLook {
        guard let m else { return DossierRules.resolve(anchor: e.anchorTraits, layers: [], at: e.firstMet ?? StoryMoment(chapter: 1), without: without) }
        return e.resolved(at: m, card: kind(of: e)?.card, clock: clock, viewer: viewer, without: without)
    }

    /// The designs an entry takes on through the world record (what it serves, belongs to or rules), each form
    /// once and nearest first, as (look, form, nil). Designs it or its kind link directly are left to the caller.
    func inheritedDesigns(_ e: VisualEntry, world: World?) -> [(look: String, form: SharedDesignRules.Form, on: String?)] {
        guard let world, world.entry(e.key) != nil else { return [] }
        return WorldRules.designs(for: e.key, in: world, wornBy: { design($0)?.wornBy }).compactMap { use in
            guard let d = design(use.design), d.key != e.key, !(e.shares ?? []).contains(where: { $0.key == d.key }) else { return nil }
            return (d.look, SharedDesignRules.Form(d.form), nil)
        }
    }

    /// A shared design by key.
    func design(_ key: String) -> VisualEntry? {
        entry(key).flatMap { $0.kind == SharedDesignRules.kind ? $0 : nil }
    }

    /// The shared designs an entry shows now (its kind's first), each with where it's shown.
    func designUses(_ e: VisualEntry) -> [(design: VisualEntry, on: String?)] {
        SharedDesignRules.merged(kind: kind(of: e)?.shares ?? [], own: e.shares ?? []).compactMap { use in
            guard use.key != e.key, let d = design(use.key) else { return nil }
            return (d, use.on)
        }
    }

    /// Whether an entry shows a design, itself or through its kind, in any of its looks.
    func shows(_ e: VisualEntry, design key: String) -> Bool {
        ((e.shares ?? []) + e.earlierShares + (kind(of: e)?.shares ?? [])).contains { $0.key == key }
    }

    /// The entries that show a design.
    func users(of key: String) -> [VisualEntry] {
        entries.filter { $0.key != key && shows($0, design: key) }
    }

    /// The designs a name's page lists: what its look shows (its kind's first), then what its world entry flies,
    /// wears or is built in. Each once, and only those among the looks the reader may see.
    func pageDesigns(look: VisualEntry?, entry: WorldEntry?, among visible: [VisualEntry]) -> [VisualEntry] {
        var keys = look.map { designUses($0).map(\.design.key) } ?? []
        for l in entry?.links ?? [] where l.rel.isDesign && !l.isPrivate && !keys.contains(l.to) { keys.append(l.to) }
        return keys.compactMap { key in visible.first { $0.key == key && $0.kind == SharedDesignRules.kind } }
    }

    /// The designs nothing shows now, neither a look nor a world entry. One that only something hidden shows isn't
    /// among them: listing it would give the hidden thing away.
    func looseDesigns(in world: World, among visible: [VisualEntry]) -> [VisualEntry] {
        let holding = world.entries.filter { !$0.isRetired || !($0.common || $0.tableKnows) }
        let linked = Set(holding.flatMap(\.links).filter(\.rel.isDesign).map(\.to))
        let shown = Set(entries.flatMap { designUses($0).map(\.design.key) })
        return visible.filter { $0.kind == SharedDesignRules.kind && !linked.contains($0.key) && !shown.contains($0.key) }
    }
}

struct Illustration: Codable, Identifiable, Hashable {
    var id = UUID()
    var chapter: Int
    var turn: Int                 // index of the DM turn within the chapter
    var scene: String             // the scene description it was drawn from
    var cast: [String]
    var place: String?
    var shot: String? = nil
    var focus: [String] = []
    var view: String? = nil
    var file: String
    var backend: String
    var created = Date()
    var chosen = false            // the one kept for that turn in the timeline
    var draft: Bool? = nil        // a new painting waiting beside the one in use (RepaintRules)

    var sceneLine: SceneLine { SceneLine(scene: scene, cast: cast, place: place, shot: shot, focus: focus, view: view) }
}

/// All story data lives in the app's private Application Support folder, which isn't visible in the
/// Files app, so the bible (and its DM Vault) is never browsable on the phone.
final class StoryStore {
    static let shared = StoryStore()
    let root: URL
    private let fm = FileManager.default

    /// `root` is where stories are kept. The app uses its own Application Support folder; a test or another
    /// kind of device passes a folder of its own.
    init(root: URL? = nil) {
        self.root = root ?? FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Stories", isDirectory: true)
        try? fm.createDirectory(at: self.root, withIntermediateDirectories: true)
        checkFormat()
        finishInstalls()
    }

    /// The same stories, only to be looked at: a file that can't be read stays where it is, for the story that owns it
    /// to find.
    init(lookingAt other: StoryStore) {
        root = other.root
        onlyLooks = true
    }

    private var onlyLooks = false

    // MARK: Save format and problems

    /// The version of the saved files. Raise it when a change means older copies of the app can't read them.
    static let formatVersion = 2
    var formatURL: URL { root.appendingPathComponent("format.json") }
    /// True when the stories were saved by a newer copy of the app than this one.
    private(set) var savedByNewerApp = false

    private func checkFormat() {
        struct Format: Codable { var version: Int }
        if let data = try? Data(contentsOf: formatURL), let f = try? JSONDecoder().decode(Format.self, from: data) {
            savedByNewerApp = f.version > Self.formatVersion
            if f.version >= Self.formatVersion { return }
        }
        try? JSONEncoder().encode(Format(version: Self.formatVersion)).write(to: formatURL, options: .atomic)
    }

    /// Something couldn't be read or saved. The app shows it; nothing is thrown away silently.
    var onProblem: ((String) -> Void)?
    private(set) var problems: [String] = []
    private var lastProblem: (text: String, at: Date)?

    /// Home reads stories off the main thread, so a problem can be found on either.
    private let problemLock = NSLock()

    func report(_ text: String) {
        problemLock.lock()
        defer { problemLock.unlock() }
        if let last = lastProblem, last.text == text, Date().timeIntervalSince(last.at) < 30 { return }
        lastProblem = (text, Date())
        problems = Array((problems + [text]).suffix(20))
        print("StoryStore: \(text)")
        if Thread.isMainThread { onProblem?(text) } else { DispatchQueue.main.async { self.onProblem?(text) } }
    }

    /// A file that couldn't be read is kept beside the original as name.bad-<time>, so a fresh save
    /// doesn't overwrite it and it can still be recovered.
    func setAside(_ url: URL, copy: Bool = false) {
        guard !onlyLooks else { return }
        let stamp = ISO8601DateFormatter().string(from: Date()).replacingOccurrences(of: ":", with: "-")
        let bad = url.deletingLastPathComponent().appendingPathComponent(url.lastPathComponent + ".bad-" + stamp)
        do {
            if copy { try fm.copyItem(at: url, to: bad) } else { try fm.moveItem(at: url, to: bad) }
            report("\(url.lastPathComponent) couldn't be read, so it was kept aside as \(bad.lastPathComponent).")
        } catch {
            report("\(url.lastPathComponent) couldn't be read: \(error.localizedDescription)")
        }
    }

    /// Writes text, reporting a failure instead of ignoring it.
    func writeText(_ text: String, to url: URL) {
        do {
            try fm.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try text.write(to: url, atomically: true, encoding: .utf8)
        } catch {
            report("Couldn't save \(url.lastPathComponent): \(error.localizedDescription)")
        }
    }

    lazy var universeRoot: URL = {
        let u = root.deletingLastPathComponent().appendingPathComponent("Universes", isDirectory: true)
        try? fm.createDirectory(at: u, withIntermediateDirectories: true)
        return u
    }()

    func dir(_ s: StoryMeta) -> URL { root.appendingPathComponent(s.id.uuidString, isDirectory: true) }
    func artDir(_ s: StoryMeta) -> URL { dir(s).appendingPathComponent("art", isDirectory: true) }

    // MARK: Stories

    func stories() -> [StoryMeta] {
        let dirs = (try? fm.contentsOfDirectory(at: root, includingPropertiesForKeys: nil)) ?? []
        return dirs.compactMap { read(StoryMeta.self, $0.appendingPathComponent("meta.json")) }
            .sorted { $0.updated > $1.updated }
    }

    /// A story from a text file, named by its first heading or else by the file. Windows line endings are made plain
    /// first: Swift reads "\r\n" as one character, so the whole file would count as its first line. A mark some
    /// Windows apps put in front of the text goes too, and a Vault's headings are never the name.
    @discardableResult
    func importStory(_ raw: String, fileName: String) -> StoryMeta {
        let marked = raw.unicodeScalars.first?.value == 0xFEFF
        let text = String(String.UnicodeScalarView(raw.unicodeScalars.dropFirst(marked ? 1 : 0)))
            .replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n")
        let heading = NotesSections.withoutVaults(text).split(separator: "\n").first { $0.hasPrefix("#") }
        return createStory(title: heading.map { $0.trimmingCharacters(in: CharacterSet(charactersIn: "# ")) } ?? fileName, bible: text)
    }

    @discardableResult
    func createStory(title: String, bible: String, universe: UniverseMeta? = nil, era: String? = nil, openingNote: String? = nil) -> StoryMeta {
        var s = StoryMeta(title: title)
        s.universeID = universe?.id
        s.openingNote = openingNote
        s.inSessionZero = bible.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? true : nil
        try? fm.createDirectory(at: artDir(s), withIntermediateDirectories: true)
        try? fm.createDirectory(at: dir(s).appendingPathComponent("chapters"), withIntermediateDirectories: true)
        try? fm.createDirectory(at: dir(s).appendingPathComponent("bible-history"), withIntermediateDirectories: true)
        save(s)
        saveBible(bible, for: s)
        // A new story in a universe begins with the universe's seed at the chosen era: its world, looks, voices and
        // pictures (Engine/StoryPlanting.swift). Without a seed it has the universe's notes only.
        if let universe { plant(universe, in: s, era: era) }
        return s
    }

    /// `played` moves the story to the front of Home. A new name or universe doesn't.
    func save(_ s: StoryMeta, played: Bool = true) {
        var s = s
        if played { s.updated = Date() }
        write(s, dir(s).appendingPathComponent("meta.json"))
    }

    func delete(_ s: StoryMeta) { try? fm.removeItem(at: dir(s)) }

    func stories(in universe: UniverseMeta?) -> [StoryMeta] {
        stories().filter { $0.universeID == universe?.id }
    }

    // MARK: Universes (their bibles contain a Universe Vault: never shown in full)

    func dir(_ u: UniverseMeta) -> URL { universeRoot.appendingPathComponent(u.id.uuidString, isDirectory: true) }

    func universes() -> [UniverseMeta] {
        let dirs = (try? fm.contentsOfDirectory(at: universeRoot, includingPropertiesForKeys: nil)) ?? []
        return dirs.filter { !$0.lastPathComponent.hasPrefix(".") }      // one still being installed
            .compactMap { read(UniverseMeta.self, $0.appendingPathComponent("universe.json")) }
            .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    func universe(_ id: UUID?) -> UniverseMeta? {
        guard let id else { return nil }
        return read(UniverseMeta.self, universeRoot.appendingPathComponent("\(id.uuidString)/universe.json"))
    }

    @discardableResult
    func createUniverse(name: String) -> UniverseMeta {
        let u = UniverseMeta(name: name)
        try? fm.createDirectory(at: dir(u).appendingPathComponent("history"), withIntermediateDirectories: true)
        save(u)
        return u
    }

    func save(_ u: UniverseMeta) {
        var u = u
        u.updated = Date()
        write(u, dir(u).appendingPathComponent("universe.json"))
    }

    /// Deletes the universe. Its stories are kept and become standalone, with their looks and pictures; what they noted
    /// down to take its updates goes.
    func delete(_ u: UniverseMeta) {
        for var s in stories() {
            if s.universeID == u.id || savedPlanting(for: s)?.universe == u.id { keepOrigins(of: s) }
            // A story moved away since still has what this universe gave it, and one moved here has another's.
            if (savedPlanting(for: s)?.universe ?? s.universeID) == u.id { forgetPlanting(for: s) }
            guard s.universeID == u.id else { continue }
            s.universeID = nil
            save(s, played: false)
        }
        try? fm.removeItem(at: dir(u))
    }

    func universeBible(_ u: UniverseMeta) -> String {
        (try? String(contentsOf: dir(u).appendingPathComponent("universe-bible.md"), encoding: .utf8)) ?? ""
    }

    func saveUniverseBible(_ text: String, for u: UniverseMeta) {
        let url = dir(u).appendingPathComponent("universe-bible.md")
        if fm.fileExists(atPath: url.path) {
            let stamp = ISO8601DateFormatter().string(from: Date()).replacingOccurrences(of: ":", with: "-")
            try? fm.createDirectory(at: dir(u).appendingPathComponent("history"), withIntermediateDirectories: true)
            try? fm.copyItem(at: url, to: dir(u).appendingPathComponent("history/\(stamp).md"))
            pruneHistory(dir(u).appendingPathComponent("history"))
        }
        writeText(text, to: url)
        save(u)
    }

    /// What the DM sees about a universe: its bible plus spoiler-free summaries of its other stories.
    func universeContext(for story: StoryMeta) -> String? {
        guard let u = universe(story.universeID) else { return nil }
        let bible = universeNotes(u, for: story).trimmingCharacters(in: .whitespacesAndNewlines)
        var text = "# Universe: \(u.name)\n\n"
        if let rule = ceiling(of: u)?.dmRule { text += "**Limit for this universe:** \(rule)\n\n" }
        text += bible.isEmpty ? "(The universe bible is empty: this is a new universe. Build it during session zero.)" : bible
        // The bible covers all of the universe's history; the story stands at one point of it.
        let timeline = timeline(for: u)
        let now = storyTime(of: story, in: u, timeline: timeline)
        if let era = now {
            text += "\n\n## When this story takes place\n**\(era.title).** \(era.summary)\nThe world entries and looks are already as they stand then. Anything the universe's history places later hasn't happened yet: never treat it as past or known. The same goes for other stories marked as later."
        }
        func when(_ other: StoryMeta) -> String {
            guard let now, let then = storyTime(of: other, in: u, timeline: timeline) else { return "" }
            let place = then.order == now.order ? "the same time as this story" : then.order < now.order ? "earlier than this story" : "later than this story"
            return "\(then.title), \(place), "
        }
        let others = stories(in: u).filter { $0.id != story.id }.sorted { $0.created < $1.created }
        text += "\n\n## Other stories in this universe\n"
        if others.isEmpty { text += "(none yet: this is the first story here)" }
        for o in others {
            let summary = o.universeSummary?.trimmingCharacters(in: .whitespacesAndNewlines)
            text += "\n- \(o.title) (" + when(o) + "chapter \(o.chapter)): " + ((summary?.isEmpty == false) ? summary! : "no summary yet.")
        }
        return text
    }

    // MARK: Bible (contains spoilers: never shown in full)

    func bible(for s: StoryMeta) -> String {
        (try? String(contentsOf: dir(s).appendingPathComponent("bible.md"), encoding: .utf8)) ?? ""
    }

    func saveBible(_ text: String, for s: StoryMeta) {
        let url = dir(s).appendingPathComponent("bible.md")
        if fm.fileExists(atPath: url.path) {      // keep every earlier version, in case a save goes wrong
            let stamp = ISO8601DateFormatter().string(from: Date()).replacingOccurrences(of: ":", with: "-")
            let backup = dir(s).appendingPathComponent("bible-history/\(stamp).md")
            try? fm.createDirectory(at: backup.deletingLastPathComponent(), withIntermediateDirectories: true)
            try? fm.copyItem(at: url, to: backup)
            pruneHistory(backup.deletingLastPathComponent())
        }
        writeText(text, to: url)
    }

    /// The bible with the DM Vault section cut out (Story so far reads only its allowed sections).
    static func playerView(of bible: String) -> String { StoryText.playerView(of: bible) }

    // MARK: Chapters (the whole conversation with the DM, so a chapter resumes exactly)
    //
    // Saved in the app's own shape (DMConversation.swift) as chN-conversation.json. Before 2.0 a chapter was
    // saved in Anthropic's shape as chN.json. That file is read, through the Claude
    // adapter, until the chapter is first saved again; it is never written or deleted: it stays as it was, so nothing of an old story can be lost,
    // and an older copy of the app on another device still finds its own file.

    private func conversationURL(_ s: StoryMeta, _ chapter: Int) -> URL {
        dir(s).appendingPathComponent("chapters/ch\(chapter)-conversation.json")
    }

    func messages(for s: StoryMeta, chapter: Int) -> [DMMessage] {
        let url = conversationURL(s, chapter)
        if fm.fileExists(atPath: url.path) { return read([DMMessage].self, url) ?? [] }
        return (olderMessages(for: s, chapter: chapter) ?? []).compactMap(ClaudeWire.storedMessage)
    }

    func saveMessages(_ m: [DMMessage], for s: StoryMeta, chapter: Int) {
        write(m, conversationURL(s, chapter))
    }

    /// A chapter as saved before 2.0, in Anthropic's shape, if there is one. Restore points made then
    /// fingerprinted these messages (RewindRules.matches).
    func olderMessages(for s: StoryMeta, chapter: Int) -> [JSON]? {
        let url = dir(s).appendingPathComponent("chapters/ch\(chapter).json")
        guard fm.fileExists(atPath: url.path) else { return nil }
        return read([JSON].self, url)
    }

    // MARK: Visual guide (no spoilers; the player can read and edit it)

    func visualGuide(for s: StoryMeta) -> VisualGuide {
        read(VisualGuide.self, dir(s).appendingPathComponent("visual.json")) ?? VisualGuide()
    }

    func saveVisualGuide(_ g: VisualGuide, for s: StoryMeta) {
        write(g, dir(s).appendingPathComponent("visual.json"))
    }

    // MARK: The host's notes for the DM (the world record is in WorldStore.swift)

    /// Every pronunciation that applies to a story: its own, its universe's, and the ones for every story,
    /// each marked with where it's kept.
    func pronunciations(for s: StoryMeta) -> [Pronunciation] {
        func load(_ url: URL, _ scope: Pronunciation.Scope) -> [Pronunciation] {
            (loadList(Pronunciation.self, url) ?? []).map { var p = $0; p.scope = scope; return p }
        }
        var all = load(dir(s).appendingPathComponent("pronunciations.json"), .story)
        if let u = universe(s.universeID) { all += load(dir(u).appendingPathComponent("pronunciations.json"), .universe) }
        all += load(globalPronunciationsURL, .everywhere)
        return all
    }

    /// Saves each entry where it belongs: with the story, its universe, or for every story.
    /// Names saved with a story before pronunciations had a scope move to its universe, once.
    func moveOldPronunciations(for s: StoryMeta) {
        let moved = "pronunciations.toUniverse.\(s.id.uuidString)"
        guard s.universeID != nil, !UserDefaults.standard.bool(forKey: moved) else { return }
        UserDefaults.standard.set(true, forKey: moved)
        let list = pronunciations(for: s)
        guard list.contains(where: { $0.where_ == .story }) else { return }
        savePronunciations(list.map { var p = $0; if p.where_ == .story { p.scope = .universe }; return p }, for: s)
    }

    func savePronunciations(_ p: [Pronunciation], for s: StoryMeta) {
        let u = universe(s.universeID)
        func scope(_ x: Pronunciation) -> Pronunciation.Scope { x.where_ == .universe && u == nil ? .story : x.where_ }
        write(p.filter { scope($0) == .story }, dir(s).appendingPathComponent("pronunciations.json"))
        if let u { write(p.filter { scope($0) == .universe }, dir(u).appendingPathComponent("pronunciations.json")) }
        write(p.filter { scope($0) == .everywhere }, globalPronunciationsURL)
    }

    /// Next to the framework notes, so backups carry it the same way.
    var globalPronunciationsURL: URL { root.appendingPathComponent("pronunciations.json") }

    /// Adds entries for every story from a backup that aren't here yet.
    func mergeGlobalPronunciations(_ data: Data) {
        let d = JSONDecoder(); d.dateDecodingStrategy = .iso8601
        guard let incoming = try? d.decode([Pronunciation].self, from: data) else { return }
        var have = read([Pronunciation].self, globalPronunciationsURL) ?? []
        let terms = Set(have.map(\.term))
        have += incoming.filter { !terms.contains($0.term) }
        write(have, globalPronunciationsURL)
    }

    /// Out-of-game changes the host asked for, waiting to go to the DM with the next turn.
    func hostNotes(for s: StoryMeta) -> [String] {
        read([String].self, dir(s).appendingPathComponent("host-notes.json")) ?? []
    }

    func saveHostNotes(_ n: [String], for s: StoryMeta) {
        write(n, dir(s).appendingPathComponent("host-notes.json"))
    }

    /// Words written but not sent yet, so leaving the story never loses them.
    func unsentWords(for s: StoryMeta) -> UnsentWords {
        read(UnsentWords.self, dir(s).appendingPathComponent("unsent.json")) ?? UnsentWords()
    }

    func saveUnsentWords(_ w: UnsentWords, for s: StoryMeta) {
        let url = dir(s).appendingPathComponent("unsent.json")
        if w.isEmpty { try? FileManager.default.removeItem(at: url); return }
        guard FileManager.default.fileExists(atPath: dir(s).path) else { return }     // the story was deleted
        write(w, url)
    }

    /// What happened at the table: options, moves, votes, reactions, undos (see TableLog).
    func events(for s: StoryMeta) -> [TableEvent] {
        read([TableEvent].self, dir(s).appendingPathComponent("events.json")) ?? []
    }

    func saveEvents(_ e: [TableEvent], for s: StoryMeta) {
        write(e, dir(s).appendingPathComponent("events.json"))
    }

    // MARK: Character voices

    /// Each speaker's voice by visual guide key, so a character always sounds the same.
    func voices(for s: StoryMeta) -> [String: VoiceProfile] {
        read([String: VoiceProfile].self, dir(s).appendingPathComponent("voices.json")) ?? [:]
    }

    func saveVoices(_ v: [String: VoiceProfile], for s: StoryMeta) {
        write(v, dir(s).appendingPathComponent("voices.json"))
    }

    // MARK: Illustrations

    func illustrations(for s: StoryMeta) -> [Illustration] {
        loadList(Illustration.self, artDir(s).appendingPathComponent("index.json")) ?? []
    }

    func saveIllustrations(_ list: [Illustration], for s: StoryMeta) {
        write(list, artDir(s).appendingPathComponent("index.json"))
    }

    /// A picture of the story by its file name. Only a plain name is used (a name with folders or ".." keeps
    /// just its last part), so a name from a shared file can never reach outside the story's pictures.
    func imageURL(_ file: String, story s: StoryMeta) -> URL {
        artDir(s).appendingPathComponent(Self.plainFileName(file))
    }

    static func plainFileName(_ file: String) -> String {
        let last = file.split(whereSeparator: { $0 == "/" || $0 == "\\" }).last.map(String.init) ?? ""
        return last.isEmpty || last == "." || last == ".." ? "missing-picture" : last
    }

    // MARK: The DM's rules (bundled parts, and the player's framework notes)

    /// One part of the DM's rules by name (DMRules). Tests, which have no app bundle, hand it the real files.
    var rulesPart: (String) -> String? = { StoryStore.resource($0, "md") }

    var frameworkNotesURL: URL { root.appendingPathComponent("framework-notes.md") }

    func frameworkNotes() -> String { (try? String(contentsOf: frameworkNotesURL, encoding: .utf8)) ?? "" }

    func addFrameworkNote(_ note: String) {
        let line = "- \(note)\n"
        if let h = try? FileHandle(forWritingTo: frameworkNotesURL) {
            h.seekToEndOfFile(); h.write(Data(line.utf8)); try? h.close()
        } else {
            writeText(line, to: frameworkNotesURL)
        }
    }

    static func resource(_ name: String, _ ext: String) -> String? {
        guard let url = Bundle.main.url(forResource: name, withExtension: ext) else { return nil }
        return try? String(contentsOf: url, encoding: .utf8)
    }

    /// Story bibles bundled in Resources as story-*.md, offered on the library screen.
    static func bundledBibles() -> [(title: String, text: String)] {
        // Off Apple this list comes back as NSURL, so each one is turned into a URL.
        let urls: [URL] = (Bundle.main.urls(forResourcesWithExtension: "md", subdirectory: nil) ?? []).map { $0 as URL }
        return urls.filter { $0.lastPathComponent.hasPrefix("story-") }.compactMap { url in
            guard let text = try? String(contentsOf: url, encoding: .utf8) else { return nil }
            let firstHeading = text.split(separator: "\n").first { $0.hasPrefix("#") }
            let title = firstHeading.map { $0.trimmingCharacters(in: CharacterSet(charactersIn: "# ")) }
                ?? url.deletingPathExtension().lastPathComponent
            return (title, text)
        }
    }

    // MARK: Helpers

    private func read<T: Decodable>(_ t: T.Type, _ url: URL) -> T? { load(t, url) }
    private func write<T: Encodable>(_ value: T, _ url: URL) { store(value, url) }

    /// Reads a saved file. A missing file is nil; one that's there but can't be read is set aside and reported.
    func load<T: Decodable>(_ t: T.Type, _ url: URL) -> T? {
        guard let data = try? Data(contentsOf: url) else { return nil }
        let d = JSONDecoder(); d.dateDecodingStrategy = .iso8601
        do { return try d.decode(T.self, from: data) } catch {
            setAside(url)
            return nil
        }
    }

    /// Reads a saved list one item at a time, so one bad item loses only itself (the file is copied aside first).
    func loadList<T: Decodable>(_ t: T.Type, _ url: URL) -> [T]? {
        guard let data = try? Data(contentsOf: url) else { return nil }
        let d = JSONDecoder(); d.dateDecodingStrategy = .iso8601
        if let all = try? d.decode([T].self, from: data) { return all }
        guard let items = try? d.decode([Lossy<T>].self, from: data) else { setAside(url); return nil }
        setAside(url, copy: true)
        return items.compactMap(\.value)
    }

    func store<T: Encodable>(_ value: T, _ url: URL) {
        do {
            try fm.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try keep(value, url)
        } catch {
            report("Couldn't save \(url.lastPathComponent): \(error.localizedDescription)")
        }
    }

    /// The same for something made of several files, which is complete or isn't there: the caller hears of a failure.
    func keep<T: Encodable>(_ value: T, _ url: URL) throws {
        let e = JSONEncoder(); e.dateEncodingStrategy = .iso8601
        e.outputFormatting = [.sortedKeys]
        try e.encode(value).write(to: url, options: .atomic)
    }
}

/// One item of a saved list that decodes to nil instead of failing the whole list.
struct Lossy<T: Decodable>: Decodable {
    var value: T?
    init(from decoder: Decoder) throws { value = try? T(from: decoder) }
}

// MARK: Lenient reading of saved records: a field added later is filled in when an older file lacks it.

extension StoryMeta {
    enum CodingKeys: String, CodingKey {
        case id, title, chapter, chapterComplete, created, updated, universeID, universeSummary, openingNote, contextTokens
        case narratorVoice, lobby, inSessionZero
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        title = try c.decodeIfPresent(String.self, forKey: .title) ?? "Untitled"
        chapter = try c.decodeIfPresent(Int.self, forKey: .chapter) ?? 1
        chapterComplete = try c.decodeIfPresent(Bool.self, forKey: .chapterComplete) ?? false
        created = try c.decodeIfPresent(Date.self, forKey: .created) ?? Date()
        updated = try c.decodeIfPresent(Date.self, forKey: .updated) ?? created
        universeID = try c.decodeIfPresent(UUID.self, forKey: .universeID)
        universeSummary = try c.decodeIfPresent(String.self, forKey: .universeSummary)
        openingNote = try c.decodeIfPresent(String.self, forKey: .openingNote)
        contextTokens = try c.decodeIfPresent(Int.self, forKey: .contextTokens)
        narratorVoice = try? c.decodeIfPresent(VoiceProfile.self, forKey: .narratorVoice)
        lobby = try? c.decodeIfPresent(Bool.self, forKey: .lobby)
        inSessionZero = try? c.decodeIfPresent(Bool.self, forKey: .inSessionZero)
    }
}

extension Illustration {
    enum CodingKeys: String, CodingKey { case id, chapter, turn, scene, cast, place, shot, focus, view, file, backend, created, chosen, draft }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        chapter = try c.decode(Int.self, forKey: .chapter)
        turn = try c.decode(Int.self, forKey: .turn)
        scene = try c.decodeIfPresent(String.self, forKey: .scene) ?? ""
        cast = try c.decodeIfPresent([String].self, forKey: .cast) ?? []
        place = try c.decodeIfPresent(String.self, forKey: .place)
        shot = try c.decodeIfPresent(String.self, forKey: .shot)
        focus = try c.decodeIfPresent([String].self, forKey: .focus) ?? []
        view = try c.decodeIfPresent(String.self, forKey: .view)
        file = try c.decode(String.self, forKey: .file)
        backend = try c.decodeIfPresent(String.self, forKey: .backend) ?? ""
        created = try c.decodeIfPresent(Date.self, forKey: .created) ?? Date()
        chosen = try c.decodeIfPresent(Bool.self, forKey: .chosen) ?? false
        draft = try c.decodeIfPresent(Bool.self, forKey: .draft)
    }
}

extension VisualGuide {
    enum CodingKeys: String, CodingKey { case style, entries, clock }

    /// Every way a guide is read (the story's file, a restore point, another phone) moves an older story's
    /// chapter looks into dossiers (DossierMigration), so nothing else ever sees them.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        style = try c.decodeIfPresent(String.self, forKey: .style) ?? ""
        entries = (try c.decodeIfPresent([Lossy<VisualEntry>].self, forKey: .entries) ?? []).compactMap(\.value).map(DossierMigration.migrate)
        clock = try c.decodeIfPresent(StoryClock.self, forKey: .clock)
    }
}

extension StoryStore {
    /// How many earlier versions of a bible are kept (the newest ones).
    static let keptBibleVersions = 20

    /// Removes all but the newest `keep` saved versions in a history folder (names are timestamps).
    func pruneHistory(_ folder: URL, keep: Int = StoryStore.keptBibleVersions) {
        let fm = FileManager.default
        let files = ((try? fm.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? [])
            .filter { $0.pathExtension == "md" }
            .sorted { $0.lastPathComponent < $1.lastPathComponent }
        for f in files.dropLast(keep) { try? fm.removeItem(at: f) }
    }
}
