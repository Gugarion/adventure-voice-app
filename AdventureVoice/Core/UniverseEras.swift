import Foundation

/// A point on a universe's timeline ("The Long Winter"), and what is different about the world by then. Called
/// UniverseEra because "era" already means a stage of a character's looks (Core/Dossier.swift). A new story starts
/// in one era and takes the world as it stands there (CanonRules.resolve); the story only keeps the era's id.
struct UniverseEra: Codable, Hashable, Identifiable {
    /// A short stable slug, unique in the universe.
    var id: String
    /// Shown on the era picker, with the summary: never a spoiler.
    var title: String
    /// Where it comes on the timeline. Eras add up: the third holds the changes of the first and second too.
    var order: Int
    var summary: String
    /// Changes to the world since the era before, applied in order.
    var world: [WorldRules.Patch]
    /// Looks from this era on: each takes the place of the whole entry with its key, or is new.
    var looks: [VisualEntry]
    /// Keys of looks that are gone by this era.
    var removedLooks: [String]

    init(id: String, title: String, order: Int, summary: String = "", world: [WorldRules.Patch] = [],
         looks: [VisualEntry] = [], removedLooks: [String] = []) {
        self.id = id
        self.title = title
        self.order = order
        self.summary = summary
        self.world = world
        self.looks = looks
        self.removedLooks = removedLooks
    }

    /// An era that changes nothing in one part may leave that part out of the file.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        title = try c.decode(String.self, forKey: .title)
        order = try c.decode(Int.self, forKey: .order)
        summary = try c.decodeIfPresent(String.self, forKey: .summary) ?? ""
        world = try c.decodeIfPresent([WorldRules.Patch].self, forKey: .world) ?? []
        looks = try c.decodeIfPresent([VisualEntry].self, forKey: .looks) ?? []
        removedLooks = try c.decodeIfPresent([String].self, forKey: .removedLooks) ?? []
    }
}

/// What the DM is told about when a story takes place. Kept with the story (Planting), so it still knows after its
/// era is gone from the universe.
struct UniverseEraLabel: Codable, Hashable {
    var title: String
    var summary: String
    var order: Int
}

extension UniverseEra {
    var label: UniverseEraLabel { UniverseEraLabel(title: title, summary: summary, order: order) }
}

/// A universe's eras, as timeline.json in its file and its seed. No timeline means the universe has one time only.
struct UniverseTimeline: Codable, Hashable {
    var version = 1
    var eras: [UniverseEra] = []

    /// The eras from the earliest on; two with the same order keep the order they're written in.
    var ordered: [UniverseEra] {
        eras.enumerated().sorted { ($0.element.order, $0.offset) < ($1.element.order, $1.offset) }.map(\.element)
    }

    func era(_ id: String?) -> UniverseEra? { eras.first { $0.id == id } }

    /// The era a new story starts in: the one picked, or the earliest.
    func starting(_ picked: String?) -> UniverseEra? { era(picked) ?? ordered.first }

    /// What the picker offers: nothing to pick with fewer than two.
    var choices: [UniverseEra] { eras.count >= 2 ? ordered : [] }
}

/// An era's changes only the DM may read (a hidden entry, a secret), kept in the universe file's sealed part.
struct UniverseEraSecrets: Codable, Hashable {
    var era: String
    var world: [WorldRules.Patch]
}

enum UniverseEras {
    static let maxEras = 100
    /// Across all eras together: each change is looked up in the whole world when a story starts or looks for an update.
    static let maxChanges = 2_000
    static let maxID = 200

    /// True when a timeline is within the limits `cleaned` cuts someone else's down to.
    static func fits(_ t: UniverseTimeline) -> Bool {
        t.eras.count <= maxEras && [t.eras.map(\.world.count), t.eras.map(\.looks.count), t.eras.map(\.removedLooks.count)]
            .allSatisfy { $0.reduce(0, +) <= maxChanges }
    }

    /// The timeline with each era's secret changes after its open ones. Secrets of an era that isn't there are dropped.
    static func joined(_ t: UniverseTimeline, secrets: [UniverseEraSecrets]) -> UniverseTimeline {
        var t = t
        for s in secrets {
            if let i = t.eras.firstIndex(where: { $0.id == s.era }) { t.eras[i].world += s.world }
        }
        return t
    }

