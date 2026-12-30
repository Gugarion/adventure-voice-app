import Foundation

/// Where a story in a shared universe came from, kept as planted.json in the story's folder (never in meta.json,
/// which an older build re-saving would drop it from).
struct Planting: Codable, Equatable {
    var version = 1
    var universe: UUID
    /// The number of the universe's update the story was planted from or last took (Engine/UniverseSeed.swift); nil for a story planted before this
    /// file existed (its first update has no base: every difference is the host's choice).
    var universeVersion: Int?
    /// True once the story began from the universe's seed or took an update. A step back can take the number away, but
    /// not this: the update is offered again.
    var tookSeed: Bool? = nil
    /// The universe era the story started in (Core/UniverseEras.swift), kept for good. Nil: the universe as it is,
    /// because it had no eras when the story started.
    var era: String? = nil
    /// That era as it was when the story last took the universe's canon.
    var eraLabel: UniverseEraLabel? = nil
    var planted: Date
    var updated: Date? = nil
    /// Art files that came from the universe: the only ones an update may delete once nothing uses them.
    var plantedArt: [String] = []
}

/// What "Update from universe" put back on Undo. Kept as planting-undo.json until the next turn.
struct PlantingUndo: Codable {
    var world: World
    var looks: VisualGuide
    var voices: [String: VoiceProfile]
    var planting: Planting
    var baseWorld: World?
    var baseLooks: VisualGuide?
    /// The file's notes the story had.
    var baseNotes: String?
    /// Art files the update copied in, deleted again on Undo.
    var copiedArt: [String]
}

/// A story's link to its universe's canon (docs: the picture-foundation decision record, D1 and D3). A new story in
/// a universe with a seed gets a copy of the seed (world, looks, voices, pictures) and keeps that canon as its base
/// (base-world.json, LookFile.base), so a later "Update from universe" can tell what the universe changed from
/// what the story changed. Stories in a universe without a seed, or in none, have no planting.
extension StoryStore {
    func plantingURL(_ s: StoryMeta) -> URL { dir(s).appendingPathComponent("planted.json") }
    func baseWorldURL(_ s: StoryMeta) -> URL { dir(s).appendingPathComponent("base-world.json") }
    func baseLooksURL(_ s: StoryMeta) -> URL { dir(s).appendingPathComponent(LookFile.base) }
    func plantingUndoURL(_ s: StoryMeta) -> URL { dir(s).appendingPathComponent("planting-undo.json") }

    func savedPlanting(for s: StoryMeta) -> Planting? { load(Planting.self, plantingURL(s)) }
    func savePlanting(_ p: Planting, for s: StoryMeta) { store(p, plantingURL(s)) }

    /// The universe's canon as the story last took it, or nil for a legacy planting.
    func baseCanon(for s: StoryMeta) -> CanonRules.Canon? {
        guard let w = load(World.self, baseWorldURL(s)), let l = load(VisualGuide.self, baseLooksURL(s)) else { return nil }
        return CanonRules.Canon(world: w, looks: l.settled())
    }

    func saveBase(_ c: CanonRules.Canon, for s: StoryMeta) {
        store(c.world, baseWorldURL(s))
        store(c.looks, baseLooksURL(s))
    }

    func removeBase(for s: StoryMeta) {
        try? FileManager.default.removeItem(at: baseWorldURL(s))
        try? FileManager.default.removeItem(at: baseLooksURL(s))
        saveBaseNotes(nil, for: s)
    }

    /// For a story whose universe is gone. The pictures that came from it stay: the story's looks use them.
    func forgetPlanting(for s: StoryMeta) {
        removeBase(for: s)
        for url in [plantingURL(s), plantingUndoURL(s)] { try? FileManager.default.removeItem(at: url) }
    }

