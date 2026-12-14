import Foundation

/// Where a story in a shared universe came from, kept as planted.json in the story's folder (never in meta.json,
/// which an older build re-saving would drop it from).
struct Planting: Codable, Equatable {
    var version = 1
    var universe: UUID
    /// The universe's version the story was planted from or last updated to; nil for a story planted before this
    /// file existed (its first update has no base: every difference is the host's choice).
    var universeVersion: Int?
    /// The universe era the story started in (universe eras come later; nil means the universe as it is).
    var era: String? = nil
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
    /// Art files the update copied in, deleted again on Undo.
    var copiedArt: [String]
}

/// A story's link to its universe's canon (docs: the picture-foundation decision record, D1 and D3). A new story in
/// a universe with a seed gets a copy of the seed (world, looks, voices, pictures) and keeps that canon as its base
/// (base-world.json, base-looks.json), so a later "Update from universe" can tell what the universe changed from
/// what the story changed. Stories without a universe, or in one made on this phone, have no planting.
extension StoryStore {
    func plantingURL(_ s: StoryMeta) -> URL { dir(s).appendingPathComponent("planted.json") }
    func baseWorldURL(_ s: StoryMeta) -> URL { dir(s).appendingPathComponent("base-world.json") }
    func baseLooksURL(_ s: StoryMeta) -> URL { dir(s).appendingPathComponent("base-looks.json") }
    func plantingUndoURL(_ s: StoryMeta) -> URL { dir(s).appendingPathComponent("planting-undo.json") }

    func savedPlanting(for s: StoryMeta) -> Planting? { load(Planting.self, plantingURL(s)) }
    func savePlanting(_ p: Planting, for s: StoryMeta) { store(p, plantingURL(s)) }

    /// The universe's canon as the story last took it, or nil for a legacy planting.
    func baseCanon(for s: StoryMeta) -> CanonRules.Canon? {
        guard let w = load(World.self, baseWorldURL(s)), let l = load(VisualGuide.self, baseLooksURL(s)) else { return nil }
        return CanonRules.Canon(world: w, looks: l)
    }

    func saveBase(_ c: CanonRules.Canon, for s: StoryMeta) {
        store(c.world, baseWorldURL(s))
        store(c.looks, baseLooksURL(s))
    }

    func removeBase(for s: StoryMeta) {
        try? FileManager.default.removeItem(at: baseWorldURL(s))
        try? FileManager.default.removeItem(at: baseLooksURL(s))
    }

    /// The universe's canon now: its seed's world and looks. Nil for a universe without a seed.
    func universeCanon(_ u: UniverseMeta) -> CanonRules.Canon? {
        let seed = seedDir(u)
        guard let looks = load(VisualGuide.self, seed.appendingPathComponent("looks.json")) else { return nil }
        return CanonRules.Canon(world: load(World.self, seed.appendingPathComponent("world.json")) ?? World(), looks: looks)
    }

    /// The seed's art files.
    func seedArt(_ u: UniverseMeta) -> [URL] {
        let art = seedDir(u).appendingPathComponent("art", isDirectory: true)
        return ((try? FileManager.default.contentsOfDirectory(at: art, includingPropertiesForKeys: nil)) ?? [])
            .sorted { $0.lastPathComponent < $1.lastPathComponent }
    }

    /// Gives a new story a copy of its universe's seed and keeps it as the story's base. Returns false when the
    /// universe has no seed (one made on this phone), so the caller can fall back.
    @discardableResult
    func plant(_ u: UniverseMeta, in s: StoryMeta) -> Bool {
        guard let canon = universeCanon(u) else { return false }
        saveWorld(canon.world, for: s)
        saveVisualGuide(canon.looks, for: s)
        if let voices = load([String: VoiceProfile].self, seedDir(u).appendingPathComponent("voices.json")), !voices.isEmpty {
            saveVoices(voices, for: s)
        }
        let copied = copySeedArt(u, into: s, only: nil)
        saveBase(canon, for: s)
        savePlanting(Planting(universe: u.id, universeVersion: libraryInfo(for: u)?.manifest.version, planted: Date(),
                              plantedArt: copied), for: s)
        return true
    }

    /// Copies seed pictures into the story's art folder (`only` limits which), never over a file already there.
    /// Returns the names copied.
    @discardableResult
    func copySeedArt(_ u: UniverseMeta, into s: StoryMeta, only: Set<String>?) -> [String] {
        let fm = FileManager.default
        try? fm.createDirectory(at: artDir(s), withIntermediateDirectories: true)
        var copied: [String] = []
        for file in seedArt(u) where only?.contains(file.lastPathComponent) ?? true {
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
        guard let u = universe(s.universeID), universeCanon(u) != nil else { return nil }
        if saved != nil {
            // What another universe planted is no base for this one; its pictures are swept once unused.
            removeBase(for: s)
            try? FileManager.default.removeItem(at: plantingUndoURL(s))
        }
        let p = Planting(universe: u.id, universeVersion: nil, planted: s.created, plantedArt: saved?.plantedArt ?? [])
        savePlanting(p, for: s)
        return p
    }

    /// True when the story's universe has a version the story hasn't been updated to: the badge on its row.
    func universeUpdateWaiting(for s: StoryMeta) -> Bool {
        guard let u = universe(s.universeID), universeCanon(u) != nil, let have = libraryInfo(for: u)?.manifest.version else { return false }
        guard let p = savedPlanting(for: s), p.universe == u.id else { return true }   // legacy or moved, not opened since
        return p.universeVersion != have
    }
}

// MARK: Update from universe (host only, never automatic)

extension GameSession {
    /// What the host sees before updating.
    struct UniverseUpdate: Equatable {
        var universe: String
        /// The universe version the story has, nil when it was started before versions were kept.
        var from: Int?
        var to: Int?
        var plan: CanonRules.Plan
    }

