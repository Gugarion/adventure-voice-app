import Foundation

/// A short hidden note to the DM about what the last turns have in common: the same opening, the same kind of choice,
/// a stock phrase, all talk, a character nobody has seen, a thread left lying. The app counts, the DM decides. It goes
/// with the turn's standing block (GameSession.standingBlock), is never kept, and is left out when nothing repeats.
enum DirectorNote {
    static let noteTag = "[[director]]"

    /// One DM turn, as far as the note counts it.
    struct Turn: Equatable {
        var body: String
        var spoken = 0             // how many of its characters somebody says aloud
        var options: [String] = []

        init(body: String, spoken: Int = 0, options: [String] = []) {
            self.body = body
            self.spoken = spoken
            self.options = options
        }

        init(_ turn: ParsedTurn) {
            let choices = turn.options.isEmpty ? turn.playerOptions.flatMap(\.options) : turn.options
            self.init(body: turn.body, spoken: turn.speech.reduce(0) { $0 + $1.length }, options: choices.map(\.text))
        }
    }

    /// - Parameters:
    ///   - turns: the chapter's story turns, oldest first, without the setup.
    ///   - said: what the players said lately, so a thread they brought up counts as touched.
    ///   - threads: the open threads in the story's notes (`threads(in:)`).
    ///   - players: the characters of the players who are here. One player is always in the scene, so they don't count.
    ///   - names: the names the story uses. Repeating a name is no tic.
    static func note(turns: [Turn], said: [String] = [], threads: [String] = [], players: [String] = [],
                     names: [String] = []) -> String? {
        let nameWords = Set((names + players).flatMap(words))
        let lines = [
            unseen(players, in: turns),
            forgotten(threads, turns: turns, said: said, players: players),
            stockPhrases(turns.suffix(8).map(\.body), names: nameWords),
            sameChoice(turns, names: nameWords),
            sameOpening(turns),
            allTalk(turns)
        ].compactMap { $0 }
        guard !lines.isEmpty else { return nil }
        return ([noteTag + " Counted by the app over the last turns. Use what fits this moment, leave the rest:"]
                + lines.map { "- " + $0 }).joined(separator: "\n")
    }

    // MARK: What it counts

    private static func unseen(_ players: [String], in turns: [Turn]) -> String? {
        let span = 4
        guard players.count > 1, turns.count >= span else { return nil }
        let seen = Set(turns.suffix(span).flatMap { words($0.body).map(bare) })
        let missing = players.filter { name in
            let parts = words(name).filter { $0.count > 2 }
            return !parts.isEmpty && seen.isDisjoint(with: parts)
        }
        guard !missing.isEmpty else { return nil }
        return "Not in the last \(span) turns: \(missing.joined(separator: ", ")). Give them a part in this one."
    }

    /// Only every fourth turn: a thread is worth a reminder, not a push at every step.
    private static func forgotten(_ threads: [String], turns: [Turn], said: [String], players: [String]) -> String? {
        let span = 8
        guard turns.count >= span, turns.count.isMultiple(of: 4) else { return nil }
        let own = Set(players.flatMap(words))
        let lately = (turns.suffix(span).map(\.body) + said).map { Set(words($0).map(stem)) }
        let left = threads.filter { thread in
            let marks = Set(words(thread).filter { $0.count > 3 && !filler.contains($0) && !own.contains(bare($0)) }.map(stem))
            guard !marks.isEmpty else { return false }
            return !lately.contains { $0.intersection(marks).count >= min(2, marks.count) }
        }
        guard !left.isEmpty else { return nil }
        let shown = left.prefix(2).map { "\"" + short($0) + "\"" }.joined(separator: ", ")
        return "Open threads untouched for \(span) turns: \(shown). Pick one up when the scene allows."
    }

    private static func stockPhrases(_ bodies: [String], names: Set<String>) -> String? {
        let found = phrases(bodies, names: names)
        guard !found.isEmpty else { return nil }
        return "Used again and again: " + found.map { "\"\($0)\"" }.joined(separator: ", ") + ". Find other words."
    }

    private static func sameChoice(_ turns: [Turn], names: Set<String>) -> String? {
        let last = turns.filter { !$0.options.isEmpty }.suffix(3)
        guard last.count == 3 else { return nil }
        let sets = last.map { Set($0.options.compactMap { words($0).first }) }
        let shared = sets.dropFirst().reduce(sets[0]) { $0.intersection($1) }.subtracting(filler).subtracting(names)
        guard !shared.isEmpty else { return nil }
        let verbs = shared.sorted().map { "\"\($0)\"" }.joined(separator: " and ")
        return "Each of the last 3 sets of choices had one that starts with \(verbs). Offer other ways to act."
    }

