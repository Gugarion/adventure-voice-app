import Foundation

/// A universe's seed: everything its new stories begin with, in one folder. It came with the universe's file, or was
/// saved from a story here (Engine/StartingPoint.swift). A newer one replaces that folder whole and touches nothing
/// else, so what was written while playing is never at risk.
///
/// Where it came from is kept inside, as seed/info.json. library.json beside the seed says what the universe is to
/// others. Sharing it from here moves that number up although the seed stays as it was, so stories are compared with
/// the seed's own. For a universe that wasn't shared from here it's a copy of info.json: older builds, on another
/// phone too, know a universe only by it.
extension StoryStore {
    func seedInfoURL(_ u: UniverseMeta) -> URL { seedDir(u).appendingPathComponent("info.json") }
    func libraryURL(_ u: UniverseMeta) -> URL { dir(u).appendingPathComponent("library.json") }

    /// True when the universe has a seed: it came from a file, or it has a starting point. Looked for, not read.
    func hasSeed(_ u: UniverseMeta) -> Bool {
        FileManager.default.fileExists(atPath: seedDir(u).appendingPathComponent("looks.json").path)
    }

    /// The file the universe was installed or last updated from.
    func received(_ u: UniverseMeta) -> LibraryInfo? {
        let older = load(LibraryInfo.self, libraryURL(u)).flatMap { $0.own ? nil : $0 }
        guard let info = load(LibraryInfo.self, seedInfoURL(u)), !info.own else { return older }
        // An older build may have updated it since, on another phone.
        if let older, older.manifest.version > info.manifest.version { return older }
        return info
    }

    /// What the universe is called and numbered to others: its own share, or else the file it came from.
    func libraryInfo(for u: UniverseMeta) -> LibraryInfo? {
        let own = load(LibraryInfo.self, libraryURL(u)).flatMap { $0.own ? $0 : nil }
        // Saving a starting point was stopped just before library.json: its number is taken all the same.
        if let start = startingPoint(u), start.manifest.version > own?.manifest.version ?? 0 { return start }
        return own ?? received(u)
    }

    /// The file the seed came from: its id and number. One shared from here by an older build no longer has that file's
    /// details, but the share names what it was based on. A universe made here has none.
    func origin(of u: UniverseMeta) -> (id: UUID, version: Int)? {
        if let m = received(u)?.manifest { return (m.id, m.version) }
        return libraryInfo(for: u)?.manifest.basedOn.last.map { ($0.id, $0.version) }
    }

    /// The number a story's planted number is compared with; nil without a seed.
    func seedNumber(_ u: UniverseMeta) -> Int? {
        guard hasSeed(u) else { return nil }
        if let start = startingPoint(u) { return start.manifest.version }
        return origin(of: u)?.version ?? libraryInfo(for: u)?.manifest.version
    }

    /// The universe here that a file with this id belongs to: the one it came from, or the one shared from here.
    func universe(ofFile id: UUID) -> UniverseMeta? {
        let all = universes()
        return all.first { origin(of: $0)?.id == id } ?? all.first { libraryInfo(for: $0)?.manifest.id == id }
    }

    /// The number of the update of that file this phone has; nil when it isn't here.
    func version(ofFile id: UUID) -> Int? {
        guard let u = universe(ofFile: id) else { return nil }
        if let from = origin(of: u), from.id == id { return from.version }
        return libraryInfo(for: u)?.manifest.version
    }

    /// A ready-made universe that an older build put here has its notes and pronunciations in the universe's own files
    /// only. The same update of it in the app tells which of them came with it, once, so later updates can bring
    /// those up to date and leave the player's alone. A seed with its own details was put here by this build: its
    /// notes and pronunciations are apart already, and the universe may have begun as an earlier update.
    /// Stopped halfway, it's done again from the start.
    func takeOver(_ m: UniverseManifest, notes: String, pronunciations: [Pronunciation], step: () -> Void = {}) throws {
        guard let u = universe(ofFile: m.id), hasSeed(u), load(LibraryInfo.self, seedInfoURL(u)) == nil,
              let from = origin(of: u), from.id == m.id, from.version == m.version, beganNotes(u) == nil else { return }
        if !NotesSections.isEmpty(notes) {
            try Data(notes.utf8).write(to: seedNotesURL(u), options: .atomic)
            step()
        }
        let file = dir(u).appendingPathComponent("pronunciations.json")
        let own = loadList(Pronunciation.self, file) ?? []
        // One the player took out stays out. One that's in the seed was moved there before a stop.
        let there = own + (loadList(Pronunciation.self, seedPronunciationsURL(u)) ?? [])
        let ours = pronunciations.filter { p in there.contains { $0.isSameTerm(as: p) } }
        try keep(ours, seedPronunciationsURL(u))
        step()
        try keep(own.filter { p in !ours.contains { $0.saysTheSame(as: p) } }, file)
        step()
        try Data(notes.utf8).write(to: beganNotesURL(u), options: .atomic)      // last: it says that all of this is done
        step()
    }

    func seedPronunciationsURL(_ u: UniverseMeta) -> URL { seedDir(u).appendingPathComponent("pronunciations.json") }

    /// How to say the names that came with the universe's file. The players' own entries come before them.
    func seedPronunciations(for s: StoryMeta) -> [Pronunciation] {
        guard let u = universe(s.universeID) else { return [] }
        return (loadList(Pronunciation.self, seedPronunciationsURL(u)) ?? []).map { var p = $0; p.scope = .universe; return p }
    }

    /// The universe's limit: its own, or the one of the file it came from.
    func ceiling(of u: UniverseMeta) -> UniverseManifest.ContentCeiling? {
        libraryInfo(for: u)?.manifest.ceiling ?? received(u)?.manifest.ceiling
    }

