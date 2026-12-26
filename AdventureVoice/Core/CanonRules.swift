import Foundation

/// A story's canon against its universe's: what "Update from universe" would bring in, and the merged result.
/// Pure rules; Engine/StoryPlanting.swift reads and writes the files.
///
/// Three versions take part: `base` (the universe's canon as the story last planted or updated it), `mine` (the
/// story now) and `theirs` (the universe now). Precedence is story > universe: a change only the universe made comes
/// in, a change only the story made stays, and when both changed the story's version stays unless the host picks
/// the universe's. A story planted before this existed has no base: then every difference is the host's choice.
enum CanonRules {

    /// A story's world and looks, as one canon.
    struct Canon: Equatable {
        var world: World
        var looks: VisualGuide
    }

    /// Which part of the canon a change is in. The art style is one item of its own.
    enum Area: String, Codable {
        case world, look, style
    }

    /// One item the update would change, or that the host may choose for.
    struct Change: Identifiable, Equatable {
        var area: Area
        var key: String
        /// The name the host sees, or nil when the entry is hidden from them (counted, never named).
        var name: String?
        var outcome: UniverseRules.Outcome
        var id: String { area.rawValue + ":" + key }
        var hidden: Bool { name == nil }
    }

    /// What an update would do, grouped the way the update window shows it.
    struct Plan: Equatable {
        /// New in the universe: they come in.
        var added: [Change] = []
        /// Changed in the universe only: the universe's version comes in.
        var changed: [Change] = []
        /// Changed in both: the story's version stays unless the host picks the universe's.
        var conflicts: [Change] = []
        /// Gone from the universe, still in the story: they stay.
        var removed: [Change] = []
        /// World entries whose status (alive, gone, retired) play changed, or may have: theirs stays the story's own.
        var ownStatus: Set<String> = []
        /// With no base: what the universe would add under a name the story already uses. It stays out, so nothing is
        /// there twice. World entries that stay out, and the story's own entry for each.
        var standIns: [String: String] = [:]
        /// Their names and those of such looks, folded. They may be hidden from the host: only their number is shown.
        var sameNames: Set<String> = []

        var all: [Change] { added + changed + conflicts + removed }
        /// Nothing would come in and there is nothing to choose.
        var isEmpty: Bool { all.isEmpty }
        /// Items hidden from the host, which the window only counts.
        var hiddenCount: Int { all.filter(\.hidden).count }
    }

    /// The style's single key.
    static let styleKey = "style"

    // MARK: Comparing

    /// What two versions of an entry are compared on: what the world holds, not where this story's play has got to
    /// (which chapters mentioned it, what the party learned, who knows its secret). Whether it is still about counts
    /// unless this story changed that itself (`ownStatus`).
    static func comparable(_ e: WorldEntry, ownStatus: Bool) -> WorldEntry {
        var e = e
        e.firstChapter = 1
        e.lastChapter = 1
        e.revealed = false
        e.audience = nil
        e.knownBy = []
        for i in e.links.indices { e.links[i].knownBy = nil }
        if ownStatus {
            e.seenStatus = nil
            e.status = .active
            e.retiredBecause = nil
        }
        return e
    }

