import Foundation

/// Who's who in a story on the phone running it: what the host's cards, the looks they may see and the names beside a
/// speaker's words are worked out from. The open story fills it from memory and Home from the story's files, so both
/// name the same people.
struct StoryPeople {
    let world: World
    let party: Party
    let looks: [VisualEntry]
    private let isOpen: () -> Bool
    private let bible: () -> String

    /// The bible and the table rules are files, so they're read only when a question needs them.
    init(world: World, party: Party, looks: [VisualEntry], bible: @escaping () -> String, openWorld: @escaping () -> Bool) {
        self.world = world
        self.party = party
        self.looks = looks
        self.bible = bible
        isOpen = openWorld
    }

    /// A story that isn't open, from its files. Nil when its world hasn't been moved over from an older build yet:
    /// then nobody can say which names are secret.
    init?(_ s: StoryMeta, in store: StoryStore) {
        guard let world = store.keptWorld(for: s) else { return nil }
        self.init(world: world, party: store.party(for: s), looks: store.visualGuide(for: s).entries,
                  bible: { store.bible(for: s) }, openWorld: { store.tableRules(for: s)?.isOpenWorld ?? false })
    }

    /// The story's player character: their name from the bible and, if they have one, their visual guide key.
    var main: (name: String, key: String)? {
        guard let name = StoryStore.mainCharacter(in: bible()) else { return nil }
        let first = name.split(separator: " ").first.map(String.init)?.lowercased() ?? ""
        let entry = looks.first { $0.kind == "character" && ($0.name.lowercased() == name.lowercased() || $0.key == first) }
        return (entry?.name ?? name, entry?.key ?? "")
    }

    /// The host's own character, by the id known-by lists use: the host's seat, or the story's main character.
    var hostCharacterID: String? {
        if let p = party.player(party.hostID) { return WorldWire.characterID(key: p.characterKey, name: p.character) }
        return main.flatMap { WorldWire.characterID(key: $0.key, name: $0.name) }
    }

    /// The cards for the host's own screens (Story so far, the story's links): the host's character's view.
    func hostCards(pictures: [String: String] = [:]) -> [WorldCard] {
        let reader: WorldWire.Reader = hostCharacterID.map { .player(character: $0) } ?? .table
        return WorldWire.cards(world, for: reader, openWorld: isOpen(), pictures: pictures)
    }

    /// The names a reader of these cards mustn't come across. The players' own characters sit at the table, so
    /// everyone knows theirs.
    func withheldNames(for cards: [WorldCard]) -> Set<String> {
        withheldNames(shown: cards.flatMap { [$0.name] + ($0.aliases ?? []) })
    }

    func withheldNames(shown: [String]) -> Set<String> {
        var known = shown
        for p in party.players { known += [p.name, p.character] }
        if let main { known.append(main.name) }
        return WorldRules.withheldNames(world, shown: known)
    }

    /// The looks a reader of these cards may know of: none of an entry the cards leave out, except the players' own
    /// characters, whom the whole table sees.
    func looks(for cards: [WorldCard]) -> [VisualEntry] {
        looks(shown: Set(cards.map(\.id)), withheld: withheldNames(for: cards))
    }

    func looks(shown: Set<String>, withheld: Set<String>) -> [VisualEntry] {
        let hidden = world.entries.filter { $0.kind != .design && !shown.contains($0.id) }
        let own = Set(party.players.compactMap { NamePages.look(of: $0, in: looks)?.key } + [main?.key].compactMap { $0 })
        let visible = Set(Codex.visibleLooks(looks, hidden: hidden, withheld: withheld).map(\.key))
        return looks.filter { visible.contains($0.key) || own.contains($0.key) }
    }

    /// The names story text may show beside a speaker's words, by key (only people a reader of these cards may know),
    /// and the sheet each one's face is cut from (a file in the story's art folder).
    func speakers(for cards: [WorldCard]) -> (names: [String: String], sheets: [String: String]) {
        var names: [String: String] = [:], sheets: [String: String] = [:]
        for v in looks(for: cards) where !v.name.trimmingCharacters(in: .whitespaces).isEmpty {
            let key = v.key.lowercased()
            guard names[key] == nil else { continue }
            names[key] = v.name
            sheets[key] = v.faceSheet
        }
        return (names, sheets)
    }
}

extension GameSession {
    var people: StoryPeople {
        StoryPeople(world: world, party: party, looks: visualGuide.entries, bible: { [store, story] in store.bible(for: story) },
                    openWorld: { [store, story] in store.tableRules(for: story)?.isOpenWorld ?? false })
    }

    var mainCharacter: (name: String, key: String)? { people.main }
    var hostCharacterID: String? { people.hostCharacterID }
    var hostWorldCards: [WorldCard] { people.hostCards(pictures: guidePictures) }
    func withheldNames(for cards: [WorldCard]) -> Set<String> { people.withheldNames(for: cards) }
    func withheldNames(shown: [String]) -> Set<String> { people.withheldNames(shown: shown) }
    func looks(for cards: [WorldCard]) -> [VisualEntry] { people.looks(for: cards) }
    func looks(shown: Set<String>, withheld: Set<String>) -> [VisualEntry] { people.looks(shown: shown, withheld: withheld) }
    func speakers(for cards: [WorldCard]) -> (names: [String: String], sheets: [String: String]) { people.speakers(for: cards) }
}
