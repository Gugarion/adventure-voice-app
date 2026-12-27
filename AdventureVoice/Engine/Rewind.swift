import Foundation

/// Everything needed to put a story back to just before one move. Taken when a move goes to the DM and
/// kept once the turn has worked. The conversation itself isn't copied: chapters only ever grow, so a point
/// remembers how many messages there were and a fingerprint of the last one. Bibles are stored once per
/// version, by fingerprint, in the story's rewind folder.
struct RestorePoint: Codable, Identifiable {
    /// The world to put back: the point's own, or an older point's lore moved over the way a story's is.
    var worldToRestore: World? { world ?? lore.map { WorldRules.migrate(lore: $0, guide: guide.entries) } }

    var id = UUID()
    var created = Date()
    var label: String               // "Sam (Mira): We go into the room to unlock the cabinet"
    var move: String?               // given back in the text box when undone (nil for hidden messages)
    var speakerID: UUID?
    var actors: [UUID] = []
    var sent: String                // exactly what went to the DM, for "Redo DM reply"
    var story: StoryMeta
    var messageCount: Int
    var lastMessage: String?        // fingerprint of the chapter's last message before the move
    var bible: String               // fingerprint of the bible text
    var universeBible: String?
    var universeSaved: String? = nil   // fingerprint of the universe's own notes as this turn's DM saved them
    var baseNotes: String? = nil    // fingerprint of the file's notes the story had
    var party: Party
    var guide: VisualGuide
    var world: World? = nil         // nil in points saved before the world record
    var lore: [LoreEntry]? = nil    // only in those older points: moved over when one is restored
    var pronunciations: [Pronunciation]
    var illustrations: [Illustration]
    var hostNotes: [String]
    var typedNotes: [String]? = nil    // those of them that a person wrote: an undo doesn't lose them
    var words: String? = nil        // what the player wrote, when `sent` says it in the app's own form
    var round: [UUID: String]? = nil   // the moves `sent` was made of, for a round or a clash
    var away: Bool? = nil           // the move came from a phone of the player's own, connected or not since
    var rulesWaiting: Bool? = nil   // an Apply now's point: changed table rules were waiting for the DM too
}

/// The list shown in "Step back further": newest last on disk, newest first on screen.
struct RewindEntry: Codable, Identifiable, Hashable {
    var id: UUID
    var created: Date
    var label: String
    var bible: String
    var universeBible: String?
    var universeSaved: String? = nil
    var baseNotes: String? = nil
    var speakerID: UUID? = nil      // whose move it was before (nil in stories from before this was kept)
    var applied: Bool? = nil        // the point before an Apply now (ApplyNow), not before a move
}

extension StoryStore {
    private func rewindDir(_ s: StoryMeta) -> URL { dir(s).appendingPathComponent("rewind", isDirectory: true) }
    private func rewindIndexURL(_ s: StoryMeta) -> URL { rewindDir(s).appendingPathComponent("index.json") }
    private func pointURL(_ id: UUID, _ s: StoryMeta) -> URL { rewindDir(s).appendingPathComponent("\(id.uuidString).json") }
    private func textURL(_ hash: String, _ s: StoryMeta) -> URL { rewindDir(s).appendingPathComponent("texts/\(hash).md") }

    /// The story's restore points, oldest first.
    func rewindEntries(for s: StoryMeta) -> [RewindEntry] {
        loadList(RewindEntry.self, rewindIndexURL(s)) ?? []
    }

    /// Saves a restore point with the texts it needs. Nobody can step back to it until it's listed.
    func writeRestorePoint(_ p: RestorePoint, bible: String, universeBible: String?, for s: StoryMeta) {
        let base = universe(s.universeID).flatMap { baseNotes(for: s, in: $0) }
        let texts: [(String?, String?)] = [(p.bible, bible), (p.universeBible, universeBible), (p.baseNotes, base)]
        for (hash, text) in texts {
            guard let hash, let text else { continue }
            keepText(text, hash, s)
        }
        store(p, pointURL(p.id, s))
    }

    private func keepText(_ text: String, _ hash: String, _ s: StoryMeta) {
        let url = textURL(hash, s)
        guard !FileManager.default.fileExists(atPath: url.path) else { return }
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        writeText(text, to: url)
    }

    private func text(_ hash: String?, _ s: StoryMeta) -> String? {
        hash.flatMap { try? String(contentsOf: textURL($0, s), encoding: .utf8) }
    }

    /// The turn that began at this point is about to save the universe's own notes as `own`.
    func noteUniverseSaved(_ own: String, at id: UUID, for s: StoryMeta) {
        guard var p = load(RestorePoint.self, pointURL(id, s)) else { return }
        let hash = RewindRules.digest(own)
        keepText(own, hash, s)
        p.universeSaved = hash
        store(p, pointURL(id, s))
    }

