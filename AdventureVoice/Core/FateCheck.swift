import Foundation

/// Stakes without dice rules. When an outcome is in doubt the app draws the result before the DM writes, so
/// the DM can't soften it, and the DM then tells what happened. No numbers to track and no timers.
enum FateOutcome: String, Codable, CaseIterable {
    case cleanSuccess, successAtCost, setback, disaster

    var title: String {
        switch self {
        case .cleanSuccess: return "Clean success"
        case .successAtCost: return "Success at a cost"
        case .setback: return "Setback"
        case .disaster: return "Disaster"
        }
    }

    var forDM: String {
        switch self {
        case .cleanSuccess: return "It works as intended."
        case .successAtCost: return "It works, but something is lost, spent or complicated."
        case .setback: return "It doesn't work, and the situation gets harder. The story moves on, never to a dead end."
        case .disaster: return "It goes badly wrong, with a consequence that lasts."
        }
    }
}

/// A drawn result, kept with the turn it belongs to so everyone can see it and it can't be drawn again.
struct FateResult: Codable, Hashable {
    var turn: Int
    var player: UUID?
    var outcome: FateOutcome
    var edge: Int
}

enum FateCheck {
    /// The chance of each outcome, in order, for a difficulty stop (TableRules "difficulty") and an edge:
    /// +1 when the character is well placed for this (their strength, good help), -1 when badly placed.
    static func odds(difficulty: Int, edge: Int = 0) -> [(outcome: FateOutcome, chance: Double)] {
        let table: [[Double]] = [
            [0.60, 0.30, 0.09, 0.01],     // gentle
            [0.45, 0.35, 0.17, 0.03],     // fair
            [0.30, 0.38, 0.26, 0.06],     // hard
            [0.20, 0.35, 0.33, 0.12],     // brutal
        ]
        var row = table[min(max(difficulty, 0), table.count - 1)]
        let shift = 0.12 * Double(min(max(edge, -1), 1))
        // An edge moves chance between the best and the two worst outcomes; nothing goes below zero.
        let moved = shift >= 0 ? min(shift, row[2] + row[3]) : -min(-shift, row[0])
        row[0] += moved
        let worse = row[2] + row[3]
        if worse > 0 {
            let share2 = row[2] / worse
            row[2] -= moved * share2
            row[3] -= moved * (1 - share2)
        }
        return zip(FateOutcome.allCases, row).map { ($0, $1) }
    }

    /// The outcome for a roll from 0 up to (not including) 1.
    static func outcome(roll: Double, difficulty: Int, edge: Int = 0) -> FateOutcome {
        var left = min(max(roll, 0), 0.999_999)
        for (outcome, chance) in odds(difficulty: difficulty, edge: edge) {
            if left < chance { return outcome }
            left -= chance
        }
        return .disaster
    }

    static func draw(turn: Int, player: UUID?, rules: TableRules, edge: Int = 0) -> FateResult {
        FateResult(turn: turn, player: player,
                   outcome: outcome(roll: Double.random(in: 0..<1), difficulty: rules.stop("difficulty"), edge: edge), edge: edge)
    }

    /// The line the DM gets with the player's move. The DM writes how it happens, not whether.
    static func forDM(_ r: FateResult) -> String {
        noteTag + " The app drew: \(r.outcome.title). \(r.outcome.forDM) Write the outcome that way; don't change or mention the draw."
    }

    static let noteTag = "[[fate]]"

    /// Whether a piece of a message is the fate note, which players never read as text.
    static func isNote(_ text: String) -> Bool { text.hasPrefix(noteTag) }

    /// The outcome a fate note carries, so a saved turn shows its draw again after a reload.
    static func outcome(inNote text: String) -> FateOutcome? {
        guard isNote(text) else { return nil }
        return FateOutcome.allCases.first { text.hasPrefix(noteTag + " The app drew: \($0.title).") }
    }

    // MARK: When the app draws

    /// The DM ends a turn with `[[at stake]]` (the next move's outcome is in doubt) or `[[at stake: high]]` (a lot
    /// hangs on it). Nil for any other line.
    static func stakesMarker(_ line: String) -> FateStakes? {
        let t = line.trimmingCharacters(in: .whitespaces).lowercased()
        guard t.hasPrefix("[["), t.hasSuffix("]]") else { return nil }
        let inside = t.dropFirst(2).dropLast(2).trimmingCharacters(in: .whitespaces)
        guard inside.hasPrefix("at stake") else { return nil }
        let level = inside.dropFirst("at stake".count).trimmingCharacters(in: CharacterSet(charactersIn: ": "))
        return level == "high" ? .high : .doubt
    }

    /// Whether the move answering a turn with these stakes gets a fate check, at this stop of the "fate" dial
    /// (TableRules): never when it's off, a lot at stake for "Big moments", any doubt for "Often".
    static func isDue(stakes: FateStakes?, dial: Int) -> Bool {
        guard let stakes else { return false }
        switch dial {
        case 1: return stakes == .high
        case 2...: return true
        default: return false
        }
    }

    /// Which draw a move uses: one per DM turn (the chapter, its place in the chapter, and its words). A move
    /// sent again after an undo, or a different move answering the same turn, gets the same draw, so stepping
    /// back can't buy a better result. A turn the DM wrote anew is a new moment and gets a new one.
    static func key(chapter: Int, turn: Int, text: String) -> String {
        "ch\(chapter)-t\(turn)-" + RewindRules.digest(text).prefix(16)
    }

    /// The line players see with the move.
    static func shown(_ outcome: FateOutcome) -> String { "Fate: " + outcome.title.lowercased() }
}

/// How much hangs on the players' next move, as the DM marked its turn.
enum FateStakes: String, Codable, Hashable {
    case doubt, high
}

/// A draw kept for a DM turn (FateCheck.key), so a replay of that turn finds it.
struct KeptFate: Codable, Hashable {
    var key: String
    var result: FateResult
}
