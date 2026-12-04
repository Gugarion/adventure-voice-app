import Foundation

/// How a closed Party choice or Spotlight shows in the story for every player: the options as they were voted
/// on (each once), with who voted, the vote count and the emoji, the one that went ahead marked, and a short
/// line saying how it was decided. What only the DM reads (Meanwhile moves, Help or Hinder lines, how
/// players go along, the steering) never shows. Names are written in when it closes, so a joined phone
/// shows it as it is. Plain rules, so they're under test.
struct ChoiceResult: Codable, Hashable {
    struct Reaction: Codable, Hashable {
        var emoji: String
        var count: Int
    }

    struct Row: Codable, Hashable, Identifiable {
        var letter: String
        var text: String
        var author: String?             // a player's added option: whose idea it was
        var voters: [String]
        var reactions: [Reaction]
        var won: Bool
        var full: String? = nil         // a long option's whole text (`text` is then its summary)
        var id: String { letter }
    }

    var decider: String?                // a Spotlight: whose call it was
    var rows: [Row]
    var dmPick: [String]                // players who let the DM pick
    var outcome: String
}

extension PartyChoice {
    /// The round as the story shows it once it has closed.
    func result(name: (UUID) -> String, turns: [UUID: Int], current: UUID? = nil) -> ChoiceResult {
        let won = winner(turns: turns, current: current)
        func names(for id: String) -> [String] {
            votes.filter { $0.value == id }.compactMap { UUID(uuidString: $0.key) }.map(name).sorted()
        }
        let rows = options.map { o in
            ChoiceResult.Row(letter: o.letter, text: o.shown, author: o.author.map(name), voters: names(for: o.id),
                             reactions: reactionCounts(o.id).map { ChoiceResult.Reaction(emoji: $0.emoji, count: $0.count) },
                             won: o.id == won, full: o.isLong ? o.text : nil)
        }
        return ChoiceResult(decider: decider.map(name), rows: rows, dmPick: names(for: Self.dmPicks),
                            outcome: outcomeLine(won: won, name: name, turns: turns, current: current))
    }

    private func outcomeLine(won: String?, name: (UUID) -> String, turns: [UUID: Int], current: UUID?) -> String {
        let letter = won.flatMap { option($0)?.letter }
        if let d = decider {
            let who = name(d)
            if let pick = votes[d.uuidString] {
                return pick == Self.dmPicks ? "\(who) lets the DM pick." : "\(who)'s call: \(letter ?? pick)."
            }
            if let letter { return "\(who) didn't decide, so the table's lean goes ahead: \(letter)." }
            return won == Self.dmPicks ? "\(who) didn't decide, and the table lets the DM pick."
                                       : "\(who) didn't decide, so the DM picks for them."
        }
        guard let won else { return "Nobody voted, so the DM picks." }
        if won == Self.dmPicks { return "The party lets the DM pick." }
        let shown = letter ?? won
        if let breaker = tieBreaker(turns: turns, current: current) { return "Tie, broken by \(name(breaker)): \(shown)." }
        let count = votes.values.filter { $0 == won }.count
        return "The party goes with \(shown), \(count) vote\(count == 1 ? "" : "s")."
    }
}

extension PartyChoice {
    /// The short line a closed round shows when its ChoiceResult isn't there (rounds closed before results were
    /// kept): only how it was decided, never the votes spelled out or what the DM is told to do with them.
    static func publicSummary(_ text: String) -> String {
        var out: [String] = []
        for raw in text.split(separator: "\n").map(String.init) {
            let line = raw.replacingOccurrences(of: "[[party choice]] ", with: "")
            if line.hasPrefix("Tied between"), let r = line.range(of: "the party attempts ") {
                out.append("Tie: the party attempts " + line[r.upperBound...])
            } else if line.hasPrefix("The party attempts") {
                out.append(line)
            } else if line.hasPrefix("The party lets you pick") {
                out.append("The party lets the DM pick.")
            } else if line.hasPrefix("Nobody voted") {
                out.append("Nobody voted, so the DM picks.")
            } else if let r = line.range(of: " didn't decide in time") {
                let who = line[..<r.lowerBound]
                if let lean = line.range(of: "table's leaning: ") {
                    out.append("\(who) didn't decide, so the table's lean goes ahead: " + line[lean.upperBound...])
                } else {
                    out.append("\(who) didn't decide, so the DM picks for them.")
                }
            } else if line.hasSuffix(" lets you pick.") {
                out.append(line.replacingOccurrences(of: " lets you pick.", with: " lets the DM pick."))
            } else if line.contains(" chose ") && !line.hasPrefix("It was ") {
                out.append(line)
            }
        }
        return out.isEmpty ? "The table decided." : out.joined(separator: " ")
    }
}