    /// The story's own canon now.
    var canon: CanonRules.Canon { CanonRules.Canon(world: world, looks: visualGuide) }

    /// What an update would do, or nil when the story has no universe to update from.
    func universeUpdate() -> UniverseUpdate? {
        guard let planting = store.planting(for: story), let u = store.universe(planting.universe),
              let theirs = store.universeCanon(u) else { return nil }
        let host = WorldRules.Viewer.host(character: hostCharacterID, spoilers: worldSpoilers)
        let seenMine = Set(WorldRules.view(world, for: host, openWorld: openWorld).map(\.id))
        let seenTheirs = Set(WorldRules.view(theirs.world, for: host, openWorld: openWorld).map(\.id))
        let unseen = (world.entries.filter { !seenMine.contains($0.id) } + theirs.world.entries.filter { !seenTheirs.contains($0.id) })
            .filter { $0.kind != .design }
        let shownLooks = Set(Codex.visibleLooks(visualGuide.entries + theirs.looks.entries, hidden: unseen).map(\.key))
        let plan = CanonRules.plan(base: store.baseCanon(for: story), mine: canon, theirs: theirs,
                                   shownWorld: seenMine.union(seenTheirs), shownLooks: shownLooks)
        return UniverseUpdate(universe: u.name, from: planting.universeVersion, to: store.libraryInfo(for: u)?.manifest.version, plan: plan)
    }

    /// True while the last update can still be undone (until the next turn).
    var canUndoUniverseUpdate: Bool { FileManager.default.fileExists(atPath: store.plantingUndoURL(story).path) }

    /// Brings the universe's changes in: everything the plan adds or takes, and the conflicts in `useTheirs`.
    /// The universe's canon becomes the story's new base.
    func updateFromUniverse(useTheirs: Set<String>) {
        guard var planting = store.planting(for: story), let u = store.universe(planting.universe),
              let theirs = store.universeCanon(u), let update = universeUpdate() else { return }
        finishUniverseUpdate()                  // an earlier update's Undo ends here
        let mine = canon
        let merged = CanonRules.apply(update.plan, mine: mine, theirs: theirs, useTheirs: useTheirs)
        let base = store.baseCanon(for: story)
        let copied = store.copySeedArt(u, into: story, only: CanonRules.artFiles(merged).subtracting(CanonRules.artFiles(mine)))
        let oldVoices = voices
        store.store(PlantingUndo(world: mine.world, looks: mine.looks, voices: oldVoices, planting: planting,
                                 baseWorld: base?.world, baseLooks: base?.looks, copiedArt: copied), store.plantingUndoURL(story))

        // Voices for characters that came in, when the story has none of its own for them.
        let added = Set(update.plan.added.filter { $0.area == .look }.map(\.key))
        if !added.isEmpty, let seedVoices = store.load([String: VoiceProfile].self, store.seedDir(u).appendingPathComponent("voices.json")) {
            var v = voices
            for key in added where v[key] == nil { if let p = seedVoices[key] { v[key] = p } }
            if v != voices { voices = v; store.saveVoices(v, for: story) }
        }
        world = merged.world
        store.saveWorld(merged.world, for: story)
        visualGuide = merged.looks
        store.saveVisualGuide(merged.looks, for: story)
        store.saveBase(theirs, for: story)
        planting.universeVersion = update.to
        planting.updated = Date()
        planting.plantedArt += copied.filter { !planting.plantedArt.contains($0) }
        store.savePlanting(planting, for: story)
        rebuildEntries()
    }

    /// Puts the story back as it was before the last update.
    func undoUniverseUpdate() {
        guard let undo = store.load(PlantingUndo.self, store.plantingUndoURL(story)) else { return }
        world = undo.world
        store.saveWorld(undo.world, for: story)
        visualGuide = undo.looks
        store.saveVisualGuide(undo.looks, for: story)
        if voices != undo.voices { voices = undo.voices; store.saveVoices(undo.voices, for: story) }
        if let w = undo.baseWorld, let l = undo.baseLooks {
            store.saveBase(CanonRules.Canon(world: w, looks: l), for: story)
        } else {
            store.removeBase(for: story)
        }
        store.savePlanting(undo.planting, for: story)
        for name in undo.copiedArt { try? FileManager.default.removeItem(at: store.artDir(story).appendingPathComponent(name)) }
        try? FileManager.default.removeItem(at: store.plantingUndoURL(story))
        rebuildEntries()
    }

    /// The Undo ends (the next turn, or another update): pictures from the universe that nothing uses any more go.
    func finishUniverseUpdate() {
        let url = store.plantingUndoURL(story)
        guard FileManager.default.fileExists(atPath: url.path) else { return }
        try? FileManager.default.removeItem(at: url)
        guard var planting = store.savedPlanting(for: story) else { return }
        let inUse = CanonRules.artFiles(canon).union(illustrations.map(\.file))
        let gone = CanonRules.sweep(planted: planting.plantedArt, inUse: inUse)
        guard !gone.isEmpty else { return }
        for name in gone { try? FileManager.default.removeItem(at: store.artDir(story).appendingPathComponent(name)) }
        planting.plantedArt.removeAll { gone.contains($0) }
        store.savePlanting(planting, for: story)
    }
}