    private static func sameOpening(_ turns: [Turn]) -> String? {
        let opens = turns.map { bare(words($0.body).first ?? "") }
        guard let last = opens.last, !last.isEmpty else { return nil }
        let run = opens.reversed().prefix { $0 == last }.count
        return run >= 3 ? "The last \(run) turns all opened with \"\(last)\". Open another way." : nil
    }

    private static func allTalk(_ turns: [Turn]) -> String? {
        let last = turns.suffix(4)
        guard last.count == 4 else { return nil }
        let talk = last.map { Double($0.spoken) / Double(max(1, $0.body.count)) }
        return talk.allSatisfy { $0 >= 0.3 } ? "The last 4 turns were mostly talk. Let something happen." : nil
    }

    // MARK: Reading the text

    /// Phrases of three to five words that came back in three or more of these turns, the most telling first. Shorter
    /// ones are nearly always things in the scene ("fire door"), which have every right to come back.
    static func phrases(_ bodies: [String], names: Set<String> = []) -> [String] {
        // The list of filler words is English. In a story told in another language this would only find "in the".
        let all = bodies.flatMap(words)
        guard !all.isEmpty, Double(all.filter(filler.contains).count) / Double(all.count) > 0.25 else { return [] }
        var seen: [String: Int] = [:]
        for body in bodies {
            for phrase in Set(clauses(body).flatMap { runs(words($0), names: names) }) { seen[phrase, default: 0] += 1 }
        }
        let ranked = seen.filter { $0.value >= 3 }.sorted {
            let a = $0.value * $0.key.count, b = $1.value * $1.key.count
            return a == b ? $0.key < $1.key : a > b
        }
        var kept: [String] = []
        for (phrase, _) in ranked where kept.count < 3 {
            let telling = Set(words(phrase)).subtracting(filler)
            if kept.allSatisfy({ telling.intersection(words($0)).count < 2 }) { kept.append(phrase) }
        }
        return kept
    }

    private static func runs(_ w: [String], names: Set<String>) -> [String] {
        guard w.count > 2 else { return [] }
        var out: [String] = []
        for size in 3...5 where size <= w.count {
            for start in 0...(w.count - size) {
                let run = w[start..<start + size]
                guard let first = run.first, let last = run.last, !filler.contains(first), !filler.contains(last) else { continue }
                if run.filter({ !filler.contains($0) && !names.contains(bare($0)) }).count >= 2 { out.append(run.joined(separator: " ")) }
            }
        }
        return out
    }

    /// The open threads as the story's notes list them, one a line. Nothing out of the Vault.
    static func threads(in bible: String) -> [String] {
        NotesSections.split(NotesSections.withoutVaults(bible))
            .filter { !$0.isVault && $0.name.lowercased().contains("thread") }
            .flatMap { NotesSections.lines($0.body) }
            .map { $0.replacing(#/^\s*(?:[-*•]|\d+[.)])\s+/#, with: "").replacingOccurrences(of: "**", with: "") }
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { words($0).count > 2 }
    }

    private static func clauses(_ text: String) -> [String] {
        text.split { ".!?,;:\n\r\"“”()—–".contains($0) }.map(String.init)
    }

    private static func words(_ text: String) -> [String] {
        text.lowercased().replacingOccurrences(of: "’", with: "'")
            .split { !($0.isLetter || $0 == "'") }
            .map { $0.trimmingCharacters(in: CharacterSet(charactersIn: "'")) }
            .filter { !$0.isEmpty }
    }

    /// "kit's" is "kit".
    private static func bare(_ word: String) -> String { word.hasSuffix("'s") ? String(word.dropLast(2)) : word }

    /// Near enough to match "lantern" with "lanterns" and "promised" with "promise".
    private static func stem(_ word: String) -> String { String(bare(word).prefix(5)) }

    private static func short(_ text: String) -> String {
        let w = text.split(separator: " ")
        return w.count > 10 ? w.prefix(10).joined(separator: " ") + "…" : text
    }

    private static let filler: Set<String> = Set("""
        a an the and or but of to in on at by for with from into onto over under up down out off as is are was were be been \
        it its it's this that that's these those you your yours you're you've you'll you'd he he's she she's they they're \
        them his her their him i i'm i've i'll i'd we we're us our me my not no so if then than there there's here has have \
        had do does don't did didn't will would can can't could couldn't one two all just still what what's who when where \
        which how like about again back before after while until
        """.split(separator: " ").map(String.init))
}
