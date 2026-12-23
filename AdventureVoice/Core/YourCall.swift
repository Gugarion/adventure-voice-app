import Foundation

/// A check-in: the DM was about to have a character do something consequential their player didn't pick, so
/// it stops first and asks: `[[your call: mara]] Mara is about to dive behind the wall.` then A) and B)
/// alternatives. The player says OK, picks one, or says what their character does instead.
struct YourCallCheck: Hashable {
    var key: String                  // the character's key, lowercased, as the DM wrote it
    var text: String                 // "Mara is about to dive behind the wall."
    var alternatives: [TurnOption] = []
}

/// A character's arc card: what they want, a flaw or fear, a line they won't cross, and a bond with each other
/// character. The DM tests one item about once a chapter; only the player rewrites the card.
struct ArcCard: Codable, Hashable {
    var want = ""
    var flaw = ""                    // a flaw or a fear
    var line = ""                    // "never kills"
    var bonds: [String: String] = [:]   // another player's id -> the bond with their character

    var isEmpty: Bool {
        [want, flaw, line].allSatisfy { $0.trimmingCharacters(in: .whitespaces).isEmpty }
            && bonds.values.allSatisfy { $0.trimmingCharacters(in: .whitespaces).isEmpty }
    }

    /// One line for the DM: "Want: ...; flaw or fear: ...; line: ...; bonds: with Theo: ...".
    func forDM(name: (UUID) -> String?) -> String {
        var parts: [String] = []
        func add(_ label: String, _ value: String) {
            let v = value.trimmingCharacters(in: .whitespacesAndNewlines)
            if !v.isEmpty { parts.append("\(label): \(v)") }
        }
        add("want", want)
        add("flaw or fear", flaw)
        add("line", line)
        let bonds = self.bonds.compactMap { k, v -> String? in
            let b = v.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !b.isEmpty, let id = UUID(uuidString: k), let n = name(id) else { return nil }
            return "with \(n): \(b)"
        }.sorted()
        if !bonds.isEmpty { parts.append("bonds: " + bonds.joined(separator: ", ")) }
        return parts.joined(separator: "; ")
    }
}

/// Plain rules for Your call (check-ins and Retouch) and arc cards, so they're under test.
enum YourCallRules {
    /// `[[your call: mara]] Mara is about to ...` -> ("mara", "Mara is about to ...").
    static func marker(_ line: String) -> (key: String, text: String)? {
        guard let m = line.firstMatch(of: #/^\[\[\s*your call\s*:\s*([^\]]+?)\s*\]\]\s*(.*)$/#.ignoresCase()) else { return nil }
        let key = String(m.1).trimmingCharacters(in: .whitespaces).lowercased()
        return key.isEmpty ? nil : (key, String(m.2).trimmingCharacters(in: .whitespaces))
    }

    static func isOK(_ text: String) -> Bool {
        let t = text.lowercased().trimmingCharacters(in: .punctuationCharacters.union(.whitespaces))
        return ["ok", "okay", "yes", "yep", "sure", "fine", "go ahead", "do it", "that's fine", "ok go ahead", "keep it"].contains(t)
    }

    /// What goes to the DM when the player answers a check-in.
    static func answer(_ text: String, by label: String, check: YourCallCheck) -> String {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if t.isEmpty || isOK(t) { return "[[your call]] \(label): OK, go ahead with it." }
        if let letter = TableLog.optionLetter(t, options: check.alternatives),
           let alt = check.alternatives.first(where: { $0.letter == letter }) {
            return "[[your call]] \(label) changes it: \(alt.text)"
        }
        return "[[your call]] \(label) changes it: \(t)"
    }

    /// What the transcript shows for an answer.
    static func publicView(_ text: String) -> String {
        String(text.dropFirst("[[your call]]".count)).trimmingCharacters(in: .whitespaces)
    }

    /// Asks for a passage rewritten with only the telling changed: the same events and outcomes, in the same format.
    static func rewritePrompt(passage: String, character: String, fix: String) -> String {
        """
        Rewrite this passage from the story so that \(character) is written the way their player describes. Change only how \(character) speaks, acts in manner, or why they do it: every event and outcome stays exactly the same, and so does everything about the other characters. Keep the same format: any {speaker|mood} tags, [[...]] lines and A) B) C) option lines exactly as they are. Reply with only the rewritten passage.

        The player says: \(fix)

        Passage:
        \(passage)
        """
    }

    /// The note the DM gets after a Retouch, so the fix carries forward.
    static func retouchNote(player: String, character: String, fix: String, outcome: Bool) -> String {
        outcome
            ? "\(player) said that's not what \(character) would do, and asked for the outcome to change: \(fix)."
            : "\(player)\(notHow)\(character) would be, so the passage was revised: \(fix). Keep playing \(character) that way, and update their profile with update_party."
    }

    static let confessional = "Confessional from "
    private static let notHow = " said that's not how "

    /// A waiting table note that holds a player's own words, not one the app wrote.
    static func isPlayersNote(_ note: String) -> Bool { note.hasPrefix(confessional) || note.contains(notHow) }

    /// An outcome can be retouched only on the latest DM turn, while nobody has acted on it yet.
    static func canChangeOutcome(entry: Int, latestDM: Int?, lastEntry: Int?, votesIn: Bool) -> Bool {
        entry == latestDM && lastEntry == entry && !votesIn
    }
}

extension Party {
    /// The arc cards for the DM, one sentence per character that has one, and who skipped theirs.
    func arcLines() -> [String] {
        var out: [String] = []
        for p in players {
            let who = p.character.isEmpty ? p.name : p.character
            if let a = p.arc, !a.isEmpty {
                let names = { (id: UUID) -> String? in self.player(id).map { $0.character.isEmpty ? $0.name : $0.character } }
                out.append("Arc card for \(who) (only \(p.name) changes it): \(a.forDM(name: names)).")
            } else if p.arcOffered {
                out.append("\(p.name) skipped \(who)'s arc card for now.")
            }
        }
        return out
    }

    func retouchKey(chapter: Int, turn: Int) -> String { "\(chapter)-\(turn)" }
}
