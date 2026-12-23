import Foundation

// MARK: Story so far and "That's not right" (the rules are in Core/StorySoFar.swift)

extension GameSession {
    /// The Story so far page as every phone shows it: the player-safe parts of the bible, never the DM Vault.
    var storySoFar: StorySoFar.Page {
        StorySoFar.page(notes: store.bible(for: story))
    }

    /// The Codex's lists on the host's phone: the world as the host's character knows it plus the entries they
    /// chose to reveal, the visual guide's characters and places with no entry yet, and the entries hidden from
    /// them, listed only as there. Never a world secret or another character's version.
    var codex: Codex.Contents {
        let seen = hostWorldView                    // built once: it's the costly part
        let ids = Set(seen.map(\.id))
        let unseen = world.entries.filter { $0.kind != .design && !ids.contains($0.id) }
        return Codex.host(seen: seen, cards: hostWorldCards, world: world, hidden: unseen.filter { !$0.isRetired },
                          unlocked: worldSpoilers, guide: hostLooks, unseen: unseen)
    }

    /// A player's corrections still waiting for the DM, for their own phone.
    func waitingCorrections(by id: UUID?) -> [String] {
        guard let id else { return [] }
        return party.corrections.filter { $0.player == id }.map(\.text)
    }

    /// "That's not right": a player's note on what the story got wrong or forgot. It waits with the party and goes
    /// to the DM with the next turn, or sooner with the host's Apply now (ApplyNowSession.swift). At a table the host
    /// sees it come in, and on the Story so far page until it's sent.
    func addCorrection(_ raw: String, by id: UUID?) {
        if TypedText.isOverLimit(raw) { notice = TypedText.tooLong; return }
        guard let text = StorySoFar.cleanCorrection(raw) else { return }
        let p = party.isMultiplayer ? party.player(id) : nil
        let correction = StoryCorrection(player: p?.id, name: p?.name ?? "", character: p?.character ?? "", text: text)
        keepParty { $0.corrections.append(correction) }
        if let p, !playsHere(p.id) {
            tell("\(p.name) says the story so far isn't right: \u{201C}\(text)\u{201D}. The DM gets it with the next move, or use Apply now in the Codex's Story so far.", opens: .storySoFar)
        } else {
            tell("The DM gets your note with the next move, or tap Apply now.", opens: .storySoFar)
        }
    }

    func removeCorrection(_ id: UUID) {
        keepParty { $0.corrections.removeAll { $0.id == id } }
    }

    /// The waiting corrections, as a hidden note for the message going to the DM now, and cleared. If that turn
    /// fails, `post` puts the party back as it was, and the corrections with it.
    func takeCorrections() -> [JSON] {
        guard let note = StorySoFar.dmNote(party.corrections) else { return [] }
        updateParty { $0.corrections = [] }
        return [["type": "text", "text": .string(note)]]
    }
}
