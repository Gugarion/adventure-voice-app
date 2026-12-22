import Foundation

/// A name's page (the Codex's one template, Views/NamePageViews.swift) joins what the story keeps about one name in
/// three places: the world entry, the visual guide's look and the players who play it. They share a key when the
/// DM used the same one; otherwise they meet by name or other name, case and accents ignored (World.find).
enum NamePages {
    /// The look for a world entry: the one with its id as key, else one named like the entry or one of its other names.
    static func look(for entry: WorldEntry, in guide: [VisualEntry]) -> VisualEntry? {
        if let same = guide.first(where: { $0.key == entry.id }) { return same }
        let names = Set(entry.names.map(WorldRules.fold))
        return guide.first { $0.kind != SharedDesignRules.kind && names.contains(WorldRules.fold($0.name)) }
    }

    /// The world entry for a look: the one with its key as id, else the one its name refers to. Designs are kept
    /// in step with their own entries (WorldRules.syncDesigns), so they only match by key.
    static func entry(for look: VisualEntry, in world: World) -> WorldEntry? {
        if let same = world.entry(look.key) { return same }
        guard look.kind != SharedDesignRules.kind else { return nil }
        return world.find(look.name).flatMap { $0.kind == .design ? nil : $0 }
    }

    /// The players whose character this name is: by the look's key, else by the character's name.
    static func players(key: String?, names: [String], in players: [PartyPlayer]) -> [PartyPlayer] {
        let folded = Set(names.map(WorldRules.fold).filter { !$0.isEmpty })
        return players.filter { p in
            if let key, !key.isEmpty, p.characterKey == key { return true }
            let c = WorldRules.fold(p.character)
            return !c.isEmpty && folded.contains(c)
        }
    }

    /// The look a player's character has: by key, else by the character's name.
    static func look(of player: PartyPlayer, in guide: [VisualEntry]) -> VisualEntry? {
        if !player.characterKey.isEmpty, let same = guide.first(where: { $0.key == player.characterKey }) { return same }
        let c = WorldRules.fold(player.character)
        guard !c.isEmpty else { return nil }
        return guide.first { $0.kind != SharedDesignRules.kind && WorldRules.fold($0.name) == c }
    }

    /// Whether a world card (a joined phone's view) is this player's own character, so their page shows the
    /// Look and Player sections.
    static func isOwn(_ card: WorldCard, character: String) -> Bool {
        let c = WorldRules.fold(character)
        guard !c.isEmpty else { return false }
        return ([card.name] + (card.aliases ?? [])).contains { WorldRules.fold($0) == c }
    }
}

extension Codex {
    /// The looks a reader may see: none for an entry hidden from them, by its id or by any of its names, and none
    /// under a name they don't know (`withheld`, from WorldRules.withheldNames), nor a design named after one.
    static func visibleLooks(_ guide: [VisualEntry], hidden: [WorldEntry], withheld: Set<String>? = nil) -> [VisualEntry] {
        let hidden = hidden.filter { !$0.isLookUp }
        let ids = Set(hidden.map(\.id))
        let names = Set(hidden.flatMap { [$0.name] + $0.aliases + $0.allNames }.map(WorldRules.fold)).union(withheld ?? [])
        return guide.filter {
            !ids.contains($0.key) && !names.contains(WorldRules.fold($0.name))
                && !($0.kind == SharedDesignRules.kind && WorldRules.holds($0.name, withheld ?? names))
        }
    }
}