    /// The universe's canon now, at an era: its seed's world and looks with the era's changes. Nil for a universe
    /// without a seed, and for an era it no longer has.
    func universeCanon(_ u: UniverseMeta, era: String?) -> CanonRules.Canon? {
        let seed = seedDir(u)
        guard let looks = load(VisualGuide.self, seed.appendingPathComponent("looks.json")) else { return nil }
        var canon = CanonRules.Canon(world: load(World.self, seed.appendingPathComponent("world.json")) ?? World(), looks: looks)
        if era != nil {
            guard let then = CanonRules.resolve(canon, timeline: timeline(for: u), era: era)?.canon else { return nil }
            canon = then
        }
        // Someone else's universe, also one put here before ages from a file were marked.
        if origin(of: u) != nil { for i in canon.looks.entries.indices { canon.looks.entries[i].fromElsewhere() } }
        // What the file leaves unsaid of a body is filled in, the same way every time.
        for i in canon.looks.entries.indices where canon.looks.entries[i].kind == "character" {
            canon.looks.entries[i].write([], by: .app, clock: canon.looks.clock)
        }
        canon.looks = canon.looks.settled()
        return canon
    }

    /// True when the universe's version here no longer has the era the story started in. The story then keeps what it
    /// has and isn't offered updates: the universe without the era would undo everything the era changed.
    func universeEraGone(for p: Planting, in u: UniverseMeta) -> Bool {
        guard let era = p.era else { return false }
        return timeline(for: u).era(era) == nil
    }

    /// When a story takes place on its universe's timeline, for the DM: in the era as it was when the story last took the
    /// universe's canon. A story without an era in a universe that has
    /// them (started before it had any, or moved here) stands on the universe as it is before the first one, which is
    /// also what its updates compare with. Nil when neither the universe nor the story knows any eras.
    func storyTime(of s: StoryMeta, in u: UniverseMeta, timeline: UniverseTimeline) -> UniverseEraLabel? {
        if let p = savedPlanting(for: s), p.universe == u.id, let era = p.era { return p.eraLabel ?? timeline.era(era)?.label }
        return timeline.ordered.first.map {
            UniverseEraLabel(title: "Before \($0.title)", summary: "None of the universe's eras has begun.", order: .min)
        }
    }

    /// The seed's art files.
    func seedArt(_ u: UniverseMeta) -> [URL] {
        let art = seedDir(u).appendingPathComponent("art", isDirectory: true)
        return ((try? FileManager.default.contentsOfDirectory(at: art, includingPropertiesForKeys: nil)) ?? [])
            .sorted { $0.lastPathComponent < $1.lastPathComponent }
    }

    /// Gives a new story a copy of its universe's seed and keeps it as the story's base. Returns false when the
    /// universe has no seed: one made on this phone, before a starting point is saved. In a universe with eras the story
    /// starts in `era`, or in the earliest.
    @discardableResult
    func plant(_ u: UniverseMeta, in s: StoryMeta, era picked: String? = nil) -> Bool {
        let era = timeline(for: u).starting(picked)
        guard let canon = universeCanon(u, era: era?.id) else { return false }
        saveWorld(canon.world, for: s)
        saveVisualGuide(canon.looks, for: s)
        if let voices = load([String: VoiceProfile].self, seedDir(u).appendingPathComponent("voices.json")), !voices.isEmpty {
            saveVoices(voices.mapValues(\.planted), for: s)
        }
        let copied = copySeedArt(u, into: s, only: CanonRules.artFiles(canon))     // not the other eras' pictures
        saveBase(canon, for: s)
        saveBaseNotes(seedNotes(u), for: s)
        savePlanting(Planting(universe: u.id, universeVersion: seedNumber(u), tookSeed: true, era: era?.id, eraLabel: era?.label, planted: Date(),
                              plantedArt: copied), for: s)
        keepOrigins(of: s)
        return true
    }

    /// Copies the seed pictures in `only` into the story's art folder, never over a file already there.
    /// Returns the names copied.
    @discardableResult
    func copySeedArt(_ u: UniverseMeta, into s: StoryMeta, only: Set<String>) -> [String] {
        let fm = FileManager.default
        try? fm.createDirectory(at: artDir(s), withIntermediateDirectories: true)
        var copied: [String] = []
        for file in seedArt(u) where only.contains(file.lastPathComponent) {
            let to = artDir(s).appendingPathComponent(file.lastPathComponent)
            if !fm.fileExists(atPath: to.path), (try? fm.copyItem(at: file, to: to)) != nil { copied.append(file.lastPathComponent) }
        }
        return copied
    }

