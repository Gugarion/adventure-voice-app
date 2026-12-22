import Foundation

/// What of a story's world record goes into a shared universe, and how an updated universe is merged with the
/// copy someone already has. Pure rules; Engine/UniverseLibrary.swift does the reading and writing.
enum UniverseRules {

    // MARK: The world record

    /// What happens to an entry whose status changed during play (a death, a fallen city): spoilers for the
    /// next group, so they're left out unless the creator says otherwise.
    enum ChangedChoice: String, Codable, CaseIterable {
        case leaveOut, keepAsNow, backToActive

        var label: String {
            switch self {
            case .leaveOut: return "Leave out"
            case .keepAsNow: return "Keep as now"
            case .backToActive: return "Set back"
            }
        }
    }

    struct WorldSplit: Equatable {
        /// What everyone may see.
        var world: World
        /// Full copies of hidden entries and of entries with secrets, for the sealed part (empty when setting only).
        var sealed: [WorldEntry]
        /// Ids of entries left out because play changed them.
        var leftOutChanged: [String]
    }

    /// Kinds of entry that record what happened in a story rather than what exists.
    static let storyKinds: Set<WorldEntry.Kind> = [.event, .thread]

    /// True when play ended this entry (a death, a fall). One that was already so in the canon the story took from
    /// its universe (`base`), by its setting or its era, is part of the world.
    static func endedInPlay(_ e: WorldEntry, base: World?) -> Bool {
        [.dead, .gone, .resolved].contains(e.status) && base?.entry(e.id)?.status != e.status
    }

    /// Entries whose status changed in play, for the export's "Changed in your story" step: the ones that may be
    /// named, and how many more the host hasn't discovered.
    static func changedInPlay(_ w: World, base: World?) -> (named: [WorldEntry], hidden: Int) {
        let all = w.entries.filter { !storyKinds.contains($0.kind) && $0.tier != .claim && endedInPlay($0, base: base) }
        let named = all.filter { ($0.common || $0.tableKnows) && $0.seenStatus == nil }
        return (named, all.count - named.count)
    }

    /// The universe's part of a story's world. `keep` says which entries to keep at all (the creator's per-entry
    /// switches and the picture choices are applied by the caller); `changed` holds choices for entries play changed,
    /// told apart by `base`, the canon the story took from its universe (nil when it has none).
    static func split(_ w: World, base: World? = nil, mode: UniverseManifest.SecretMode, changed: [String: ChangedChoice] = [:],
                      leaveOut: Set<String> = []) -> WorldSplit {
        var visible: [WorldEntry] = []
        var sealed: [WorldEntry] = []
        var leftOutChanged: [String] = []
        let untold = WorldRules.untoldNames(w)
        for var e in w.entries {
            guard !storyKinds.contains(e.kind), e.tier != .claim, e.status != .retired, !leaveOut.contains(e.id) else { continue }
            if endedInPlay(e, base: base) {
                switch changed[e.id] ?? .leaveOut {
                case .leaveOut: leftOutChanged.append(e.id); continue
                case .keepAsNow: break
                case .backToActive: e.status = .active; e.seenStatus = nil; e.retiredBecause = nil
                }
            }
            e = fresh(e)
            // A design named after something the table hasn't heard of is as hidden as that is.
            let shown = (e.common || e.tableKnows) && !(e.kind == .design && WorldRules.holds(e.name, untold))
            let hasSecret = !(e.secret ?? "").isEmpty || !e.knownBy.isEmpty || e.seenStatus != nil || e.links.contains(where: \.isPrivate)
            if mode == .sealed && (!shown || hasSecret) { sealed.append(e) }
            if shown {
                var open = e
                open.secret = nil
                open.knownBy = []
                open.audience = nil
                open.status = e.seenStatus ?? e.status
                open.seenStatus = nil
                open.links.removeAll(where: \.isPrivate)
                visible.append(open)
            }
        }
        let sealedNames = Set(sealed.filter { $0.kind != .design }.flatMap { [$0.name] + $0.allNames }.map(WorldRules.fold)).subtracting([""])
        sealed.removeAll { $0.kind == .design && WorldRules.holds($0.name, untold) && !WorldRules.holds($0.name, sealedNames) }
        let keptIDs = Set(visible.map(\.id)).union(sealed.map(\.id))
        func trimLinks(_ e: WorldEntry, to ids: Set<String>) -> WorldEntry {
            var e = e
            e.links = e.links.filter { ids.contains($0.to) }
            return e
        }
        let visibleIDs = Set(visible.map(\.id))
        return WorldSplit(world: World(entries: visible.map { trimLinks($0, to: visibleIDs) }),
                          sealed: sealed.map { trimLinks($0, to: keptIDs) },
                          leftOutChanged: leftOutChanged)
    }

