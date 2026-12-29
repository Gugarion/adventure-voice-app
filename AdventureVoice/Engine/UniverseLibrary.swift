import Foundation

/// Packs a story's setting into a shared universe file and unpacks one into a universe new stories start from
/// (Core/UniversePackage.swift for the format, Core/UniverseRules.swift for what goes in). An imported universe
/// keeps its setting in the universe's folder under seed/; every new story in it gets a copy of the seed, so
/// pictures are painted once and every table sees the same common characters, kinds and places.
///
/// Never in a file: chapters, the story's own bible, scene pictures, players and their characters (unless made
/// ready-made characters), anything drawn from a photo, recorded voices, notes, stats or keys.
enum UniverseLibrary {

    // MARK: Export

    /// What the creator chose on the export screen.
    struct ExportOptions: Equatable {
        var title: String
        var blurb = ""
        var penName: String? = nil
        var license: UniverseManifest.License = .shareRemix
        var tone = UniverseManifest.ToneLabels()
        var ceiling: UniverseManifest.ContentCeiling? = nil
        var secrets: UniverseManifest.SecretMode = .settingOnly
        var pictures: Set<UniverseManifest.PictureGroup> = Set(UniverseManifest.PictureGroup.allCases)
        var changed: [String: UniverseRules.ChangedChoice] = [:]
        /// World entries the creator switched off.
        var leaveOutEntries: Set<String> = []
        /// Player characters to include as ready-made characters (their looks and dossier, nothing of the player).
        var readyMade: Set<String> = []
        var whatsNew: String? = nil
        /// The picture to use as the cover, one of those that go in the file. Nil takes the first place's (CoverRules).
        var cover: String? = nil
        var appVersion = ""
    }

    /// Something left out for privacy, listed by name on the export screen so nothing disappears silently.
    struct LeftOut: Hashable, Identifiable {
        enum Reason: String { case photo, player, recordedVoice }
        var name: String
        var reason: Reason
        var id: String { "\(reason.rawValue):\(name)" }

        var line: String {
            switch reason {
            case .photo: return "\(name): painted from a photo"
            case .player: return "\(name): a player's character"
            case .recordedVoice: return "\(name): a recorded voice"
            }
        }
    }

    /// The host phone's voices, which only the iPhone layer can read. A recorded voice is never exported.
    struct VoiceAccess {
        var isRecorded: (String) -> Bool = { _ in false }
        /// A designed voice's details and clip, to send along.
        var designed: (String) -> (info: Data, clip: Data)? = { _ in nil }
        /// How big a designed voice's clip is, without reading it.
        var clipBytes: (String) -> Int = { _ in 0 }

        static let none = VoiceAccess()
    }

    struct Export {
        var data: Data
        var manifest: UniverseManifest
        var leftOut: [LeftOut]
    }

    /// Characters played by people: `keys` are their looks', and the rest finds one that only has a world entry.
    struct Players {
        var keys: Set<String> = []
        var names: Set<String> = []        // the party's characters, folded
        var section = ""                   // the bible's words about the player's character, folded
    }

    /// The party's characters, and in a solo story the one the bible's "Player character" section names.
    static func players(of s: StoryMeta, store: StoryStore) -> Players {
        let guide = store.visualGuide(for: s), party = store.party(for: s).players
        var keys = Set(party.map(\.characterKey).filter { !$0.isEmpty })
        let partyNames = Set(party.map { $0.character.lowercased() }.filter { !$0.isEmpty })
        let section = playerSection(store.bible(for: s)).lowercased()
        for e in guide.entries where e.kind == "character" {
            if partyNames.contains(e.name.lowercased()) || (!section.isEmpty && !e.name.isEmpty && section.contains(e.name.lowercased())) {
                keys.insert(e.key)
            }
        }
        return Players(keys: keys, names: Set(partyNames.map(WorldRules.fold)).subtracting([""]), section: WorldRules.fold(section))
    }

    /// The world entries of the players' own characters that don't go: the same ones as their looks, and those that
    /// have no look.
    private static func playerEntries(_ world: World, looks: [VisualEntry], players: Players, readyMade: Set<String>) -> [WorldEntry] {
        guard !players.keys.isEmpty || !players.names.isEmpty || !players.section.isEmpty else { return [] }
        let going = Set(looks.filter { readyMade.contains($0.key) }.map { WorldRules.fold($0.name) })
        let staying = Set(looks.filter { players.keys.contains($0.key) && !readyMade.contains($0.key) }.map { WorldRules.fold($0.name) })
            .union(players.names).subtracting([""])
        let section = " " + players.section + " "
        return world.entries.filter { e in
            if readyMade.contains(e.id) { return false }
            if players.keys.contains(e.id) { return true }
            guard [.person, .ruler].contains(e.kind) else { return false }
            let name = WorldRules.fold(e.name), names = Set(e.names.map(WorldRules.fold)).union([name])
            guard names.isDisjoint(with: going) else { return false }
            return !names.isDisjoint(with: staying) || (!name.isEmpty && section.contains(" " + name + " "))
        }
    }

    /// The text under the bible's player character headings, at any level, or "". Missing one would send a player's
    /// character out with a universe, so a heading inside another section counts too.
    static func playerSection(_ bible: String) -> String {
        var out = ""
        var inside: NotesSections.Heading?
        for line in NotesSections.lines(NotesSections.withoutVaults(bible)) {
            if let h = NotesSections.heading(line) {
                if let start = inside, h.marked ? h.level <= start.level : !start.marked { inside = nil }
                if inside == nil, let words = playerHeading(h.name) {
                    inside = h
                    out += words + (h.inlineHead.map { String(line.dropFirst($0.count)) } ?? "\n")
                    continue
                }
            }
            if inside != nil { out += line }
        }
        return out
    }

