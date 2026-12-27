import Foundation

// MARK: The world record in the open story (the rules are Core/WorldRules.swift, what travels is Core/WorldWire.swift)

extension GameSession {
    /// The table setting Open world (kept with the table rules): every entry's known text for everyone.
    var openWorld: Bool { tableRules?.isOpenWorld ?? false }

    func setOpenWorld(_ on: Bool) {
        // Kept with the table rules but not part of what the DM reads, so it never waits for Apply now. With no
        // rules chosen yet the record holds only Open world, and the story still has no rules.
        if let r = TableRules.settingOpenWorld(on, in: tableRules) { store.saveTableRules(r, for: story) }
        else { store.removeTableRules(for: story) }
        objectWillChange.send()
    }

    /// The reference pictures of the visual guide by key, which is also the id of the world entry it shows.
    var guidePictures: [String: String] {
        Dictionary(visualGuide.entries.compactMap { e in e.referenceImage.map { (e.key, $0) } }, uniquingKeysWith: { a, _ in a })
    }

    /// Every way the DM may name a player character in a known-by list (name, character name, key), folded, to
    /// the id that character goes by.
    var worldCharacterIDs: [String: String] {
        var out: [String: String] = [:]
        var people = party.players.map { (key: $0.characterKey, name: $0.character) }
        if let main = mainCharacter { people.append((key: main.key, name: main.name)) }
        for p in people {
            guard let id = WorldWire.characterID(key: p.key, name: p.name) else { continue }
            for n in [p.key, p.name, p.name.split(separator: " ").first.map(String.init) ?? ""] where !n.isEmpty {
                out[WorldRules.fold(n)] = out[WorldRules.fold(n)] ?? id
            }
        }
        return out
    }

    /// What one player at the table may see of the world (nil: what the whole table knows, for a shared screen
    /// and the table's copy in iCloud).
    func worldCards(for playerID: UUID?) -> [WorldCard] {
        let reader = playerID.map { WorldWire.reader(for: party.player($0)) } ?? .table
        return WorldWire.cards(world, for: reader, openWorld: openWorld, pictures: guidePictures)
    }

    /// Names in the story text that open an entry on this phone.
    var worldLinks: [NameLink] { WorldWire.nameLinks(hostWorldCards) }

    // MARK: The world on the host's phone (the Codex)

    /// What the host may see: their own character's view plus the entries they unlocked with Spoilers (secrets
    /// included for those). Designs stay with the visual guide.
    var hostWorldView: [WorldRules.Seen] {
        WorldRules.view(world, for: .host(character: hostCharacterID, spoilers: worldSpoilers), openWorld: openWorld)
            .filter { $0.kind != .design }
    }

    /// Whether two or more players play from this phone, passing it around.
    var isPassedAround: Bool { party.players.filter { playsHere($0.id) }.count > 1 }

    /// What a name's page takes its status word, ties and pictures from, given the host's own view (`hostWorldView`,
    /// built once by the caller: it's the costly part): that view, or, on a phone that's passed around, only what the
    /// whole table knows. The host's unlocks never reach that one.
    func pageView(_ own: [WorldRules.Seen]) -> [WorldRules.Seen] {
        guard isPassedAround else { return own }
        return WorldRules.view(world, for: .host(character: nil, spoilers: []), openWorld: openWorld).filter { $0.kind != .design }
    }

    /// The pictures a look is in, for its page: none for a look whoever holds this phone may not see. `view` is the
    /// page's (`pageView`).
    func seenIn(_ key: String, in view: [WorldRules.Seen]) -> [ChapterPages.SeenIn] {
        guard looks(in: view).contains(where: { $0.key == key }) else { return [] }
        return ChapterPages.seenIn(key, chapter: story.chapter, pictures: illustrations, maySee: maySee)
    }

    /// Entries the host can't see yet: listed only as there, with the name only once the story showed it.
    var hiddenFromHost: [WorldEntry] { unseenByHost.filter { !$0.isRetired } }

    /// Every entry the host can't see, retired ones too: none of their looks shows on the host's phone.
    var unseenByHost: [WorldEntry] {
        let seen = Set(hostWorldView.map(\.id))
        return world.entries.filter { $0.kind != .design && !seen.contains($0.id) }
    }

    /// The visual guide's looks the host may see (Codex.visibleLooks): the lists, pages and menus use only these.
    var hostLooks: [VisualEntry] { looks(in: hostWorldView) }

    /// The looks someone with this view of the world may see.
    func looks(in view: [WorldRules.Seen]) -> [VisualEntry] {
        looks(shown: Set(view.map(\.id)), withheld: withheldNames(shown: view.flatMap { [$0.name] + $0.aliases }))
    }

