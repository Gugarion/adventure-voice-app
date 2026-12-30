import Foundation

// Approving a world's pictures on the universe's page, and keeping the approved ones when its seed is replaced. The
// rules are in Core/PictureMarks.swift.
extension StoryStore {
    /// Approves a picture as the page showed it, or takes that back. `story` is where the page found it, nil for the
    /// universe's seed. It throws when that has changed meanwhile, so nothing is approved unseen.
    func setApproved(_ on: Bool, _ item: PictureMarks.Item, of u: UniverseMeta, story: StoryMeta?) throws {
        let changed = DMError(message: "This picture has changed since the page was opened. Go back and open the page again.")
        guard let file = item.file else { throw changed }
        let canon = universeCanon(u, era: nil)?.looks
        guard (canon == nil) == (story != nil) else { throw changed }
        let url = seedDir(u).appendingPathComponent("looks.json")
        let seen = canon ?? story.map { visualGuide(for: $0) }
        // The seed as it's kept: the canon above may leave out what someone else's file states.
        guard var guide = story == nil ? load(VisualGuide.self, url) : seen,
              let e = seen?.entry(item.key), e.pictureHash == item.lookHash,
              let shown = PictureMarks.items(shown: [e], looks: VisualGuide(entries: [e]), has: { _ in true })
                .first(where: { $0.file == file }),
              shown.canApprove || !on,
              let i = guide.entries.firstIndex(where: { $0.key == item.key }) else { throw changed }
        // The page showed it settled, and the mark is for those words.
        guide.entries[i].settle()
        PictureMarks.set(on, file, of: &guide.entries[i], lookHash: item.lookHash)
        if let story { saveVisualGuide(guide, for: story) } else { try keep(guide, url) }
    }

    /// A new starting point's looks with the player's own approvals marked as theirs again.
    func ownMarks(in guide: VisualGuide, from s: StoryMeta, of u: UniverseMeta) -> VisualGuide {
        let story = visualGuide(for: s), old = universeCanon(u, era: nil)?.looks
        var out = guide
        let mine = artDir(s), theirs = seedDir(u).appendingPathComponent("art", isDirectory: true)
        func differs(_ file: String) -> Bool {
            let name = Self.plainFileName(file)
            return !FileManager.default.contentsEqual(atPath: mine.appendingPathComponent(name).path, andPath: theirs.appendingPathComponent(name).path)
        }
        out.entries = guide.entries.map {
            PictureMarks.ownMarks(in: $0, story: story.entry($0.key), old: old?.entry($0.key), differs: differs)
        }
        return out
    }

    /// Before an update or a new starting point takes the seed's place: the pictures the player approved go into the prepared
    /// folder, where the look they were approved for is still the same.
    func keepApproved(of u: UniverseMeta, in new: URL) throws {
        finishSeedSwap(u)
        let url = new.appendingPathComponent("looks.json")
        guard let old = universeCanon(u, era: nil)?.looks.entries.filter({ $0.approved != nil }), !old.isEmpty,
              var guide = load(VisualGuide.self, url)?.settled() else { return }
        let hidden = UniverseLibrary.Hidden(load(World.self, new.appendingPathComponent("world.json")) ?? World())
        let fm = FileManager.default
        let from = seedDir(u).appendingPathComponent("art", isDirectory: true), to = new.appendingPathComponent("art", isDirectory: true)
        var changed = false
        for var mine in old {
            guard let i = guide.entries.firstIndex(where: { $0.key == mine.key }) else { continue }
            let theirs = guide.entries[i]
            // What the new version keeps hidden has no picture lying open.
            guard !hidden.holds(key: theirs.key, name: theirs.name, design: theirs.kind == SharedDesignRules.kind) else { continue }
            var copies: [String: URL] = [:]
            for m in PictureMarks.own(mine, for: theirs) {
                let source = from.appendingPathComponent(Self.plainFileName(m.file))
                guard fm.fileExists(atPath: source.path) else {
                    mine.approved?.removeAll { $0.file == m.file }
                    continue
                }
                var name = m.file
                let taken = to.appendingPathComponent(Self.plainFileName(name))
                if fm.fileExists(atPath: taken.path), !fm.contentsEqual(atPath: taken.path, andPath: source.path) {
                    // Another picture came under the same name. The part before "-" says what kind of file it is.
                    let kind = name.split(separator: "-").first.map(String.init) ?? "sheet"
                    name = "\(kind)-\(UUID().uuidString).\(source.pathExtension)"
                    mine.renamePicture(m.file, to: name)
                }
                copies[name] = source
            }
            let kept = PictureMarks.keepOwn(of: mine, in: theirs)
            guard kept != theirs else { continue }
            for m in kept.approved ?? [] {
                let target = to.appendingPathComponent(Self.plainFileName(m.file))
                guard let source = copies[m.file], !fm.fileExists(atPath: target.path) else { continue }
                try fm.createDirectory(at: to, withIntermediateDirectories: true)
                try fm.copyItem(at: source, to: target)
            }
            guide.entries[i] = kept
            changed = true
        }
        if changed { try keep(guide, url) }
    }
}

private extension VisualEntry {
    mutating func renamePicture(_ old: String, to new: String) {
        if referenceImage == old { referenceImage = new }
        plates = plates?.map { var p = $0; if p.file == old { p.file = new }; return p }
        approved = approved?.map { var m = $0; if m.file == old { m.file = new }; return m }
    }
}