    /// The story's planting, nil when its universe has no seed (or it has none). A story in a seeded universe that
    /// was started before plantings were kept, or moved here from another universe, gets a legacy one the first
    /// time it's asked for (no version, no base): its first update is two-way.
    func planting(for s: StoryMeta) -> Planting? {
        let saved = savedPlanting(for: s)
        if let saved, saved.universe == s.universeID { return saved }
        guard let u = universe(s.universeID), universeCanon(u, era: nil) != nil else { return nil }
        if saved != nil {
            // What another universe planted is no base for this one; its pictures are swept once unused.
            removeBase(for: s)
            try? FileManager.default.removeItem(at: plantingUndoURL(s))
        }
        let p = Planting(universe: u.id, universeVersion: nil, planted: s.created, plantedArt: saved?.plantedArt ?? [])
        savePlanting(p, for: s)
        return p
    }

    /// True for a story that never took the starting point of its universe, made here.
    func hasOwnWorld(_ p: Planting?, in u: UniverseMeta) -> Bool {
        p?.universeVersion == nil && p?.tookSeed != true && startingPoint(u) != nil
    }

    /// True when the story's universe has an update the story hasn't taken: the badge on its row.
    func universeUpdateWaiting(for s: StoryMeta) -> Bool {
        // Checked for every story row on each refresh of Home: a few small files are read, never the seed.
        guard let u = universe(s.universeID), let have = seedNumber(u) else { return false }
        let saved = savedPlanting(for: s).flatMap { $0.universe == u.id ? $0 : nil }
        // One made here: a story that never took its starting point has a world of its own.
        if hasOwnWorld(saved, in: u) { return false }
        guard let p = saved else { return true }        // legacy or moved, not opened since
        return p.universeVersion != have && !universeEraGone(for: p, in: u)
    }
}

// MARK: Update from universe (host only, never automatic)

extension GameSession {
    /// What the host sees before updating.
    struct UniverseUpdate: Equatable {
        var universe: String
        /// The update the story has, nil when it was started before updates were counted.
        var from: Int?
        var to: Int?
        var plan: CanonRules.Plan
        /// The storyteller would read newer notes too. What they say isn't shown: they hold the story's secrets.
        var notesAreNewer = false
        /// The story never took the universe's starting point: it has a world of its own.
        var ownWorld = false

        var isEmpty: Bool { plan.isEmpty && !notesAreNewer }
    }

    /// The story's own canon now.
    var canon: CanonRules.Canon { CanonRules.Canon(world: world, looks: visualGuide) }

    /// What an update would do, or nil when the story has no universe to update from.
    func universeUpdate() -> UniverseUpdate? {
        guard let planting = store.planting(for: story), let u = store.universe(planting.universe),
              let theirs = store.universeCanon(u, era: planting.era) else { return nil }
        let host = WorldRules.Viewer.host(character: hostCharacterID, spoilers: worldSpoilers)
        // An entry the story has is shown only as this story shows it; the universe's view counts only for what's new.
        let ours = Set(world.entries.map(\.id))
        let seenMine = Set(WorldRules.view(world, for: host, openWorld: openWorld).map(\.id))
        let seenNew = Set(WorldRules.view(theirs.world, for: host, openWorld: openWorld).map(\.id)).subtracting(ours)
        let unseen = (world.entries.filter { !seenMine.contains($0.id) }
                      + theirs.world.entries.filter { !ours.contains($0.id) && !seenNew.contains($0.id) })
            .filter { $0.kind != .design }
        // Names the host doesn't know, the universe's new entries included.
        let both = World(entries: world.entries + theirs.world.entries.filter { !ours.contains($0.id) })
        let withheld = WorldRules.withheldNames(both, shown: both.entries.filter { seenMine.contains($0.id) || seenNew.contains($0.id) }
            .flatMap { [$0.name] + $0.aliases })
        let shownLooks = Set(Codex.visibleLooks(visualGuide.entries + theirs.looks.entries, hidden: unseen,
                                                withheld: withheld).map(\.key))
        let plan = CanonRules.plan(base: store.baseCanon(for: story), mine: canon, theirs: theirs,
                                   shownWorld: seenMine.union(seenNew), shownLooks: shownLooks)
        return UniverseUpdate(universe: u.name, from: planting.universeVersion, to: store.seedNumber(u), plan: plan,
                              notesAreNewer: store.notesAreNewer(u, for: story),
                              ownWorld: store.hasOwnWorld(planting, in: u))
    }

