import Foundation

// MARK: Snap moments and Confessionals

extension GameSession {
    /// A Snap: the latest DM turn is a split-second moment for one player, so only they answer.
    var snapPlayer: UUID? {
        guard party.isMultiplayer, let last = entries.last, last.role == .dm, last.parsed?.snap == true else { return nil }
        return party.spotlightID ?? party.active?.id
    }

    /// "What is Mara really thinking?" Told to the DM alone, never shown to the table; it feeds the
    /// character's arc and the chapter's recap.
    func confess(_ raw: String, by id: UUID?) {
        let text = String(raw.trimmingCharacters(in: .whitespacesAndNewlines).prefix(Self.maxConfessionalLength))
        guard !text.isEmpty else { return }
        let p = party.player(id) ?? party.players.first
        let who = p.map { $0.character.isEmpty ? $0.name : $0.character } ?? "The player's character"
        logEvent(.confessional, player: p?.id, text)
        tellDM("Confessional from \(p?.name ?? "the player"), for you alone: what \(who) is really thinking is \"\(text)\". Never reveal it directly; let it colour \(who)'s scenes, and use it for their arc.")
        if p.map({ playsHere($0.id) }) ?? true { notice = "Only the DM knows." }
    }

    static let maxConfessionalLength = 400
}
