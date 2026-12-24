import Foundation

/// The Codex: one place for everything the story has saved that this reader may see. Story so far first
/// (StorySoFar.swift), then the world's names on shelves (people, places, groups and so on), then, on the host's
/// phone, the entries hidden from them, listed only as there.
///
/// The lists are built here, from data that is already this reader's own view: the host's WorldRules.view for
/// their character (plus the entries they chose to reveal), or a joined phone's WorldWire cards. An item never
/// carries what only the DM knows: the revealed entry's card shows that, on the host's phone only.
enum Codex {
    /// A shelf of names, in the order the Codex shows them.
    enum Shelf: String, CaseIterable, Identifiable {
        case people, places, groups, peoplesAndCreatures, things, events, otherNames
        var id: String { rawValue }

        var title: String {
            switch self {
            case .people: return "People"
            case .places: return "Places"
            case .groups: return "Groups"
            case .peoplesAndCreatures: return "Peoples and creatures"
            case .things: return "Things"
            case .events: return "Events"
            case .otherNames: return "Other names"
            }
        }
    }

    /// The shelf a world entry goes on.
    static func shelf(of kind: WorldEntry.Kind) -> Shelf {
        switch kind {
        case .person, .ruler: return .people
        case .land, .realm, .settlement, .place: return .places
        case .house, .faction: return .groups
        case .people, .creature: return .peoplesAndCreatures
        case .item, .vehicle: return .things
        case .event: return .events
        case .custom, .thread, .design: return .otherNames
        }
    }

    /// One name on a shelf.
    struct Item: Equatable, Identifiable {
        var id: String
        var name: String
        var about: String = ""
        var aliases: [String] = []
        /// A player said so and the story hasn't confirmed it yet.
        var claim = false
        /// The host chose to see this entry in full (a spoiler, on their phone only).
        var unlocked = false
        /// "Dead" or "Gone", as far as its reader knows.
        var status: String? = nil
    }

    struct ShelfItems: Equatable, Identifiable {
        var shelf: Shelf
        var items: [Item]
        var id: String { shelf.rawValue }
    }

    /// An entry hidden from the host: its name once the story showed it to the table, otherwise only that it's there.
    struct Hidden: Equatable, Identifiable {
        var id: String
        var name: String
    }

    static let hiddenName = "Hidden entry"

    struct Contents: Equatable {
        var shelves: [ShelfItems] = []
        var hidden: [Hidden] = []

        var isEmpty: Bool { shelves.isEmpty && hidden.isEmpty }
        var names: [Item] { shelves.flatMap(\.items) }
    }

    // MARK: Building the lists

    /// The host's lists. `seen` is the host's own view (WorldRules.view for .host, designs left out) and `cards`
    /// their character's wire cards, whose aliases are the ones that character may know; an entry the host
    /// unlocked shows all its aliases. `hidden` are the entries the host can't see. `guide` adds the visual guide's
    /// characters, places, peoples and creatures, vehicles and objects that have no entry the host can see (id
    /// "guide:<key>", opening the look's page), never a look of an entry hidden from the host (visibleLooks).
    /// `ties` is the list the pages' status words and ties come from (GameSession.pageView).
    static func host(seen: [WorldRules.Seen], cards: [WorldCard], world: World, hidden: [WorldEntry],
                     unlocked: Set<String>, guide: [VisualEntry], unseen: [WorldEntry]? = nil,
                     ties: [NameTies.Known] = []) -> Contents {
        // `unseen`: every entry the host can't see, retired ones too (default: `hidden`). No look of one shows.
        let unseen = unseen ?? hidden
        let seenIDs = Set(seen.map(\.id))
        let cardAliases = Dictionary(cards.map { ($0.id, $0.aliases ?? []) }, uniquingKeysWith: { a, _ in a })
        let statuses = Dictionary(ties.map { ($0.id, $0.status) }, uniquingKeysWith: { a, _ in a })
        var items: [(Shelf, Item)] = seen.map { s in
            let open = unlocked.contains(s.id)
            let aliases = open ? (world.entry(s.id)?.aliases ?? []) : (cardAliases[s.id] ?? [])
            return (shelf(of: s.kind), Item(id: s.id, name: s.name, about: s.text, aliases: aliases, claim: s.claim, unlocked: open,
                                         status: statuses[s.id].flatMap(NameTies.word)))
        }
        var taken = Set(items.flatMap { [$0.1.name] + $0.1.aliases }.map(WorldRules.fold))
        // A hidden entry's names, so a guide look never names it.
        taken.formUnion(unseen.filter { !$0.isLookUp }.flatMap { [$0.name] + $0.aliases }.map(WorldRules.fold))
        for e in visibleLooks(guide, hidden: unseen) {
            let name = e.name.trimmingCharacters(in: .whitespaces)
            // A look of a listed entry, by id or name, is on that entry's page already.
            guard !name.isEmpty, !seenIDs.contains(e.key), !taken.contains(WorldRules.fold(name)) else { continue }
            let shelf: Shelf
            switch e.kind {
            case "character": shelf = .people
            case "place": shelf = .places
            case KindRules.kind: shelf = .peoplesAndCreatures
            case "vehicle", "object": shelf = .things
            default: continue                     // designs (on the pages of what shows them) and new kinds: not listed
            }
            taken.insert(WorldRules.fold(name))
            items.append((shelf, Item(id: "guide:" + e.key, name: name)))
        }
        let rows = hidden.map { Hidden(id: $0.id, name: $0.revealed ? $0.name : hiddenName) }
            .sorted { byName($0.name, $1.name) }
        return Contents(shelves: shelve(items), hidden: rows)
    }