    /// Why there's nothing to update from, when it's because the story's era is gone from its universe.
    var universeEraGone: Bool {
        guard let p = store.planting(for: story), let u = store.universe(p.universe) else { return false }
        return store.universeEraGone(for: p, in: u)
    }

    /// True while the last update can still be undone (until the next turn).
    var canUndoUniverseUpdate: Bool { FileManager.default.fileExists(atPath: store.plantingUndoURL(story).path) }

    /// An update (or its Undo) waits while a turn is on its way: the turn would save over it, or end its Undo.
    var canChangeFromUniverse: Bool { phase != .thinking && !turnRunning }

    /// The story already has everything the universe's version offers: it counts as updated to that version, so the
    /// badge goes away (a new version that changed only the bible or the voices, a legacy story with nothing new).
    func noteUpToDate(with update: UniverseUpdate) {
        guard update.isEmpty, canChangeFromUniverse, var planting = store.planting(for: story),
              let u = store.universe(planting.universe), let theirs = store.universeCanon(u, era: planting.era),
              planting.universeVersion != update.to || store.baseCanon(for: story) == nil
                || store.baseNotes(for: story, in: u) != store.seedNotes(u) else { return }
        store.saveBase(theirs, for: story)
        planting.universeVersion = update.to
        planting.tookSeed = true
        planting.eraLabel = store.timeline(for: u).era(planting.era)?.label
        changingUniverse {
            store.saveBaseNotes(store.seedNotes(u), for: story)
            store.savePlanting(planting, for: story)
        }
        loadChapter()
    }

    /// Brings the universe's changes in: everything the plan adds or takes, and the conflicts in `useTheirs`.
    /// The universe's canon becomes the story's new base.
    func updateFromUniverse(useTheirs: Set<String>) {
        guard canChangeFromUniverse else { return }
        finishUniverseUpdate()                  // an earlier update's Undo ends here (its sweep first, then the planting is read)
        guard var planting = store.planting(for: story), let u = store.universe(planting.universe),
              let theirs = store.universeCanon(u, era: planting.era), let update = universeUpdate() else { return }
        let mine = canon
        let merged = CanonRules.apply(update.plan, mine: mine, theirs: theirs, useTheirs: useTheirs)
        let base = store.baseCanon(for: story)
        let copied = store.copySeedArt(u, into: story, only: CanonRules.artFiles(merged).subtracting(CanonRules.artFiles(mine)))
        let oldVoices = voices
        store.store(PlantingUndo(world: mine.world, looks: mine.looks, voices: oldVoices, planting: planting,
                                 baseWorld: base?.world, baseLooks: base?.looks,
                                 baseNotes: store.baseNotes(for: story, in: u), copiedArt: copied), store.plantingUndoURL(story))

        // Voices for characters that came in, when the story has none of its own for them.
        let added = Set(update.plan.added.filter { $0.area == .look }.map(\.key))
        if !added.isEmpty, let seedVoices = store.load([String: VoiceProfile].self, store.seedDir(u).appendingPathComponent("voices.json")) {
            var v = voices
            for key in added where v[key] == nil { if let p = seedVoices[key] { v[key] = p.planted } }
            replaceVoices(v)
        }
        world = merged.world
        store.saveWorld(merged.world, for: story)
        let before = visualGuide
        visualGuide = merged.looks
        store.saveVisualGuide(merged.looks, for: story)
        // A sheet that came with the update already shows the new look.
        offerRepaints(since: before) { before.entry($0.key)?.referenceImage == $0.referenceImage }
        store.saveBase(theirs, for: story)
        planting.universeVersion = update.to
        planting.tookSeed = true
        planting.eraLabel = store.timeline(for: u).era(planting.era)?.label
        planting.updated = Date()
        planting.plantedArt += copied.filter { !planting.plantedArt.contains($0) }
        changingUniverse {
            store.saveBaseNotes(store.seedNotes(u), for: story)
            store.savePlanting(planting, for: story)
        }
        loadChapter()
    }