    /// The universe's own notes without what this story's turns wrote into them since a point. Other stories share
    /// them, so what those wrote since stays.
    func universeBible(_ u: UniverseMeta, without undone: [UUID], for s: StoryMeta) -> String {
        undone.reversed().reduce(universeBible(u)) { notes, id in
            guard let p = load(RestorePoint.self, pointURL(id, s)), p.story.universeID == u.id,
                  let before = text(p.universeBible, s), let after = text(p.universeSaved, s) else { return notes }
            return NotesLayers.takingBack(notes, wrote: after, over: before)
        }
    }

    /// The file's notes the story had at a point.
    func baseNotes(at p: RestorePoint, for s: StoryMeta) -> String? { text(p.baseNotes, s) }

    /// The turn after a saved restore point landed: players can step back to it now. Only the newest ones are kept.
    /// Listing it again changes nothing.
    func listRestorePoint(_ id: UUID, for s: StoryMeta) {
        let listed = rewindEntries(for: s)
        guard !listed.contains(where: { $0.id == id }), let p = load(RestorePoint.self, pointURL(id, s)) else { return }
        let entry = RewindEntry(id: p.id, created: p.created, label: p.label, bible: p.bible, universeBible: p.universeBible,
                                universeSaved: p.universeSaved, baseNotes: p.baseNotes, speakerID: p.speakerID, applied: p.sent == ApplyNow.tag ? true : nil)
        let (kept, dropped) = RewindRules.prune(listed + [entry])
        for d in dropped { try? FileManager.default.removeItem(at: pointURL(d.id, s)) }
        store(kept, rewindIndexURL(s))
        if !dropped.isEmpty { removeUnusedTexts(kept, s) }
    }

    /// Removes the restore points that were never listed (their turn didn't land), but the one of a turn still on
    /// its way.
    func sweepRestorePoints(keeping pending: UUID?, for s: StoryMeta) {
        let listed = rewindEntries(for: s)
        let unlisted = unlistedPoints(listed, s).filter { $0 != pending }
        guard !unlisted.isEmpty else { return }
        for id in unlisted { try? FileManager.default.removeItem(at: pointURL(id, s)) }
        removeUnusedTexts(listed, s)
    }

    private func unlistedPoints(_ listed: [RewindEntry], _ s: StoryMeta) -> [UUID] {
        let known = Set(listed.map(\.id))
        return ((try? FileManager.default.contentsOfDirectory(at: rewindDir(s), includingPropertiesForKeys: nil)) ?? [])
            .filter { $0.pathExtension == "json" }
            .compactMap { UUID(uuidString: $0.deletingPathExtension().lastPathComponent) }
            .filter { !known.contains($0) }
    }

    /// A restore point and the bible texts it was taken with.
    func restorePoint(_ id: UUID, for s: StoryMeta) -> (point: RestorePoint, bible: String, universeBible: String?)? {
        guard let p = load(RestorePoint.self, pointURL(id, s)),
              let bible = try? String(contentsOf: textURL(p.bible, s), encoding: .utf8) else { return nil }
        return (p, bible, text(p.universeBible, s))
    }

    /// Removes a restore point and every one after it (the story has gone back to before them).
    func dropRestorePoints(from id: UUID, for s: StoryMeta) {
        let all = rewindEntries(for: s)
        guard let i = all.firstIndex(where: { $0.id == id }) else { return }
        for e in all[i...] { try? FileManager.default.removeItem(at: pointURL(e.id, s)) }
        let kept = Array(all[..<i])
        store(kept, rewindIndexURL(s))
        removeUnusedTexts(kept, s)
    }

    private func removeUnusedTexts(_ kept: [RewindEntry], _ s: StoryMeta) {
        var used = Set(kept.flatMap { [$0.bible, $0.universeBible, $0.universeSaved, $0.baseNotes].compactMap { $0 } })
        // A turn on its way needs its texts too, and its point isn't listed yet.
        for p in unlistedPoints(kept, s).compactMap({ load(RestorePoint.self, pointURL($0, s)) }) {
            used.formUnion([p.bible, p.universeBible, p.universeSaved, p.baseNotes].compactMap { $0 })
        }
        let folder = rewindDir(s).appendingPathComponent("texts", isDirectory: true)
        for f in (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
        where !used.contains(f.deletingPathExtension().lastPathComponent) {
            try? FileManager.default.removeItem(at: f)
        }
    }

    /// Chapter files (and their frozen start-of-chapter copies) after a chapter, once the story steps back before them.
    func removeChapters(after chapter: Int, for s: StoryMeta) {
        let folder = dir(s).appendingPathComponent("chapters", isDirectory: true)
        for f in (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? [] {
            let name = f.lastPathComponent
            guard name.hasPrefix("ch") else { continue }
            let digits = name.dropFirst(2).prefix { $0.isNumber }
            if let n = Int(digits), n > chapter { try? FileManager.default.removeItem(at: f) }
        }
    }
}