    /// What a player character heading says after those words ("Player character: Mira" -> "Mira"), or nil for any
    /// other heading.
    private static func playerHeading(_ name: String) -> String? {
        guard let m = name.firstMatch(of: #/(?i)(non[\s\-]?)?player\s+characters?/#), m.1 == nil else { return nil }
        return name[m.range.upperBound...].trimmingCharacters(in: CharacterSet(charactersIn: "*_:- "))
    }

    /// Which picture group an entry of the visual guide belongs to.
    static func group(of e: VisualEntry) -> UniverseManifest.PictureGroup {
        switch e.kind {
        case "character": return .characters
        case KindRules.kind: return .kinds
        case SharedDesignRules.kind: return .designs
        case "place": return .places
        default: return .things
        }
    }

    static func group(of e: WorldEntry) -> UniverseManifest.PictureGroup {
        switch e.kind {
        case .person, .ruler: return .characters
        case .people, .creature: return .kinds
        case .design: return .designs
        case .land, .realm, .settlement, .place: return .places
        default: return .things
        }
    }

    /// The visual guide as it goes into a universe, the art files it points at, and what was left out.
    static func exportGuide(_ g: VisualGuide, players: Set<String>, readyMade: Set<String>,
                            pictures: Set<UniverseManifest.PictureGroup>, sealed: [WorldEntry] = [], open: Set<String> = [],
                            hidden: Hidden = Hidden()) -> (guide: VisualGuide, files: Set<String>, leftOut: [LeftOut], secret: [VisualEntry]) {
        var out = VisualGuide(style: UniversePackage.capped(g.style), entries: [], clock: g.clock)
        var files = Set<String>()
        var leftOut: [LeftOut] = []
        var secret: [VisualEntry] = []
        for var e in g.entries {
            if e.photo != nil {
                leftOut.append(LeftOut(name: e.name, reason: .photo))
                continue
            }
            if players.contains(e.key) && !readyMade.contains(e.key) {
                leftOut.append(LeftOut(name: e.name, reason: .player))
                continue
            }
            let whole = e
            e.photo = nil
            e.ageHidden = nil
            e.dropChest()
            e.firstMet = StoryMoment(chapter: 1)
            e.capLines { UniversePackage.capped($0) }
            // Only changes that are part of the world as it stands; anything begun in play stays with the story.
            e.layers = e.layers?.filter { $0.world == true && $0.secret != true }
            if e.layers?.isEmpty == true { e.layers = nil }
            // Only plates painted from the look as it goes (a stale one would teach the wrong look), and none for a
            // sealed entry: it stays words until a story reveals it. One in the `open` part is known already, and only
            // its secret is sealed.
            e.plates = e.plates?.filter { $0.lookHash == e.pictureHash && $0.draft != true }
            if NamePages.entry(for: e, in: World(entries: sealed.filter { !open.contains($0.id) })) != nil { e.plates = nil }
            if e.plates?.isEmpty == true { e.plates = nil }
            // A look the story hasn't shown goes with the secrets, as words: a picture would lie open in the file.
            if !players.contains(e.key), hidden.holds(key: e.key, name: e.name, design: e.kind == SharedDesignRules.kind) {
                e.referenceImage = nil
                e.sheet = nil
                e.plates = nil
                e.approved = nil
                e.layers = e.layers?.map { var l = $0; l.sheet = nil; return l }
                // Only with the sealed entry that keeps it hidden in the new story; without one it would lie open there.
                let name = WorldRules.fold(e.name), design = e.kind == SharedDesignRules.kind
                if sealed.contains(where: { s in
                    guard s.kind != .design else { return false }
                    let names = Set(([s.name] + s.allNames).map(WorldRules.fold)).subtracting([""])
                    return s.id == e.key || names.contains(name) || (design && WorldRules.holds(e.name, names))
                }) { secret.append(e) }
                continue
            }
            if pictures.contains(group(of: e)) {
                if let r = e.referenceImage { files.insert(r) }
                for l in e.layers ?? [] { if let s = l.sheet { files.insert(s) } }
                for p in e.plates ?? [] { files.insert(p.file) }
                e.approved = PictureMarks.shared(whole, as: e)
            } else {
                e.approved = nil
                e.referenceImage = nil
                e.sheet = nil
                e.plates = nil
                e.layers = e.layers?.map { var l = $0; l.sheet = nil; return l }
            }
            out.entries.append(e)
        }
        return (out, files, leftOut, secret)
    }

    /// What the story hasn't shown the whole table: none of it goes in a universe file's open part.
    struct Hidden {
        var ids: Set<String> = []
        var names: Set<String> = []
        var shown: [String] = []

        init() {}
        init(_ world: World) {
            ids = Set(world.entries.filter { $0.kind != .design && !$0.isLookUp && !($0.common || $0.tableKnows) }.map(\.id))
            names = WorldRules.untoldNames(world)
            shown = WorldRules.toldNames(world)
        }

        func holds(key: String, name: String, design: Bool = false) -> Bool {
            ids.contains(key) || names.contains(WorldRules.fold(name)) || (design && WorldRules.holds(name, names))
        }
    }

    /// What anyone may see of a world and its looks, and what stays sealed: the one filter behind both "Share
    /// universe" and the universe's own page, so the page never shows more than the file would.
    struct OpenPart {
        var world: World
        var guide: VisualGuide
        /// Every picture the open part points at, by its name in the art folder.
        var pictures: Set<String>
        var sealed: [WorldEntry]
        /// Looks that go with the sealed entries, as words.
        var secret: [VisualEntry]
        var leftOut: [LeftOut]
        var hidden: Hidden
    }

    static func openPart(world: World, base: World?, looks: VisualGuide, players: Players, options o: ExportOptions) -> OpenPart {
        let own = playerEntries(world, looks: looks.entries, players: players, readyMade: o.readyMade)
        let split = UniverseRules.split(world, base: base, mode: o.secrets, changed: o.changed,
                                        leaveOut: o.leaveOutEntries.union(own.map(\.id)))
        let hidden = Hidden(world)
        let kept = exportGuide(looks, players: players.keys, readyMade: o.readyMade, pictures: o.pictures, sealed: split.sealed,
                               open: Set(split.world.entries.map(\.id)), hidden: hidden)
        var pictures = kept.files
        // World entries' own pictures (cards), when their group is on. One that belongs to a look that stays behind, or
        // shows someone drawn from a photo, stays with it.
        let staying = looks.entries.filter { $0.photo != nil || (players.keys.contains($0.key) && !o.readyMade.contains($0.key)) }
        let theirs = Set(staying.flatMap { e in
            [e.photo, e.referenceImage].compactMap { $0 } + (e.layers ?? []).compactMap(\.sheet) + (e.plates ?? []).map(\.file)
        })
        let photographed = staying.filter { $0.photo != nil }
        var open = split.world
        for i in open.entries.indices {
            if let p = open.entries[i].picture, o.pictures.contains(group(of: open.entries[i])), !theirs.contains(p),
               NamePages.look(for: open.entries[i], in: photographed) == nil { pictures.insert(p) }
            else { open.entries[i].picture = nil }
        }
        let named = Set(kept.leftOut.map(\.name))
        let alone = own.filter { ($0.common || $0.tableKnows) && !named.contains($0.name) }.map { LeftOut(name: $0.name, reason: .player) }
        return OpenPart(world: open, guide: kept.guide, pictures: pictures, sealed: split.sealed, secret: kept.secret,
                        leftOut: kept.leftOut + alone, hidden: hidden)
    }

    /// What the maker is asked about a story before its world goes anywhere: what play ended, and who is a player.
    struct Choices: Equatable {
        var changed: [WorldEntry] = []
        var changedHidden = 0
        var players: [VisualEntry] = []
    }

    static func choices(in s: StoryMeta, store: StoryStore) -> Choices {
        let (named, hidden) = UniverseRules.changedInPlay(store.world(for: s), base: store.baseCanon(for: s)?.world)
        let keys = players(of: s, store: store).keys
        return Choices(changed: named, changedHidden: hidden,
                       players: store.visualGuide(for: s).entries.filter { keys.contains($0.key) && $0.photo == nil })
    }

    /// What a share or a starting point of this story begins with: the last one's words and limits.
    static func options(for s: StoryMeta, store: StoryStore) -> ExportOptions {
        let u = store.universe(s.universeID)
        var o = ExportOptions(title: u?.name ?? s.title)
        if let last = u.flatMap({ store.libraryInfo(for: $0) }) {
            o.blurb = last.manifest.blurb
            o.penName = OfficialSeal.isOurName(last.manifest.penName) ? nil : last.manifest.penName
            o.tone = last.manifest.tone
            o.ceiling = last.manifest.ceiling
            if last.own { o.license = last.manifest.license }
        }
        return o
    }

    /// Packs a story's universe, as it stands in the story. A story that started in an era already holds that era's
    /// changes, so the file has no timeline: with one, they would be made twice. Throws when there's nothing to
    /// share yet.
    static func export(story s: StoryMeta, store: StoryStore, options o: ExportOptions, voices access: VoiceAccess = .none) throws -> Export {
        guard !OfficialSeal.isOurName(o.penName) else { throw DMError(message: ourNameNotice) }
        guard !LibraryVerdicts.block(store.origins(of: s)) else {
            throw DMError(message: LibraryVerdicts.blockedNotice + " It stays on this iPhone, but can't be shared.")
        }
        let c = try contents(of: s, store: store, options: o, voices: access)
        let (files, m) = try read(c, of: s, store: store, options: o, voices: access)
        return Export(data: ZipStore.write(files), manifest: m, leftOut: c.leftOut)
    }

    static let ourNameNotice = "That's the app's own name. Pick another pen name, or leave it empty."

    /// What goes in and what stays behind, worked out without reading a picture or a clip.
    struct Contents {
        var part: OpenPart
        /// The pictures that are there, by their names in the art folder.
        var pictures: [String]
        /// One of `pictures`, so it never shows anything left out.
        var cover: String?
        var cast: [String: VoiceProfile]
        var leftOut: [LeftOut]
    }

    static func contents(of s: StoryMeta, store: StoryStore, options o: ExportOptions, voices access: VoiceAccess = .none) throws -> Contents {
        if let reason = store.looksState(of: s).reason("story") { throw DMError(message: reason) }
        // With what was approved on the universe's page, too.
        let looks = store.visualGuide(for: s)
        let part = openPart(world: store.world(for: s), base: store.baseCanon(for: s)?.world,
                            looks: store.universe(s.universeID).map { store.ownMarks(in: looks, from: s, of: $0) } ?? looks,
                            players: players(of: s, store: store), options: o)
        guard !part.world.entries.isEmpty || !part.sealed.isEmpty || !part.guide.entries.isEmpty else {
            throw DMError(message: "This story has no world to share yet. Play a little first, or describe the world in session zero.")
        }

        let artDir = store.artDir(s)
        let pictures = part.pictures.compactMap { name -> String? in
            guard let safe = ZipStore.safePath(name), !safe.contains("/"), UniversePackage.isPicture(safe),
                  FileManager.default.fileExists(atPath: artDir.appendingPathComponent(safe).path) else { return nil }
            return safe
        }.sorted()
        let there = Set(pictures)
        let cover = (o.cover ?? CoverRules.place(part.guide.entries, has: { there.contains($0) })).flatMap { there.contains($0) ? $0 : nil }

        // Voices: the cast of the characters that go, and the narrator. Never recorded ones.
        var leftOut = part.leftOut
        let keptKeys = Set(part.guide.entries.map(\.key))
        var cast: [String: VoiceProfile] = [:]
        let names = Dictionary(store.visualGuide(for: s).entries.map { ($0.key, $0.name) }, uniquingKeysWith: { a, _ in a })
        for (key, p) in store.voices(for: s).sorted(by: { $0.key < $1.key }) where keptKeys.contains(key)
            || (!names.keys.contains(key) && !part.hidden.holds(key: key, name: key.replacingOccurrences(of: "-", with: " "))) {
            if p.engine == .custom && access.isRecorded(p.voice) {
                leftOut.append(LeftOut(name: names[key] ?? key, reason: .recordedVoice))
                continue
            }
            cast[key] = p
        }
        return Contents(part: part, pictures: pictures, cover: cover, cast: cast, leftOut: leftOut)
    }

    /// The files of a universe, with their manifest. With `namesOnly` its pictures are empty and its clips are missing:
    /// enough to tell what would be in it, without reading them.
    static func read(_ c: Contents, of s: StoryMeta, store: StoryStore, options o: ExportOptions, voices access: VoiceAccess = .none,
                     namesOnly: Bool = false) throws -> (files: [String: Data], manifest: UniverseManifest) {
        let part = c.part, openWorld = part.world, hidden = part.hidden
        var files: [String: Data] = [:]
        var pictureCount = 0
        for name in c.pictures {
            guard let d = namesOnly ? Data() : try? Data(contentsOf: store.artDir(s).appendingPathComponent(name)) else { continue }
            files[UniversePackage.artFolder + name] = d
            pictureCount += 1
        }
        if let cover = c.cover, let d = files[UniversePackage.artFolder + cover] { files[UniversePackage.coverPath] = d }
        // Designed voices take their clips along.
        for p in c.cast.values where p.engine == .custom && !namesOnly {
            if let d = access.designed(p.voice), let id = ZipStore.safePath(p.voice), !id.contains("/") {
                files[UniversePackage.voiceClipFolder + id + ".wav"] = d.clip
                files[UniversePackage.voiceClipFolder + id + ".json"] = d.info
            }
        }

        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.sortedKeys, .prettyPrinted]
        files[UniversePackage.worldPath] = try encoder.encode(openWorld)
        files[UniversePackage.guidePath] = try encoder.encode(part.guide)
        files[UniversePackage.voicesPath] = try encoder.encode(c.cast)

        // The universe bible: the part the players may read, or all of it sealed with the other secrets.
        var sealedBible: String? = nil
        if let u = store.universe(s.universeID) {
            let bible = store.universeNotes(u, for: s)
            let open = StoryText.playerView(of: bible).trimmingCharacters(in: .whitespacesAndNewlines)
            if !open.isEmpty { files[UniversePackage.biblePath] = Data(open.utf8) }
            if o.secrets == .sealed, bible != open { sealedBible = bible }
        }
        let own = store.pronunciations(for: s)
        let terms = (own + Pronunciation.uncovered(store.seedPronunciations(for: s), by: own)).filter { $0.scope != .everywhere && !WorldRules.givesAway($0.term, hidden.names, shown: hidden.shown) }
            .map { p -> Pronunciation in var p = p; p.scope = .universe; return p }
        if !terms.isEmpty { files[UniversePackage.pronunciationsPath] = try encoder.encode(terms) }

        // Identity: a universe that came from a file keeps its id and moves up a version; a new one gets an id here.
        let previous = store.universe(s.universeID).flatMap { store.libraryInfo(for: $0) }
        var m = UniverseManifest(title: UniversePackage.capped(o.title, 120))
        if let previous, previous.own {
            m.id = previous.manifest.id
            m.version = previous.manifest.version + 1
            m.basedOn = previous.manifest.basedOn
        } else if let previous {
            m.basedOn = previous.manifest.basedOn + [UniverseManifest.Ancestor(id: previous.manifest.id, version: previous.manifest.version,
                                                                               title: previous.manifest.title, penName: previous.manifest.penName)]
        }
        m.blurb = UniversePackage.capped(o.blurb, 1_000)
        m.whatsNew = o.whatsNew
        m.penName = o.penName?.trimmingCharacters(in: .whitespaces).isEmpty == false ? o.penName : nil
        m.license = o.license
        m.secrets = o.secrets
        m.tone = o.tone
        m.ceiling = o.ceiling ?? store.universe(s.universeID).flatMap { store.ceiling(of: $0) }
        m.fanSources = UniverseRules.fanSources(part.guide.entries.map { $0.card?.source })
        m.pictureGroups = UniverseManifest.PictureGroup.allCases.filter { o.pictures.contains($0) }
        m.madeWith = o.appVersion

        if o.secrets == .sealed && (!part.sealed.isEmpty || sealedBible != nil || !part.secret.isEmpty) {
            let plain = try encoder.encode(UniversePackage.Sealed(entries: part.sealed, bible: sealedBible,
                                                                  looks: part.secret.isEmpty ? nil : part.secret))
            files[UniversePackage.sealedPath] = UniversePackage.seal(plain, id: m.id)
        }

        let entries = openWorld.entries
        m.counts = .init(entries: entries.count,
                         people: part.guide.entries.filter { $0.kind == "character" }.count,
                         kinds: part.guide.entries.filter { $0.kind == KindRules.kind }.count,
                         places: placeNames(world: openWorld, guide: part.guide).count,
                         designs: part.guide.entries.filter { $0.kind == SharedDesignRules.kind }.count,
                         pictures: pictureCount, voices: c.cast.count, sealed: part.sealed.count)
        m.highlights = highlights(world: openWorld, guide: part.guide)
        m.formatVersion = UniverseManifest.currentFormat
        m.files = UniversePackage.list(files)
        files[UniversePackage.manifestPath] = try encoder.encode(m)
        return (files, m)
    }

