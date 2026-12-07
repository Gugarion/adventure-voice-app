import Foundation

// MARK: Reactions on options outside a vote (the rules are in Core/OptionReactions.swift)

extension GameSession {
    /// The turns whose options can be reacted to (the ones for the whole party), with their fingerprints.
    var optionStamps: [Int: String] {
        var out: [Int: String] = [:]
        for e in entries where e.role == .dm {
            guard let p = e.parsed, !p.options.isEmpty, p.playerOptions.isEmpty else { continue }
            out[e.id] = OptionReactions.stamp(p.options.map { (letter: $0.letter, text: $0.text) })
        }
        return out
    }

    /// A player's emoji on one of a turn's options. Any player can, whoever else is here: it stays with the
    /// turn for the others to find. With a vote open on the turn it goes into the vote instead.
    func reactToOption(turn: Int, letter: String, emoji: String, by id: UUID) {
        guard party.isMultiplayer, party.player(id) != nil else { return }
        if let c = party.choice, c.turn == turn { choose(.react(option: letter, emoji: emoji), by: id); return }
        let stamps = optionStamps
        guard let stamp = stamps[turn],
              entries.first(where: { $0.id == turn })?.parsed?.options.contains(where: { $0.letter == letter }) == true else { return }
        var r = party.optionReactions
        _ = r.keep(stamps)
        guard r.react(turn: turn, stamp: stamp, letter: letter, emoji: emoji, by: id) else { return }
        logEvent(.emoji, player: id, emoji, detail: letter)
        updateParty { $0.optionReactions = r }
    }

    /// Reactions left on turns that are gone (taken back, or from an earlier chapter) are dropped.
    func tidyOptionReactions() {
        var r = party.optionReactions
        if r.keep(optionStamps) { updateParty { $0.optionReactions = r } }
    }

    /// What the table sees: "<turn>:<letter>" -> taps.
    var optionReactions: [String: [String]] { party.isMultiplayer ? party.optionReactions.flat : [:] }
}