    /// The entries whose status is this story's own: changed since the base, or with no base to tell by.
    static func ownStatus(base: World?, mine: World) -> Set<String> {
        let before = Dictionary((base?.entries ?? []).map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        return Set(mine.entries.filter { e in
            guard let b = before[e.id] else { return true }
            return b.status != e.status || b.seenStatus != e.seenStatus || b.retiredBecause != e.retiredBecause
        }.map(\.id))
    }

    /// The same for a look: when the story first showed it, its reaction faces and the changes begun in play are
    /// the story's own; the look itself, its pictures and the changes that are part of the world are canon.
    static func comparable(_ e: VisualEntry) -> VisualEntry {
        var e = e
        e.firstMet = nil
        e.face = nil
        e.layers = canonLayers(e.layers)
        return e
    }

    private static func canonLayers(_ l: [LookLayer]?) -> [LookLayer]? {
        let kept = (l ?? []).filter { $0.world == true }
        return kept.isEmpty ? nil : kept
    }

    /// The universe's version of an entry with this story's play kept: its chapters, what was revealed (only what this
    /// story revealed: a seed's entries may be open), who knows, and, when play changed it, whether it is still about (a
    /// character who died in play stays dead).
    static func adopt(_ theirs: WorldEntry, keeping mine: WorldEntry, ownStatus: Bool) -> WorldEntry {
        var e = theirs
        e.firstChapter = mine.firstChapter
        e.lastChapter = mine.lastChapter
        e.revealed = mine.revealed
        e.audience = mine.audience
        e.knownBy = mine.knownBy
        for i in e.links.indices {
            if let l = mine.links.first(where: { $0.rel == e.links[i].rel && $0.to == e.links[i].to }) { e.links[i].knownBy = l.knownBy }
        }
        if ownStatus {
            e.seenStatus = mine.seenStatus
            e.status = mine.status
            e.retiredBecause = mine.retiredBecause
        }
        return e
    }

    /// The universe's version of a look with this story's own parts kept: first met, reaction faces, a player's
    /// photo and the changes begun in play.
    static func adopt(_ theirs: VisualEntry, keeping mine: VisualEntry?) -> VisualEntry {
        guard let mine else { return theirs }
        var e = theirs
        e.firstMet = mine.firstMet
        e.face = mine.face ?? theirs.face
        e.photo = mine.photo
        let own = (mine.layers ?? []).filter { $0.world != true }
        let layers = (canonLayers(theirs.layers) ?? []) + own
        e.layers = layers.isEmpty ? nil : layers
        return e
    }

    // MARK: Planning

    /// What updating `mine` to `theirs` would do. `base` is nil for a story planted before bases were kept.
    /// `shownWorld` and `shownLooks` are the ids and keys the host may see (WorldRules.view, Codex.visibleLooks);
    /// anything else is counted, never named.
    static func plan(base: Canon?, mine: Canon, theirs: Canon, shownWorld: Set<String>, shownLooks: Set<String>) -> Plan {
        var plan = Plan(ownStatus: ownStatus(base: base?.world, mine: mine.world))
        func file(_ c: Change) {
            switch c.outcome {
            case .added: plan.added.append(c)
            case .takeTheirs: plan.changed.append(c)
            case .conflict: plan.conflicts.append(c)
            case .removedByThem: plan.removed.append(c)
            case .same, .keepMine, .removedHere: break
            }
        }

        let worldOutcomes = UniverseRules.compare(base: worldIndex(base?.world, ownStatus: plan.ownStatus),
                                                  mine: worldIndex(mine.world, ownStatus: plan.ownStatus),
                                                  theirs: worldIndex(theirs.world, ownStatus: plan.ownStatus))
        // The story's own name first: the universe may name openly what this story still keeps behind a cover name.
        let worldNames = Dictionary((mine.world.entries + theirs.world.entries).map { ($0.id, $0.name) }, uniquingKeysWith: { a, _ in a })
        let standIns = base == nil ? standIns(mine: mine.world, theirs: theirs.world) : [:]
        let theirNames = Dictionary(theirs.world.entries.map { ($0.id, $0.name) }, uniquingKeysWith: { a, _ in a })
        for id in order(mine.world.entries.map(\.id), theirs.world.entries.map(\.id)) {
            guard let o = worldOutcomes[id] else { continue }
            if o == .added, let own = standIns[id] {
                plan.standIns[id] = own
                plan.sameNames.insert(WorldRules.fold(theirNames[id] ?? id))
                continue
            }
            file(Change(area: .world, key: id, name: shownWorld.contains(id) ? worldNames[id] : nil, outcome: o))
        }

        let lookOutcomes = UniverseRules.compare(base: lookIndex(base?.looks, comparable: true),
                                                 mine: lookIndex(mine.looks, comparable: true),
                                                 theirs: lookIndex(theirs.looks, comparable: true))
        let lookNames = Dictionary((mine.looks.entries + theirs.looks.entries).map { ($0.key, $0.name) }, uniquingKeysWith: { a, _ in a })
        let ownLooks = base == nil ? Set(mine.looks.entries.map { WorldRules.fold($0.name) }).subtracting([""]) : []
        let theirLooks = Dictionary(theirs.looks.entries.map { ($0.key, WorldRules.fold($0.name)) }, uniquingKeysWith: { a, _ in a })
        for key in order(mine.looks.entries.map(\.key), theirs.looks.entries.map(\.key)) {
            guard let o = lookOutcomes[key] else { continue }
            if o == .added, let name = theirLooks[key], ownLooks.contains(name) {
                plan.sameNames.insert(name)
                continue
            }
            file(Change(area: .look, key: key, name: shownLooks.contains(key) ? lookNames[key] : nil, outcome: o))
        }

        let styleOutcome = UniverseRules.compare(base: styleIndex(base?.looks), mine: styleIndex(mine.looks), theirs: styleIndex(theirs.looks))
        if let o = styleOutcome[styleKey] { file(Change(area: .style, key: styleKey, name: "Art style", outcome: o)) }
        return plan
    }

    /// The story's canon after the update. `useTheirs` holds the ids (`Change.id`) of conflicts the host gave to the
    /// universe; every other conflict keeps the story's version.
    static func apply(_ plan: Plan, mine: Canon, theirs: Canon, useTheirs: Set<String> = []) -> Canon {
        let take = Set(plan.added.map(\.id) + plan.changed.map(\.id) + plan.conflicts.map(\.id).filter { useTheirs.contains($0) })
        var out = mine

        let theirWorld = Dictionary(theirs.world.entries.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        var entries = mine.world.entries.map { e -> WorldEntry in
            guard take.contains(Area.world.rawValue + ":" + e.id), let t = theirWorld[e.id] else { return e }
            return adopt(t, keeping: e, ownStatus: plan.ownStatus.contains(e.id))
        }
        let have = Set(entries.map(\.id))
        entries += theirs.world.entries.filter { !have.contains($0.id) && take.contains(Area.world.rawValue + ":" + $0.id) }.map { e in
            var e = e
            for i in e.links.indices { if let own = plan.standIns[e.links[i].to] { e.links[i].to = own } }
            return e
        }
        out.world.entries = entries

        let theirLooks = lookIndex(theirs.looks, comparable: false)
        var looks = mine.looks.entries.map { e -> VisualEntry in
            guard take.contains(Area.look.rawValue + ":" + e.key), let t = theirLooks[e.key] else { return e }
            return adopt(t, keeping: e)
        }
        let haveKeys = Set(looks.map(\.key))
        looks += theirs.looks.entries.filter { !haveKeys.contains($0.key) && take.contains(Area.look.rawValue + ":" + $0.key) }
        out.looks.entries = looks

        if take.contains(Area.style.rawValue + ":" + styleKey) { out.looks.style = theirs.looks.style }
        return out
    }

    // MARK: Art

    /// Every art file a canon points at: looks' pictures, their earlier and layered sheets, world entries' cards.
    static func artFiles(_ c: Canon) -> Set<String> {
        var out = Set<String>()
        for e in c.looks.entries {
            if let r = e.referenceImage { out.insert(r) }
            if let p = e.photo { out.insert(p) }
            for era in e.earlier ?? [] { if let r = era.referenceImage { out.insert(r) } }
            for l in e.layers ?? [] { if let s = l.sheet { out.insert(s) } }
            for p in e.plates ?? [] { out.insert(p.file) }
        }
        for e in c.world.entries { if let p = e.picture { out.insert(p) } }
        return out
    }

    /// Files that came from the universe and that nothing in the story uses any more: the only ones an update
    /// may delete. `inUse` is every file the story still points at (its canon, scenes and anything else).
    static func sweep(planted: [String], inUse: Set<String>) -> [String] {
        planted.filter { !inUse.contains($0) }
    }

    // MARK: Helpers

    /// The universe's entries that go by a name one of the story's own goes by, and that entry. Two stories that grew
    /// apart may know the same place under different ids.
    private static func standIns(mine: World, theirs: World) -> [String: String] {
        func names(_ e: WorldEntry) -> [String] { ([e.name] + e.allNames).map(WorldRules.fold).filter { !$0.isEmpty } }
        let own = Dictionary(mine.entries.flatMap { e in names(e).map { ($0, e.id) } }, uniquingKeysWith: { a, _ in a })
        let have = Set(mine.entries.map(\.id))
        let found = theirs.entries.filter { !have.contains($0.id) }.compactMap { e in
            names(e).lazy.compactMap { own[$0] }.first.map { (e.id, $0) }
        }
        return Dictionary(found, uniquingKeysWith: { a, _ in a })
    }

    private static func order(_ mine: [String], _ theirs: [String]) -> [String] {
        var seen = Set<String>()
        return (mine + theirs).filter { seen.insert($0).inserted }
    }

    private static func worldIndex(_ w: World?, ownStatus: Set<String>) -> [String: WorldEntry] {
        Dictionary((w?.entries ?? []).map { ($0.id, comparable($0, ownStatus: ownStatus.contains($0.id))) }, uniquingKeysWith: { a, _ in a })
    }

    private static func lookIndex(_ g: VisualGuide?, comparable c: Bool) -> [String: VisualEntry] {
        Dictionary((g?.entries ?? []).map { ($0.key, c ? comparable($0) : $0) }, uniquingKeysWith: { a, _ in a })
    }

    private static func styleIndex(_ g: VisualGuide?) -> [String: String] {
        guard let g else { return [:] }
        return [styleKey: g.style]
    }
}