    /// Packs a universe written directly (a curated one) rather than taken from a story. The timeline is open to
    /// anyone who looks inside the file; what only the DM may know about an era goes in `sealedEras`. Throws when an era
    /// gives a secret away or holds a change that can't be made.
    static func pack(_ manifest: UniverseManifest, world: World, sealed: [WorldEntry] = [], guide: VisualGuide,
                     timeline: UniverseTimeline = UniverseTimeline(), sealedEras: [UniverseEraSecrets] = [],
                     bible: String = "", sealedBible: String? = nil, art: [String: Data] = [:]) throws -> Data {
        let hides = manifest.secrets == .sealed
        try checkEras(timeline, secrets: hides ? sealedEras : [], canon: CanonRules.Canon(
            world: hides ? UniverseRules.joined(world, sealed: sealed) : world, looks: guide))
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.sortedKeys, .prettyPrinted]
        var m = manifest
        var files: [String: Data] = [:]
        files[UniversePackage.worldPath] = try encoder.encode(world)
        files[UniversePackage.guidePath] = try encoder.encode(guide)
        if !timeline.eras.isEmpty { files[UniversePackage.timelinePath] = try encoder.encode(timeline) }
        files[UniversePackage.voicesPath] = try encoder.encode([String: VoiceProfile]())
        if !bible.isEmpty { files[UniversePackage.biblePath] = Data(bible.utf8) }
        for (name, d) in art { files[UniversePackage.artFolder + name] = d }
        if m.secrets == .sealed && (!sealed.isEmpty || sealedBible != nil || !sealedEras.isEmpty) {
            let plain = UniversePackage.Sealed(entries: sealed, bible: sealedBible, eras: sealedEras.isEmpty ? nil : sealedEras)
            files[UniversePackage.sealedPath] = UniversePackage.seal(try encoder.encode(plain), id: m.id)
        }
        m.fanSources = UniverseRules.fanSources((guide.entries + timeline.eras.flatMap(\.looks)).map { $0.card?.source })
        m.counts = .init(entries: world.entries.count,
                         people: guide.entries.filter { $0.kind == "character" }.count,
                         kinds: guide.entries.filter { $0.kind == KindRules.kind }.count,
                         places: placeNames(world: world, guide: guide).count,
                         designs: guide.entries.filter { $0.kind == SharedDesignRules.kind }.count,
                         pictures: art.count, voices: 0,
                         sealed: sealed.count + sealedEras.reduce(0) { $0 + $1.world.count })
        m.highlights = highlights(world: world, guide: guide)
        m.formatVersion = UniverseManifest.currentFormat
        m.files = UniversePackage.list(files)
        files[UniversePackage.manifestPath] = try encoder.encode(m)
        return ZipStore.write(files)
    }

    /// Stops a universe whose eras wouldn't arrive as written: the maker hears of it, not the people who add it.
    private static func checkEras(_ t: UniverseTimeline, secrets: [UniverseEraSecrets], canon: CanonRules.Canon) throws {
        for e in t.eras {
            if let p = e.world.first(where: { !($0.secret ?? "").isEmpty || !($0.knownBy ?? []).isEmpty || $0.seenStatus != nil
                || ($0.addLinks ?? []).contains(where: \.isPrivate) }) {
                throw DMError(message: "The era \(e.id) gives away a secret of \(p.id): it belongs in the sealed part.")
            }
        }
        if let lost = secrets.first(where: { t.era($0.era) == nil }) { throw DMError(message: "There is no era \(lost.era) to hold its secrets.") }
        let whole = UniverseEras.joined(t, secrets: secrets)
        guard UniverseEras.fits(whole) else {
            throw DMError(message: "Too many eras or changes: at most \(UniverseEras.maxEras) eras and \(UniverseEras.maxChanges) changes of a kind.")
        }
        // The last era holds every change.
        if let last = whole.ordered.last, let issue = CanonRules.resolve(canon, timeline: whole, era: last.id)?.issues.first {
            throw DMError(message: "An era's change to \(issue.id) can't be made: \(issue.message)")
        }
    }

    /// Every place once: one with a picture stands in the world and in the guide, under the same name.
    static func placeNames(world: World, guide: VisualGuide) -> [String] {
        var seen = Set<String>()
        return (world.entries.filter { [.land, .settlement, .place].contains($0.kind) }.map(\.name)
                + guide.entries.filter { $0.kind == "place" }.map(\.name))
            .filter { !$0.isEmpty && seen.insert($0.lowercased()).inserted }
    }

    /// Names a preview shows, from the open part only.
    static func highlights(world: World, guide: VisualGuide) -> UniverseManifest.Highlights {
        func names(_ list: [String]) -> [String] { Array(list.filter { !$0.isEmpty }.prefix(12)) }
        return .init(kinds: names(guide.entries.filter { $0.kind == KindRules.kind }.map(\.name)),
                     houses: names(world.entries.filter { [.house, .faction, .realm].contains($0.kind) }.map(\.name)),
                     places: names(placeNames(world: world, guide: guide)),
                     people: names(guide.entries.filter { $0.kind == "character" }.map(\.name)),
                     designs: names(guide.entries.filter { $0.kind == SharedDesignRules.kind }.map(\.name)),
                     style: String(guide.style.prefix(200)))
    }

    // MARK: Opening a file

    struct Opened {
        var manifest: UniverseManifest
        var files: [String: Data]
        /// What our signature on it says; nil for a file that isn't from us.
        var mark: OfficialSeal.Mark? = nil
        var cover: Data? { files[UniversePackage.coverPath] }
    }

    /// Reads and checks a universe file without changing anything.
    /// The largest universe file opened at all, checked before it's read.
    static let maxFileBytes = 300 * 1024 * 1024

    /// Opens a universe file on disk, checking its size before reading it.
    static func open(url: URL, keys: OfficialKeys = .current) throws -> Opened {
        let size = (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
        guard size <= maxFileBytes else { throw DMError(message: "This file is too big to open.") }
        return try open(try Data(contentsOf: url), keys: keys)
    }

    static func open(_ data: Data, keys: OfficialKeys = .current) throws -> Opened {
        guard data.count <= maxFileBytes else { throw DMError(message: "This file is too big to open.") }
        return try open(files: try ZipStore.read(data), keys: keys)
    }

    /// The same, for a folder of files already unpacked (a curated universe bundled in the app).
    static func open(files raw: [String: Data], keys: OfficialKeys = .current) throws -> Opened {
        var files = raw
        let m = try check(&files)
        switch OfficialSeal.check(files[OfficialSeal.path], kind: .universe, text: files[UniversePackage.manifestPath] ?? Data(), keys: keys) {
        case .none: return Opened(manifest: m, files: files)
        case .signed(let mark): return Opened(manifest: m, files: files, mark: mark)
        case .broken: throw DMError(message: "Our signature on this file doesn't fit, so it wasn't added. Get it from Browse universes instead.")
        }
    }

    private static func check(_ files: inout [String: Data]) throws -> UniverseManifest {
        do { return try UniversePackage.check(&files) }
        catch let p as UniversePackage.Problem { throw DMError(message: p.description) }
        catch let p as ZipStore.Problem { throw DMError(message: p.description) }
    }

    // MARK: Installing

    struct Installed {
        var universe: UniverseMeta
        /// True when it replaced an older version of a universe already here.
        var updated: Bool
    }

    /// What new stories take from an opened universe, checked.
    struct Taken {
        var world: World
        var guide: VisualGuide
        var timeline: UniverseTimeline
        var notes: String
        var pronunciations: [Pronunciation]
    }

    static func taken(from o: Opened) throws -> Taken {
        let m = o.manifest
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        func decode<T: Decodable>(_ t: T.Type, _ path: String) -> T? { o.files[path].flatMap { try? decoder.decode(t, from: $0) } }

        // Picture names inside the file are someone else's words: only a plain name of a picture that is really
        // in the file's art folder is kept, so no name can reach another file on this phone.
        let art = artNames(o.files)
        var world = decode(World.self, UniversePackage.worldPath) ?? World()
        world.entries = Array(world.entries.prefix(UniversePackage.maxEntries)).map(UniverseRules.fresh)
        var guide = decode(VisualGuide.self, UniversePackage.guidePath) ?? VisualGuide()
        func cleaned(_ e: VisualEntry) -> VisualEntry {
            var e = e
            e.photo = nil
            e.capLines { UniversePackage.capped($0) }
            e.fromElsewhere()
            e.approved = e.approved?.map { var m = $0; m.yours = nil; return m }
            return safePictures(e, art: art)
        }
        guide.entries = guide.entries.prefix(UniversePackage.maxEntries).map(cleaned)
        guide.style = UniversePackage.capped(guide.style)
        // Eras that can't be read stop the import: without them the universe would pass for one with a single time.
        var timeline = UniverseTimeline()
        if o.files[UniversePackage.timelinePath] != nil {
            guard let t = decode(UniverseTimeline.self, UniversePackage.timelinePath) else {
                throw DMError(message: "The eras in this universe file can't be read. Ask for the file again.")
            }
            timeline = t
        }
        var sealedBible: String? = nil
        if let s = o.files[UniversePackage.sealedPath] {
            guard let sealed = try? decoder.decode(UniversePackage.Sealed.self, from: UniversePackage.unseal(s, id: m.id)) else {
                throw DMError(message: "The sealed part of this universe file can't be read. Ask for the file again.")
            }
            world = UniverseRules.joined(world, sealed: sealed.entries.prefix(UniversePackage.maxEntries).map(UniverseRules.fresh))
            // Looks the story they came from hadn't shown: hidden here too, since their entries are.
            let have = Set(guide.entries.map(\.key))
            guide.entries += (sealed.looks ?? []).prefix(UniversePackage.maxEntries).filter { !have.contains($0.key) }.map(cleaned)
            sealedBible = sealed.bible
            timeline = UniverseEras.joined(timeline, secrets: sealed.eras ?? [])
        }
        timeline = UniverseEras.cleaned(timeline, look: cleaned)
        // A world entry must never carry a player's claim from someone else's table.
        world.entries = world.entries.filter { $0.tier != .claim }.map { e in
            var e = e
            e.picture = safePicture(e.picture, art: art)
            return e
        }

        let notes = UniversePackage.capped(sealedBible ?? o.files[UniversePackage.biblePath].map { String(decoding: $0, as: UTF8.self) } ?? "", 200_000)
        return Taken(world: world, guide: guide, timeline: timeline, notes: notes, pronunciations: pronunciations(in: o, decoder))
    }

    /// Makes an opened universe one of this phone's universes, or updates the copy already here. An update replaces the
    /// universe's seed and nothing else: no story, and nothing written while playing. A file that isn't ours never
    /// touches a universe that is (Engine/OfficialUniverse.swift). `step` is called after every change on disk.
    @discardableResult
    static func install(_ o: Opened, store: StoryStore, curated: Bool = false, keys: OfficialKeys = .current,
                        step: () -> Void = {}) throws -> Installed {
        try add(prepare(o, store: store, curated: curated, keys: keys, step: step), store: store, keys: keys, step: step)
    }

    /// A file's universe written out and ready, with nothing changed yet. It has to be added or discarded.
    struct Prepared {
        fileprivate var plan: Plan
        fileprivate var manifest: UniverseManifest
        fileprivate var ours: Bool
        /// The new seed, or for a universe that isn't here yet its whole folder.
        fileprivate var folder: URL

        func discard() { try? FileManager.default.removeItem(at: folder) }
    }

    /// What was prepared no longer fits what's on the phone. It's gone, and has to be prepared again.
    struct PlanChanged: Error {}

    /// The slow half of an install. It only reads what's here, so it needn't be on the main thread.
    static func prepare(_ o: Opened, store: StoryStore, curated: Bool = false, keys: OfficialKeys = .current,
                        step: () -> Void = {}) throws -> Prepared {
        let plan = Self.plan(for: o, store: store, curated: curated, keys: keys)
        try check(plan, file: o.manifest.id, store: store)
        let taken = try Self.taken(from: o)            // with the file's own id, which its sealed part is made with
        var m = o.manifest
        m.id = plan.id
        var info = LibraryInfo(manifest: m, curated: curated, own: false, installed: Date())
        let folder: URL
        if let u = plan.universe {
            // A limit once given stays.
            info.manifest.ceiling = m.ceiling ?? store.ceiling(of: u)
            folder = try store.prepare { try writeSeed(o, taken: taken, info: info, into: $0, store: store, step: step) }
        } else {
            folder = try store.prepare { folder in
                try writeSeed(o, taken: taken, info: info, into: folder.appendingPathComponent("seed", isDirectory: true), store: store, step: step)
                try store.keep(info, folder.appendingPathComponent("library.json"))
                step()
                for name in ["universe-bible.md", "notes-began.md"] {
                    try Data(taken.notes.utf8).write(to: folder.appendingPathComponent(name), options: .atomic)
                    step()
                }
            }
        }
        return Prepared(plan: plan, manifest: o.manifest, ours: curated || o.mark == .official, folder: folder)
    }

    /// The quick half, on the thread that everything else changes stories and universes on. It looks again first: since
    /// it was prepared the universe may have been deleted, updated or blocked.
    @discardableResult
    static func add(_ p: Prepared, store: StoryStore, keys: OfficialKeys = .current, step: () -> Void = {}) throws -> Installed {
        let file = p.manifest
        let plan = Self.plan(id: file.id, version: file.version, ours: p.ours, store: store, keys: keys)
        do {
            try check(plan, file: file.id, store: store)
            guard plan.kind == p.plan.kind, plan.id == p.plan.id, plan.have == p.plan.have, plan.universe?.id == p.plan.universe?.id
            else { throw PlanChanged() }
        } catch {
            p.discard()
            throw error
        }
        guard let u = plan.universe else {
            let u = UniverseMeta(name: LibraryRules.cleanName(file.title) ?? "Shared universe")
            try store.createUniverse(u, from: p.folder, step: step)
            return Installed(universe: u, updated: false)
        }
        let before = store.received(u)?.manifest.title
        do { try store.keepApproved(of: u, in: p.folder) } catch {
            p.discard()
            throw error
        }
        try store.replaceSeed(of: u, with: p.folder, step: step)
        // A person's title doesn't stay on ours, unless the player chose the name.
        if plan.kind == .makeOfficial, let before, u.name == LibraryRules.cleanName(before),
           let title = LibraryRules.cleanName(file.title), title != u.name {
            var renamed = u
            renamed.name = title
            store.save(renamed)
            step()
            return Installed(universe: renamed, updated: true)
        }
        return Installed(universe: u, updated: true)
    }

    private static func check(_ plan: Plan, file: UUID, store: StoryStore) throws {
        if LibraryVerdicts.block([file]) { throw DMError(message: LibraryVerdicts.blockedNotice + " It can't be added.") }
        if plan.kind == .yours { throw DMError(message: "This is the universe you shared from here. It's already on this phone.") }
        if plan.kind == .older, let u = plan.universe {
            throw DMError(message: "You already have a newer update of \(store.libraryInfo(for: u)?.manifest.title ?? u.name) (update \(plan.have ?? 0)).")
        }
    }

    /// Sorts out a ready-made universe that an older build put here (StoryStore.takeOver).
    static func takeOver(_ o: Opened, store: StoryStore, step: () -> Void = {}) {
        guard store.universe(ofFile: o.manifest.id).map({ store.beganNotes($0) == nil }) == true else { return }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        guard let notes = notes(in: o) else { return }
        try? store.takeOver(o.manifest, notes: notes, pronunciations: pronunciations(in: o, decoder), step: step)     // else next time
    }

    /// The storyteller's notes in a file; nil when its sealed part can't be read.
    private static func notes(in o: Opened) -> String? {
        var text = o.files[UniversePackage.biblePath].map { String(decoding: $0, as: UTF8.self) } ?? ""
        if let s = o.files[UniversePackage.sealedPath] {
            guard let sealed = try? JSONDecoder().decode(UniversePackage.Sealed.self, from: UniversePackage.unseal(s, id: o.manifest.id)) else { return nil }
            text = sealed.bible ?? text
        }
        return UniversePackage.capped(text, 200_000)
    }

    private static func pronunciations(in o: Opened, _ decoder: JSONDecoder) -> [Pronunciation] {
        let all = o.files[UniversePackage.pronunciationsPath].flatMap { try? decoder.decode([Pronunciation].self, from: $0) } ?? []
        return Array(all.prefix(2_000))
    }

    /// The plain picture names in a file's art folder.
    static func artNames(_ files: [String: Data]) -> Set<String> {
        Set(files.keys.compactMap { path -> String? in
            guard path.hasPrefix(UniversePackage.artFolder) else { return nil }
            let name = String(path.dropFirst(UniversePackage.artFolder.count))
            return safePicture(name, art: nil)
        })
    }

    /// `name` when it's a plain picture name (no folders, no "..") and, given `art`, one of those pictures.
    static func safePicture(_ name: String?, art: Set<String>?) -> String? {
        guard let name, !name.isEmpty, !name.contains("/"), !name.contains("\\"), !name.contains(".."),
              !name.hasPrefix("."), ZipStore.safePath(name) != nil, UniversePackage.isPicture(name) else { return nil }
        if let art, !art.contains(name) { return nil }
        return name
    }

    /// A look whose picture names all point at pictures in the file; any other name is dropped with its sheet.
    static func safePictures(_ e: VisualEntry, art: Set<String>) -> VisualEntry {
        var e = e
        e.referenceImage = safePicture(e.referenceImage, art: art)
        if e.referenceImage == nil { e.sheet = nil }
        e.layers = e.layers?.map { l in
            var l = l
            l.sheet = safePicture(l.sheet, art: art)
            return l
        }
        e.plates = e.plates?.filter { safePicture($0.file, art: art) != nil }
        if e.plates?.isEmpty == true { e.plates = nil }
        PictureMarks.prune(&e)
        return e
    }

    /// Writes a whole seed into an empty folder.
    static func writeSeed(_ o: Opened, taken: Taken, info: LibraryInfo, into seed: URL, store: StoryStore, step: () -> Void) throws {
        let fm = FileManager.default
        try fm.createDirectory(at: seed, withIntermediateDirectories: true)        // a file may have no pictures, cover or notes
        func put(_ data: Data, _ path: String) throws {
            let url = seed.appendingPathComponent(path)
            try fm.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try data.write(to: url, options: .atomic)
            step()
        }
        for (path, data) in o.files where path.hasPrefix(UniversePackage.artFolder) {
            guard let name = safePicture(String(path.dropFirst(UniversePackage.artFolder.count)), art: nil) else { continue }
            try put(data, "art/" + name)
        }
        for (path, data) in o.files where path.hasPrefix(UniversePackage.voiceClipFolder) {
            let name = String(path.dropFirst(UniversePackage.voiceClipFolder.count))
            guard !name.contains("/"), !name.contains(".."), !name.hasPrefix("."), ZipStore.safePath(name) != nil else { continue }
            try put(data, "voices/" + name)
        }
        if let cover = o.cover { try put(cover, "cover.jpg") }
        // What our signature was made on, exactly as it came: the mark is worked out from these two each time.
        if o.mark != nil, let signature = o.files[OfficialSeal.path], let manifest = o.files[UniversePackage.manifestPath] {
            try put(manifest, UniversePackage.manifestPath)
            try put(signature, OfficialSeal.path)
        }
        if !NotesSections.isEmpty(taken.notes) { try put(Data(taken.notes.utf8), "notes.md") }
        func keep<T: Encodable>(_ value: T, _ name: String) throws {
            try store.keep(value, seed.appendingPathComponent(name))
            step()
        }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        try keep(o.files[UniversePackage.voicesPath].flatMap { try? decoder.decode([String: VoiceProfile].self, from: $0) } ?? [:], "voices.json")
        try keep(taken.pronunciations, "pronunciations.json")
        if !taken.timeline.eras.isEmpty { try keep(taken.timeline, "timeline.json") }
        try keep(taken.world, "world.json")
        try keep(taken.guide, "looks.json")
        try keep(info, "info.json")
    }
}

