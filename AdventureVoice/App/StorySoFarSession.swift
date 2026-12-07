import Foundation

// MARK: Story so far and "That's not right" (the rules are in Core/StorySoFar.swift)

extension GameSession {
    /// The Story so far page as the host's phone shows it: the player-safe parts of the bible, the lore and the
    /// names of the characters and places in the visual guide. Never the DM Vault.
    var storySoFar: StorySoFar.Page {
        StorySoFar.page(notes: store.bible(for: story), lore: lore, guide: visualGuide.entries)
    }

    /// "That's not right": a player's note on what the story got wrong or forgot. It waits with the party and goes
    /// to the DM with the next turn. At a table the host sees it come in, and on the Story so far page until it's sent.
    func addCorrection(_ raw: String, by id: UUID?) {
        guard let text = StorySoFar.cleanCorrection(raw) else { return }
        let p = party.isMultiplayer ? party.player(id) : nil
        updateParty {
            $0.corrections.append(StoryCorrection(player: p?.id, name: p?.name ?? "", character: p?.character ?? "", text: text))
        }
        if let p, !playsHere(p.id) {
            notice = "\(p.name) says the story so far isn't right: \u{201C}\(text)\u{201D}. The DM gets it with the next turn."
        } else {
            notice = "The DM gets your note with the next turn."
        }
    }

    func removeCorrection(_ id: UUID) {
        updateParty { $0.corrections.removeAll { $0.id == id } }
    }

    /// The waiting corrections, as a hidden note for the message going to the DM now, and cleared. If that turn
    /// fails, `post` puts the party back as it was, and the corrections with it.
    func takeCorrections() -> [JSON] {
        guard let note = StorySoFar.dmNote(party.corrections) else { return [] }
        updateParty { $0.corrections = [] }
        return [["type": "text", "text": .string(note)]]
    }
}