    /// Whether the story has let this character speak, in any of these texts as the DM wrote them ({key} or
    /// {key|mood}, read the way the narrator reads them: spaces and capitals don't count).
    static func hasSpoken(_ key: String, in texts: [String]) -> Bool {
        let key = key.lowercased()
        return texts.contains { text in
            text.split(separator: "{", omittingEmptySubsequences: false).dropFirst().contains { part in
                guard let end = part.firstIndex(where: { $0 == "|" || $0 == "}" }) else { return false }
                return part[..<end].trimmingCharacters(in: .whitespaces).lowercased() == key
            }
        }
    }

    /// "Reveal to me (spoiler)": the host chose to see one entry in full, secret included. Only on this phone.
    func revealToHost(_ id: String) {
        guard world.entry(id) != nil else { return }
        worldSpoilers.insert(id)
        store.saveWorldSpoilers(worldSpoilers, for: story)
    }

    /// Hides an unlocked entry from the host again.
    func hideFromHost(_ id: String) {
        worldSpoilers.remove(id)
        store.saveWorldSpoilers(worldSpoilers, for: story)
    }

    // MARK: Changes

    /// Applies patches (WorldRules.apply) and saves. Returns what couldn't be done, for the DM's tool result.
    @discardableResult
    func updateWorld(_ patches: [WorldRules.Patch], by source: WorldEntry.Source) -> [WorldRules.Issue] {
        let (w, issues) = WorldRules.apply(patches, to: world, by: source, chapter: story.chapter)
        if w != world {
            world = w
            store.saveWorld(w, for: story)
        }
        syncWorldDesigns()
        return issues
    }

    /// The visual guide's designs as design entries of the world, and the design links of entries both know
    /// (WorldRules.syncDesigns), so a house's sigil reaches its knights in pictures. Run whenever either changes.
    func syncWorldDesigns() {
        let w = designsSynced(world)
        guard w != world else { return }
        world = w
        store.saveWorld(w, for: story)
    }

    func designsSynced(_ world: World) -> World {
        let designs = visualGuide.entries.filter { $0.kind == SharedDesignRules.kind }
            .map { WorldRules.GuideDesign(key: $0.key, name: $0.name, form: $0.form) }
        let uses = visualGuide.entries.compactMap { e in e.shares.map { (key: e.key, shares: $0) } }
        return WorldRules.syncDesigns(designs, uses: uses, in: world)
    }

    /// Changes which designs the world's entries show. Everyone who is painted differently because of it (a house's
    /// knights, but not one with a sigil of their own) gets their painted sheet again.
    func changeWorldDesigns(_ change: (World) -> World) {
        let before = world, after = change(world)
        guard after != before else { return }
        world = after
        store.saveWorld(after, for: story)
        let guide = visualGuide
        paintSheetsAgain(guide.entries.filter {
            $0.sheet == true && guide.pictureLook($0, world: before) != guide.pictureLook($0, world: after)
        })
    }

    /// A name a player looked up (Ask the DM's look-up), answered from what that player has seen: a new entry.
    /// With several players only the one who asked gets it, since the answer may rest on what they alone know. A name
    /// the world already has is left as the DM wrote it (one only some characters know too), except that a name another
    /// player looked up before gets this player's own answer.
    func keepLookedUp(term: String, text: String, asker: UUID?) {
        let name = WorldRules.fold(term)
        if let old = world.entries.first(where: { e in ([e.name] + e.allNames).contains { WorldRules.fold($0) == name } }) {
            guard old.isLookUp, party.isMultiplayer, let me = character(of: asker),
                  !old.knownBy.contains(where: { $0.character == me }) else { return }
            updateWorld([WorldRules.Patch(id: old.id, knownBy: [WorldEntry.Knowing(character: me, version: text)])], by: .keeper)
            return
        }
        var id = WorldRules.slug(term)
        var n = 2
        while world.entry(id) != nil { id = WorldRules.slug(term) + "-\(n)"; n += 1 }
        var p = WorldRules.Patch(id: id, kind: .custom, name: term)
        if party.isMultiplayer {
            // The answer is their version, and nothing is known for everyone, so an open world doesn't show it either.
            guard let me = character(of: asker) else { return }
            p.knownBy = [WorldEntry.Knowing(character: me, version: text)]
        } else { p.known = text; p.revealed = true }
        updateWorld([p], by: .keeper)
    }

    /// The id known-by lists use for whoever asks (nil: the host).
    private func character(of asker: UUID?) -> String? {
        guard let asker else { return hostCharacterID }
        return party.player(asker).flatMap { WorldWire.characterID(key: $0.characterKey, name: $0.character) }
    }

    /// The picture of an entry on this phone: its own painted one, else its visual guide entry's reference picture.
    func worldPictureURL(_ id: String) -> URL? {
        let file = world.entry(id)?.picture ?? visualGuide.entry(id)?.referenceImage
        return file.map { store.imageURL($0, story: story) }
    }
}