    // MARK: Replacing it

    private var oldSeed: String { ".seed-old" }
    /// Something being built, before it goes to its place. `finishInstalls` clears what a stop left behind.
    private var newFolder: String { ".new-" }

    /// Lets `build` fill a folder of its own, out of sight. It changes nothing else, so it needn't be on the main thread.
    func prepare(_ build: (URL) throws -> Void) throws -> URL {
        let new = universeRoot.appendingPathComponent(newFolder + UUID().uuidString, isDirectory: true)
        do {
            try FileManager.default.createDirectory(at: new, withIntermediateDirectories: true)
            try build(new)
        } catch {
            try? FileManager.default.removeItem(at: new)
            throw error
        }
        return new
    }

    /// Replaces the seed in one go. `build` writes the new one into the folder it's given; until that is complete the
    /// old one stays. `step` is called after every change on disk.
    func replaceSeed(of u: UniverseMeta, step: () -> Void = {}, build: (URL) throws -> Void) throws {
        try replaceSeed(of: u, with: prepare(build), step: step)
    }

    /// Puts a prepared seed in place. A stop at any point leaves the old one or the new one.
    func replaceSeed(of u: UniverseMeta, with new: URL, step: () -> Void = {}) throws {
        let fm = FileManager.default
        finishSeedSwap(u)
        let old = dir(u).appendingPathComponent(oldSeed, isDirectory: true)
        do {
            if fm.fileExists(atPath: seedDir(u).path) {
                try fm.moveItem(at: seedDir(u), to: old)
                step()
            }
            try fm.moveItem(at: new, to: seedDir(u))
            step()
        } catch {
            finishSeedSwap(u)
            try? fm.removeItem(at: new)
            throw error
        }
        // A stop before this does no harm: the seed's own details count (received, libraryInfo).
        if var info = load(LibraryInfo.self, seedInfoURL(u)), info.own || load(LibraryInfo.self, libraryURL(u))?.own != true {
            let shared = load(LibraryInfo.self, libraryURL(u))
            if info.own, shared == nil || shared?.unshared == true { info.unshared = true }
            info.start = nil
            store(info, libraryURL(u))
            step()
        }
        try? fm.removeItem(at: old)
        step()
    }

    /// Clears up after a replacement that was stopped: the old seed comes back unless the new one is in place.
    func finishSeedSwap(_ u: UniverseMeta) {
        let fm = FileManager.default
        let old = dir(u).appendingPathComponent(oldSeed, isDirectory: true)
        if fm.fileExists(atPath: old.path) {
            if !fm.fileExists(atPath: seedDir(u).path) { try? fm.moveItem(at: old, to: seedDir(u)) }
            if fm.fileExists(atPath: seedDir(u).path) { try? fm.removeItem(at: old) }
        }
    }

    /// The same for every universe, when the stories are opened.
    func finishInstalls() {
        let fm = FileManager.default
        for name in (try? fm.contentsOfDirectory(atPath: universeRoot.path)) ?? [] where name.hasPrefix(newFolder) {
            try? fm.removeItem(at: universeRoot.appendingPathComponent(name, isDirectory: true))
        }
        for u in universes() { finishSeedSwap(u) }
    }

    /// Makes a universe of a prepared folder. It appears complete, or not at all.
    func createUniverse(_ u: UniverseMeta, from new: URL, step: () -> Void = {}) throws {
        do {
            try keep(u, new.appendingPathComponent("universe.json"))
            step()
            try FileManager.default.moveItem(at: new, to: dir(u))
            step()
        } catch {
            try? FileManager.default.removeItem(at: new)
            throw error
        }
    }
}

// MARK: Which files a story came from

/// A story keeps the ids of the universe files its world came from, also when it's moved or its universe is deleted: one
/// of them may be blocked later, and then the story can't be shared either.
extension StoryStore {
    private var cameFrom: String { "came-from.json" }

    /// Every file that is in this universe: its own, those that one was based on, and those of a story whose world became
    /// its starting point.
    func origins(of u: UniverseMeta) -> Set<UUID> {
        var ids = Set(loadList(UUID.self, dir(u).appendingPathComponent(cameFrom)) ?? [])
        for m in [received(u)?.manifest, libraryInfo(for: u)?.manifest].compactMap({ $0 }) {
            ids.insert(m.id)
            ids.formUnion(m.basedOn.map(\.id))
        }
        return ids
    }

    func origins(of s: StoryMeta) -> Set<UUID> {
        let kept = Set(loadList(UUID.self, dir(s).appendingPathComponent(cameFrom)) ?? [])
        return Set([s.universeID, savedPlanting(for: s)?.universe]).compactMap { universe($0) }.reduce(kept) { $0.union(origins(of: $1)) }
    }

    func keepOrigins(of s: StoryMeta) { note(origins(of: s), in: dir(s)) }

    /// The universe's stories will begin with the world of `s`.
    func keepOrigins(of s: StoryMeta, in u: UniverseMeta) {
        let ids = origins(of: s)
        if !ids.isSubset(of: origins(of: u)) { note(ids, in: dir(u)) }
    }

    private func note(_ ids: Set<UUID>, in folder: URL) {
        let url = folder.appendingPathComponent(cameFrom), there = Set(loadList(UUID.self, url) ?? [])
        guard !ids.isSubset(of: there) else { return }
        store(ids.union(there).sorted { $0.uuidString < $1.uuidString }, url)
    }

    func move(_ story: StoryMeta, to u: UniverseMeta?) {
        keepOrigins(of: story)
        var s = story
        s.universeID = u?.id
        save(s, played: false)
    }
}