    /// The visual guide's characters and places with a picture, for the Codex's Characters and places, without
    /// any that would name an entry hidden from the host.
    static func sheets(guide: [VisualEntry], hidden: [WorldEntry]) -> [VisualEntry] {
        visibleLooks(guide, hidden: hidden)
            .filter { ($0.kind == "character" || $0.kind == "place") && $0.referenceImage != nil }
            .sorted { byName($0.name, $1.name) }
    }

    /// The plates the host may see: those of looks painted from the look as it is now, never one of an entry
    /// hidden from the host (record §10: a hidden entry stays words until the story reveals it).
    static func plates(guide: [VisualEntry], hidden: [WorldEntry]) -> [(look: VisualEntry, plate: Plate)] {
        visibleLooks(guide, hidden: hidden).flatMap { e in
            (Plate.Role.allCases.filter { $0 != .view }.compactMap { PlateRules.usable($0, of: e) } + PlateRules.views(of: e))
                .map { (look: e, plate: $0) }
        }
    }

    /// A joined phone's lists, from the cards the host sent it.
    static func guest(cards: [WorldCard]) -> Contents {
        Contents(shelves: shelve(cards.map { c in
            (shelf(of: c.entryKind), Item(id: c.id, name: c.name, about: c.text, aliases: c.aliases ?? [], claim: c.isClaim,
                                         status: WorldEntry.Status(rawValue: c.status).flatMap(NameTies.word)))
        }))
    }

    /// Find a name: the items whose name, other names or known text contain the words, and the hidden rows whose
    /// shown name does. Empty words keep everything.
    static func find(_ query: String, in contents: Contents) -> Contents {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { return contents }
        let has: (String) -> Bool = { $0.localizedCaseInsensitiveContains(q) }
        let shelves = contents.shelves.compactMap { s -> ShelfItems? in
            let found = s.items.filter { i in has(i.name) || i.aliases.contains(where: has) || has(i.about) }
            return found.isEmpty ? nil : ShelfItems(shelf: s.shelf, items: found)
        }
        let hidden = contents.hidden.filter { $0.name != hiddenName && has($0.name) }
        return Contents(shelves: shelves, hidden: hidden)
    }

    private static func byName(_ a: String, _ b: String) -> Bool {
        a.localizedCaseInsensitiveCompare(b) == .orderedAscending
    }

    private static func shelve(_ items: [(Shelf, Item)]) -> [ShelfItems] {
        let named = items.filter { !$0.1.name.trimmingCharacters(in: .whitespaces).isEmpty }
        return Shelf.allCases.compactMap { shelf in
            let on = named.filter { $0.0 == shelf }.map(\.1).sorted { byName($0.name, $1.name) }
            return on.isEmpty ? nil : ShelfItems(shelf: shelf, items: on)
        }
    }
}