    /// Puts the story back as it was before the last update.
    func undoUniverseUpdate() {
        guard canChangeFromUniverse, let undo = store.load(PlantingUndo.self, store.plantingUndoURL(story)) else { return }
        world = undo.world
        store.saveWorld(undo.world, for: story)
        let looks = undo.looks.settled()
        takeBackOffers(from: visualGuide, to: looks, offers: [])
        visualGuide = looks
        store.saveVisualGuide(visualGuide, for: story)
        replaceVoices(undo.voices)
        changingUniverse {
            if let w = undo.baseWorld, let l = undo.baseLooks {
                store.saveBase(CanonRules.Canon(world: w, looks: l), for: story)
            } else {
                store.removeBase(for: story)        // its notes too
            }
            store.saveBaseNotes(undo.baseNotes, for: story)
            store.savePlanting(undo.planting, for: story)
        }
        for name in undo.copiedArt { try? FileManager.default.removeItem(at: store.artDir(story).appendingPathComponent(name)) }
        try? FileManager.default.removeItem(at: store.plantingUndoURL(story))
        loadChapter()
    }

    /// A step back to a point from before the last update put the story's world and looks back as they were, so the
    /// update's record no longer fits them. While its Undo is kept, the base and planting from before it come back;
    /// later, the story forgets its base (the next update compares two-way and offers the universe's changes again).
    /// `notes`: the file's notes the story had at that point. They come back whatever put others in their place, and
    /// the universe's update is offered again.
    func steppedBack(to point: Date, notes: String? = nil) {
        guard let planted = store.savedPlanting(for: story) else { return }
        changingUniverse {
            if let updated = planted.updated, point < updated { forgetUpdate(notes: notes) }
            guard let notes, let u = store.universe(planted.universe), store.baseNotes(for: story, in: u) != notes,
                  var planting = store.savedPlanting(for: story) else { return }
            store.saveBaseNotes(notes, for: story)
            planting.universeVersion = nil
            store.savePlanting(planting, for: story)
        }
    }

    private func forgetUpdate(notes: String?) {
        guard var planting = store.savedPlanting(for: story) else { return }
        let undoURL = store.plantingUndoURL(story)
        if let undo = store.load(PlantingUndo.self, undoURL) {
            if let w = undo.baseWorld, let l = undo.baseLooks {
                store.saveBase(CanonRules.Canon(world: w, looks: l), for: story)
            } else {
                store.removeBase(for: story)
            }
            var before = undo.planting
            store.saveBaseNotes(undo.baseNotes, for: story)
            before.plantedArt = planting.plantedArt     // its pictures stay until the next sweep: a step back may use them
            store.savePlanting(before, for: story)
        } else {
            store.removeBase(for: story)
            store.saveBaseNotes(notes, for: story)
            planting.universeVersion = nil
            planting.updated = nil
            store.savePlanting(planting, for: story)
        }
        try? FileManager.default.removeItem(at: undoURL)
    }

    /// The Undo ends (the next turn, or another update): pictures from the universe that nothing uses any more go.
    func finishUniverseUpdate() {
        let url = store.plantingUndoURL(story)
        guard FileManager.default.fileExists(atPath: url.path) else { return }
        try? FileManager.default.removeItem(at: url)
        guard var planting = store.savedPlanting(for: story) else { return }
        // A look a step back would bring back keeps its pictures.
        let kept = store.rewindEntries(for: story).compactMap { store.restorePoint($0.id, for: story)?.point }
        var inUse = CanonRules.artFiles(canon).union(illustrations.map(\.file))
        for p in kept { inUse.formUnion(CanonRules.artFiles(CanonRules.Canon(world: p.world ?? World(), looks: p.guide))) }
        let gone = CanonRules.sweep(planted: planting.plantedArt, inUse: inUse)
        guard !gone.isEmpty else { return }
        for name in gone { try? FileManager.default.removeItem(at: store.artDir(story).appendingPathComponent(name)) }
        planting.plantedArt.removeAll { gone.contains($0) }
        store.savePlanting(planting, for: story)
    }
}
