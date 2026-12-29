import Foundation

/// A starting point: the seed of a universe made on this phone, saved from one of its stories. It holds what a shared
/// file of that story would, with the DM's secrets sealed, and is made the same way, so nothing goes in that a share
/// leaves out. The universe's notes and pronunciations are its own already and aren't in it.
///
/// Its number is the one a share would have had, so the two never use a number twice. seed/info.json marks it as made
/// here (`own`) and says which story it came from.
extension StoryStore {
    /// The details of the universe's starting point; nil without one, and for a seed that came with a file.
    func startingPoint(_ u: UniverseMeta) -> LibraryInfo? {
        load(LibraryInfo.self, seedInfoURL(u)).flatMap { $0.own ? $0 : nil }
    }

    /// True for a universe that began on this phone. Only such a one can have a starting point: a file's seed belongs to
    /// whoever made the file.
    func isMadeHere(_ u: UniverseMeta) -> Bool {
        if startingPoint(u) != nil { return true }
        guard !hasSeed(u), received(u) == nil else { return false }
        return libraryInfo(for: u)?.manifest.basedOn.isEmpty ?? true
    }

    /// The universe's stories as places to take a starting point from. Only their files are looked at: an older story's
    /// world isn't there until it opens.
    func startingPointSources(_ stories: [StoryMeta]) -> [StartingPointSource] {
        let store = StoryStore(lookingAt: self)
        return stories.filter { !store.looksState(of: $0).isBlocked }.map { s in
            guard let world = store.keptWorld(for: s) else { return StartingPointSource(story: s, state: .openFirst) }
            let bare = world.entries.isEmpty && store.visualGuide(for: s).entries.isEmpty
            return StartingPointSource(story: s, state: bare ? .nothing : .ready)
        }
    }

    /// The choices for a starting point as they're used: who died without the table knowing is still about in it. Left
    /// out, their name would show in the list of what's gone.
    func startingPointOptions(_ o: UniverseLibrary.ExportOptions, for s: StoryMeta) -> UniverseLibrary.ExportOptions {
        var o = o
        o.changed.merge(UniverseRules.secretlyEnded(world(for: s), base: baseCanon(for: s)?.world)) { _, back in back }
        return o
    }

    /// Its window's choices. What `startingPointOptions` keeps isn't counted as left out.
    func startingPointChoices(for s: StoryMeta) -> UniverseLibrary.Choices {
        var c = UniverseLibrary.choices(in: s, store: self)
        c.changedHidden -= UniverseRules.secretlyEnded(world(for: s), base: baseCanon(for: s)?.world).count
        c.changedHidden = max(0, c.changedHidden)
        return c
    }

    /// Saves `s` as it is now as what new stories in its universe begin with. No other story hears of it now: those that
    /// began from the last one are offered the changes. `step` is called after every change on disk.
    func saveStartingPoint(from s: StoryMeta, options o: UniverseLibrary.ExportOptions, voices: UniverseLibrary.VoiceAccess = .none,
                           step: () -> Void = {}) throws {
        guard let u = universe(s.universeID) else { throw DMError(message: "This story's universe was deleted.") }
        guard isMadeHere(u) else {
            throw DMError(message: "\(u.name) came from a shared file, and its stories start from that.")
        }
        guard keptWorld(for: s) != nil else { throw DMError(message: "Open \(s.title) once first.") }
        let o = startingPointOptions(o, for: s)
        let contents = try UniverseLibrary.contents(of: s, store: self, options: o, voices: voices)
        let opened = try UniverseLibrary.open(files: UniverseLibrary.read(contents, of: s, store: self, options: o, voices: voices).files)
        var taken = try UniverseLibrary.taken(from: opened)
        taken.guide = ownMarks(in: taken.guide, from: s, of: u)
        taken.notes = ""
        taken.pronunciations = []
        let info = LibraryInfo(manifest: opened.manifest, own: true, installed: libraryInfo(for: u)?.installed ?? Date(),
                               start: StartingPoint(story: s, leftOut: contents.leftOut))
        keepOrigins(of: s, in: u)
        try replaceSeed(of: u, step: step) { seed in
            try UniverseLibrary.writeSeed(opened, taken: taken, info: info, into: seed, store: self, step: step)
            try keepApproved(of: u, in: seed)
        }
        // The story has all of it: from now on it's compared with the starting point like the stories that begin there.
        guard let canon = universeCanon(u, era: nil), var p = planting(for: s) else { return }
        saveBase(canon, for: s)
        saveBaseNotes(nil, for: s)
        p.universeVersion = info.manifest.version
        p.tookSeed = true
        p.era = nil
        p.eraLabel = nil
        p.updated = Date()
        savePlanting(p, for: s)
        step()
    }
}