    /// A timeline from someone else's file: sane lengths and counts, one era per id, none without an id or a title.
    /// `look` cleans a look the way the universe's own looks are cleaned.
    static func cleaned(_ t: UniverseTimeline, look: (VisualEntry) -> VisualEntry) -> UniverseTimeline {
        var seen = Set<String>()
        var patches = maxChanges, looks = maxChanges, removed = maxChanges
        var out = t
        out.eras = t.eras.prefix(maxEras).compactMap { e in
            var e = e
            e.title = UniversePackage.capped(e.title.trimmingCharacters(in: .whitespacesAndNewlines), 120)
            guard !e.id.isEmpty, e.id.count <= maxID, !e.title.isEmpty, seen.insert(e.id).inserted else { return nil }
            e.summary = UniversePackage.capped(e.summary.trimmingCharacters(in: .whitespacesAndNewlines), 1_000)
            e.world = e.world.filter { $0.id.count <= maxID }.prefix(patches).map(cleaned)
            patches -= e.world.count
            e.looks = e.looks.prefix(looks).map(look)
            looks -= e.looks.count
            e.removedLooks = Array(e.removedLooks.prefix(removed))
            removed -= e.removedLooks.count
            return e
        }
        return out
    }

    private static func cleaned(_ p: WorldRules.Patch) -> WorldRules.Patch {
        var p = p
        p.name = p.name.map { UniversePackage.capped($0, 200) }
        p.aliases = p.aliases.map { $0.prefix(20).map { UniversePackage.capped($0, 200) } }
        p.known = p.known.map { UniversePackage.capped($0) }
        p.secret = p.secret.map { UniversePackage.capped($0) }
        p.look = p.look.map { UniversePackage.capped($0) }
        p.form = p.form.map { UniversePackage.capped($0, 200) }
        p.retire = p.retire.map { UniversePackage.capped($0, 1_000) }
        p.knownBy = p.knownBy.map { $0.prefix(50).map { k in
            WorldEntry.Knowing(character: UniversePackage.capped(k.character, maxID), version: k.version.map { UniversePackage.capped($0) },
                               names: k.names.map { $0.prefix(20).map { UniversePackage.capped($0, 200) } }, status: k.status)
        } }
        p.addLinks = p.addLinks.map(cleaned)
        p.removeLinks = p.removeLinks.map(cleaned)
        return p
    }

    private static func cleaned(_ links: [WorldLink]) -> [WorldLink] {
        links.filter { $0.to.count <= maxID }.prefix(20).map { l in
            var l = l
            l.on = l.on.map { UniversePackage.capped($0, 200) }
            l.knownBy = l.knownBy.map { $0.prefix(50).map { UniversePackage.capped($0, maxID) } }
            return l
        }
    }
}

extension CanonRules {
    /// The universe's canon at an era: the universe with the changes of every era up to and including it, in order.
    /// A nil era is the universe as it is. Nil when the timeline has no such era, so a story whose era is gone is
    /// never taken for one that started without eras. `issues` lists changes that couldn't be made (a link to nothing).
    static func resolve(_ universe: Canon, timeline: UniverseTimeline, era: String?) -> (canon: Canon, issues: [WorldRules.Issue])? {
        guard let era else { return (universe, []) }
        let eras = timeline.ordered
        guard let last = eras.firstIndex(where: { $0.id == era }) else { return nil }
        var canon = universe
        var issues: [WorldRules.Issue] = []
        for e in eras[...last] {
            let r = WorldRules.apply(e.world, to: canon.world, by: .keeper, chapter: 1, newEra: true)
            canon.world = r.world
            issues += r.issues
            let gone = Set(e.removedLooks)
            canon.looks.entries.removeAll { gone.contains($0.key) }
            for look in e.looks {
                if let i = canon.looks.entries.firstIndex(where: { $0.key == look.key }) { canon.looks.entries[i] = look }
                else { canon.looks.entries.append(look) }
            }
        }
        return (canon, issues)
    }
}
