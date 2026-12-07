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
        "[[fate]] The app drew: \(r.outcome.title). \(r.outcome.forDM) Write the outcome that way; don't change or mention the draw."
    }
}