    /// An entry as a new story finds it: from chapter 1, never retired, text capped.
    static func fresh(_ e: WorldEntry) -> WorldEntry {
        var e = e
        e.firstChapter = 1
        e.lastChapter = 1
        e.known = UniversePackage.capped(e.known)
        e.secret = e.secret.map { UniversePackage.capped($0) }
        e.look = e.look.map { UniversePackage.capped($0) }
        e.name = UniversePackage.capped(e.name, 200)
        e.aliases = Array(e.aliases.prefix(20)).map { UniversePackage.capped($0, 200) }
        return e
    }

    /// The world a new story starts with: the open part with the sealed copies laid over it.
    static func joined(_ world: World, sealed: [WorldEntry]) -> World {
        var w = world
        for s in sealed {
            if let i = w.entries.firstIndex(where: { $0.id == s.id }) { w.entries[i] = s } else { w.entries.append(s) }
        }
        return w
    }

    /// Outside universes named as kind sources, which make a universe a fan world. Open rule sets (the SRD) and
    /// the creator's own ("Original") don't count.
    static func fanSources(_ sources: [String?]) -> [String] {
        var seen = Set<String>()
        var out: [String] = []
        for raw in sources {
            let s = (raw ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            let l = s.lowercased()
            guard !s.isEmpty, !l.contains("original"), !l.contains("srd"), !l.hasPrefix("own"), l != "none", l != "made up",
                  seen.insert(l).inserted else { continue }
            out.append(s)
        }
        return out
    }

    // MARK: Updates

    /// What an update does to one entry, comparing the version first imported (base), the copy here (mine) and
    /// the new version (theirs).
    enum Outcome: String, Codable, Equatable {
        case same, added, takeTheirs, keepMine, conflict, removedByThem, removedHere
    }

    /// One outcome per id across the three versions.
    static func compare<T: Equatable>(base: [String: T], mine: [String: T], theirs: [String: T]) -> [String: Outcome] {
        var out: [String: Outcome] = [:]
        for id in Set(base.keys).union(mine.keys).union(theirs.keys) {
            let b = base[id], m = mine[id], t = theirs[id]
            switch (b, m, t) {
            case (nil, nil, _?): out[id] = .added
            case (nil, _?, nil): out[id] = .same                       // made here: not part of the update
            case let (nil, m?, t?): out[id] = m == t ? .same : .conflict
            case (_?, nil, _?): out[id] = .removedHere                 // removed here: stays removed
            case (_?, _?, nil): out[id] = .removedByThem               // kept here, marked as gone from the universe
            case let (b?, m?, t?):
                if m == t || t == b { out[id] = m == b ? .same : .keepMine }
                else if m == b { out[id] = .takeTheirs }
                else { out[id] = .conflict }
            case (_?, nil, nil), (nil, nil, nil): break
            }
        }
        return out
    }

    /// The merged set: theirs where only they changed, mine where only I did, and `choices` for conflicts
    /// (true takes theirs; a conflict without a choice keeps mine).
    static func merge<T>(mine: [String: T], theirs: [String: T], outcomes: [String: Outcome], choices: [String: Bool] = [:]) -> [String: T] {
        var out = mine
        for (id, o) in outcomes {
            switch o {
            case .added, .takeTheirs: out[id] = theirs[id]
            case .conflict: if choices[id] == true { out[id] = theirs[id] }
            case .same, .keepMine, .removedByThem, .removedHere: break
            }
        }
        return out
    }

    // MARK: Pieces

    /// Ids an entry needs to make sense on its own, followed through links (a house brings its sigil and seat).
    static func dependencies(of ids: Set<String>, in w: World) -> Set<String> {
        var all = ids
        var queue = Array(ids)
        while let id = queue.popLast() {
            guard let e = w.entry(id) else { continue }
            for l in e.links where l.rel.isDesign || l.rel.passesDesigns || l.rel == .seatOf || l.rel == .locatedIn {
                if all.insert(l.to).inserted { queue.append(l.to) }
            }
        }
        return all
    }

    /// A name for an incoming entry that clashes with one here: "House Vane of <universe>", then numbered.
    static func renamed(_ name: String, from universe: String, taken: Set<String>) -> String {
        let fold = { (s: String) in WorldRules.fold(s) }
        var candidate = "\(name) of \(universe)"
        var n = 2
        while taken.contains(fold(candidate)) { candidate = "\(name) of \(universe) \(n)"; n += 1 }
        return candidate
    }
}
