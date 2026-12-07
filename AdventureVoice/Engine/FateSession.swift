import Foundation

// MARK: Fate checks in play (the rules are in Core/FateCheck.swift)

extension GameSession {
    /// The hidden fate note for a move, when the table rules turn fate checks on and the DM marked its last turn
    /// as one whose outcome is in doubt. The draw happens here, before the DM writes, so the DM can't soften it.
    /// It rides in the move's own message, so it is saved with the turn and shown again after a reload.
    func fateNote(for text: String, by speaker: PartyPlayer?) -> [DMPart] {
        guard let r = drawFate(for: text, by: speaker?.id) else { return [] }
        return [.text(FateCheck.forDM(r))]
    }

    /// The draw for a move answering the latest DM turn: the one already kept for that turn if there is one (a
    /// move sent again after an undo, or a failed turn tried again), otherwise a new one, kept at once.
    func drawFate(for text: String, by player: UUID?) -> FateResult? {
        guard let rules = tableRules, let turn = latestDMTurn, let index = turn.dmTurn,
              FateCheck.isDue(stakes: turn.parsed?.stakes, dial: rules.stop("fate")),
              !text.hasPrefix("Begin Chapter"), !text.hasPrefix("[[skip]]") else { return nil }
        let key = FateCheck.key(chapter: story.chapter, turn: index, text: turn.text)
        var kept = store.fateResults(for: story)
        if let r = kept.last(where: { $0.key == key })?.result { return r }
        let r = FateCheck.draw(turn: index, player: player, rules: rules)
        kept.append(KeptFate(key: key, result: r))
        store.saveFateResults(Array(kept.suffix(StoryStore.fateResultsKept)), for: story)
        return r
    }
}

extension StoryStore {
    /// Draws kept per story (the newest), enough to cover every turn Undo can step back over.
    static let fateResultsKept = 200

    /// Every fate check drawn in a story, oldest first. Undo doesn't touch them, so a replayed turn finds its draw.
    func fateResults(for s: StoryMeta) -> [KeptFate] {
        loadList(KeptFate.self, dir(s).appendingPathComponent("fate.json")) ?? []
    }

    func saveFateResults(_ list: [KeptFate], for s: StoryMeta) {
        store(list, dir(s).appendingPathComponent("fate.json"))
    }
}
