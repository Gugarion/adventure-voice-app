import Foundation

/// When the table is waiting on the players on this phone: their turn, a vote they haven't cast, a plan to react
/// to, a check-in, an undo to agree to, a move for the round. Something new waiting gets one chime and a tap
/// (never repeated, never a countdown), and the card that needs them glows until they act. Plain rules, so
/// they're under test.
enum WaitingCue {
    enum Reason: String, CaseIterable { case turn, choice, vote, reaction, undo, call, move }

    /// What one phone's players owe the table right now.
    struct Table {
        var mine: Set<UUID>
        var active: UUID? = nil                 // whose turn it is
        var turnOpen = false                    // the DM is done and the turn waits for a move
        var choice: PartyChoice? = nil
        var skipVote: SkipVote? = nil
        var reaction: ReactionBeat? = nil
        var undoWaitingOn: [UUID] = []
        var call: UUID? = nil                   // whose Your call check-in is open
        var collectsMoves = false               // an encounter, plan or montage round
        var undeclared: Set<UUID> = []          // players here who haven't given their move for the round
    }

    static func reasons(_ t: Table) -> Set<Reason> {
        guard !t.mine.isEmpty else { return [] }
        var out: Set<Reason> = []
        if let c = t.choice, choiceWaits(c, on: t.mine) { out.insert(.choice) }
        if let a = t.active, t.mine.contains(a), t.turnOpen, t.choice == nil, !t.collectsMoves { out.insert(.turn) }
        if let v = t.skipVote, v.voters.contains(where: { t.mine.contains($0) && v.votes[$0.uuidString] == nil }) { out.insert(.vote) }
        if let r = t.reaction, r.players.contains(where: { t.mine.contains($0) && r.answers[$0.uuidString] == nil }) { out.insert(.reaction) }
        if t.undoWaitingOn.contains(where: t.mine.contains) { out.insert(.undo) }
        if let c = t.call, t.mine.contains(c) { out.insert(.call) }
        if t.collectsMoves, !t.undeclared.isDisjoint(with: t.mine) { out.insert(.move) }
        return out
    }

    /// A Party choice waits on a player who hasn't voted (in a Spotlight, only on its player).
    static func choiceWaits(_ c: PartyChoice, on mine: Set<UUID>) -> Bool {
        let owing = c.decider.map { [$0] } ?? c.voters
        return owing.contains { mine.contains($0) && c.votes[$0.uuidString] == nil }
    }

    /// Chime and tap only when something new is waiting, not again for what was already waiting.
    static func shouldCue(before: Set<Reason>, now: Set<Reason>) -> Bool { !now.subtracting(before).isEmpty }

    /// The badge on the card that needs them.
    static let badge = "Waiting on you"
}