struct StartingPointSource: Identifiable, Equatable {
    enum State { case ready, nothing, openFirst }
    var story: StoryMeta
    var state: State
    var id: UUID { story.id }
}

/// What a starting point would hold, before it's saved. Pictures and clips are measured, not read.
struct StartingPointPreview: Equatable {
    var entries = 0
    var designs = 0
    var pictures = 0
    var voices = 0
    var bytes: Int64 = 0
    /// Entries that go along sealed.
    var hidden = 0
    var leftOut: [UniverseLibrary.LeftOut] = []
    /// Against the starting point there is; nil without one.
    var changes: CanonRules.Plan? = nil

    /// Can take a moment with a large world: call it off the main thread.
    static func read(_ s: StoryMeta, store: StoryStore, options o: UniverseLibrary.ExportOptions,
                     voices: UniverseLibrary.VoiceAccess = .none) throws -> StartingPointPreview {
        guard store.keptWorld(for: s) != nil else { throw DMError(message: "Open \(s.title) once first.") }
        let o = store.startingPointOptions(o, for: s)
        let c = try UniverseLibrary.contents(of: s, store: store, options: o, voices: voices)
        let (files, m) = try UniverseLibrary.read(c, of: s, store: store, options: o, voices: voices, namesOnly: true)
        func size(_ picture: String) -> Int64 {
            let there = try? FileManager.default.attributesOfItem(atPath: store.artDir(s).appendingPathComponent(picture).path)
            return (there?[.size] as? NSNumber)?.int64Value ?? 0
        }
        var out = StartingPointPreview()
        out.entries = c.part.world.entries.filter { $0.kind != .design }.count
        out.designs = m.counts.designs
        out.pictures = c.pictures.count
        out.voices = c.cast.count
        out.bytes = files.values.reduce(0) { $0 + Int64($1.count) }
            + (c.pictures + [c.cover].compactMap { $0 }).reduce(0) { $0 + size($1) }
            + Set(c.cast.values.filter { $0.engine == .custom }.map(\.voice)).reduce(0) { $0 + Int64(voices.clipBytes($1)) }
        out.hidden = UniversePages.hiddenCount(open: c.part.world, sealed: c.part.sealed)
        out.leftOut = c.leftOut
        if let u = store.universe(s.universeID), store.startingPoint(u) != nil, let old = store.universeCanon(u, era: nil) {
            let taken = try UniverseLibrary.taken(from: .init(manifest: m, files: files))
            out.changes = changes(from: old, to: CanonRules.Canon(world: taken.world, looks: taken.guide))
        }
        return out
    }

    /// Everything the new one changes. What it keeps hidden is counted and never named, and a name is the new one's: the
    /// old one may have used a name that's a secret now, or the other way round.
    static func changes(from old: CanonRules.Canon, to new: CanonRules.Canon) -> CanonRules.Plan {
        let hiddenThen = UniverseLibrary.Hidden(old.world), hiddenNow = UniverseLibrary.Hidden(new.world)
        var world: [String: String] = [:], looks: [String: String] = [:]
        for (canon, hides) in [(old, hiddenThen), (new, hiddenNow)] {
            for e in canon.world.entries {
                let shown = !hides.holds(key: e.id, name: e.name, design: e.kind == .design) && !hiddenNow.holds(key: e.id, name: e.name)
                world[e.id] = shown ? e.name : nil
            }
            for e in canon.looks.entries {
                let shown = !hides.holds(key: e.key, name: e.name, design: e.kind == SharedDesignRules.kind)
                    && !hiddenNow.holds(key: e.key, name: e.name)
                looks[e.key] = shown ? e.name : nil
            }
        }
        var plan = CanonRules.plan(base: old, mine: old, theirs: new, shownWorld: Set(world.keys), shownLooks: Set(looks.keys))
        func named(_ c: CanonRules.Change) -> CanonRules.Change {
            var c = c
            switch c.area {
            case .world: c.name = world[c.key]
            case .look: c.name = looks[c.key]
            case .style: break
            }
            return c
        }
        plan.added = plan.added.map(named)
        plan.changed = plan.changed.map(named)
        plan.removed = plan.removed.map(named)
        return plan
    }
}