/// Which file a universe on this phone came from, or was shared as (Engine/UniverseSeed.swift).
struct LibraryInfo: Codable, Hashable {
    var manifest: UniverseManifest
    /// Came inside the app. A signed file isn't noted here: StoryStore.isOfficial says whether a universe is ours.
    var curated = false
    /// Made on this phone: exporting again makes its next update instead of starting someone's own universe.
    var own = false
    var installed = Date()
    /// Only in a seed that was saved from a story here (Engine/StartingPoint.swift).
    var start: StartingPoint? = nil
    /// True when only starting points were saved so far, and nothing was ever shared from here.
    var unshared: Bool? = nil
}

extension StoryStore {
    func seedDir(_ u: UniverseMeta) -> URL { dir(u).appendingPathComponent("seed", isDirectory: true) }

    func timelineURL(_ u: UniverseMeta) -> URL { seedDir(u).appendingPathComponent("timeline.json") }

    /// The universe's eras; none for a universe with one time only, and for one made on this phone.
    /// Its eras hold looks, so it's only read when the seed's own can be.
    func timeline(for u: UniverseMeta) -> UniverseTimeline {
        guard FileManager.default.fileExists(atPath: timelineURL(u).path), !seedState(of: u).isBlocked else { return UniverseTimeline() }
        return load(UniverseTimeline.self, timelineURL(u)) ?? UniverseTimeline()
    }

    /// Marks a universe as shared from here, so the next export is update 2 of the same one. Its seed, when it has one,
    /// stays as it was and so does the seed's number: no story hears of an update.
    func markExported(_ m: UniverseManifest, from s: StoryMeta) {
        guard let u = universe(s.universeID) else { return }
        let info = libraryInfo(for: u)
        guard info == nil || info?.own == true || info?.manifest.id != m.id else { return }
        // Kept by an older build in the file the share now goes into.
        if hasSeed(u), let file = received(u) { store(file, seedInfoURL(u)) }
        store(LibraryInfo(manifest: m, curated: false, own: true, installed: info?.installed ?? Date()), libraryURL(u))
    }

    /// The universe's limit the DM keeps on every turn, when it has one (a kids-only universe).
    func ceilingRule(for s: StoryMeta) -> String? {
        universe(s.universeID).flatMap { ceiling(of: $0)?.dmRule }
    }
}
