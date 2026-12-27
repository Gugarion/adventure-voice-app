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
        var options: [String] = [] // the shared ones: in a fight everybody's own options are always much alike
        var cast: Set<String> = [] // the keys of who speaks in it or is in its picture

        init(body: String, spoken: Int = 0, options: [String] = [], cast: Set<String> = []) {
            self.body = body
            self.spoken = spoken
            self.options = options
            self.cast = cast
        }

        /// Nil for a reply that isn't part of the story: a recap or a rule answer, in [brackets] and with no scene line.
        init?(_ text: String, _ turn: ParsedTurn) {
            let start = text.drop { $0.isWhitespace }
            if turn.scene == nil, start.hasPrefix("["), !start.hasPrefix("[[") { return nil }
            self.init(body: turn.body, spoken: turn.speech.reduce(0) { $0 + $1.length }, options: turn.options.map(\.text),
                      cast: Set((turn.scene?.cast ?? []) + turn.speech.map(\.key)))
        }
    }

    /// A player's character: the name the story uses, and the key the DM shows and voices them by, once there is one.
    struct Player: Equatable {
        var name: String
        var key = ""
    }

    /// - Parameters:
    ///   - turns: the chapter's story turns, oldest first, without the setup.
    ///   - said: what the players said lately, so a thread they brought up counts as touched, and a phrase of theirs is theirs.
    ///   - threads: the open threads in the story's notes (`threads(in:)`), read only on the turns that may name one.
    ///   - players: the characters of the players who are here. One player is always in the scene, so they don't count.
    ///   - names: the names the story uses. Repeating a name is no tic.
    static func note(turns: [Turn], said: [String] = [], threads: @autoclosure () -> [String] = [], players: [Player] = [],
                     names: [String] = []) -> String? {
        let nameWords = Set((names + players.map(\.name)).flatMap(words).map(bare))
        let lately = turns.suffix(8).map(\.body)
        // The filler words are English: in another language, words like "the" would pass for habits.
        let english = isEnglish(lately)
        let lines = [
            unseen(players, in: turns),
            forgotten(threads, turns: turns, said: said, players: players),
            english ? stockPhrases(lately, said: said, names: nameWords) : nil,
            english ? sameChoice(turns, names: nameWords) : nil,
            sameOpening(turns),
            allTalk(turns)
        ].compactMap { $0 }
        guard !lines.isEmpty else { return nil }
        return ([noteTag + " Counted by the app over the last turns. Use what fits this moment, leave the rest:"]
                + lines.map { "- " + $0 }).joined(separator: "\n")
    }

    // MARK: What it counts

    private static func unseen(_ players: [Player], in turns: [Turn]) -> String? {
        let span = 4
        guard players.count > 1, turns.count >= span else { return nil }
        let last = turns.suffix(span)
        let shown = Set(last.flatMap(\.cast)), named = Set(last.flatMap { words($0.body).map(bare) })
        let missing = players.filter { player in
            let parts = words(player.name).filter { $0.count > 1 && !filler.contains($0) }
            return !shown.contains(player.key) && !parts.isEmpty && named.isDisjoint(with: parts)
        }
        guard !missing.isEmpty else { return nil }
        return "Not in the last \(span) turns: \(missing.map(\.name).joined(separator: ", ")). Give them a part when the scene allows."
    }

    /// Only every fourth turn: a thread is worth a reminder, not a push at every step.
    private static func forgotten(_ threads: () -> [String], turns: [Turn], said: [String], players: [Player]) -> String? {
        let span = 8
        guard turns.count >= span, turns.count.isMultiple(of: 4) else { return nil }
        let own = Set(players.map(\.name).flatMap(words))
        let lately = (turns.suffix(span).map(\.body) + said).map { Set(words($0).map(stem)) }
        let left = threads().filter { thread in
            let marks = Set(words(thread).filter { $0.count > 3 && !filler.contains($0) && !own.contains(bare($0)) }.map(stem))
            guard !marks.isEmpty else { return false }
            return !lately.contains { $0.intersection(marks).count >= min(2, marks.count) }
        }
        guard !left.isEmpty else { return nil }
        let from = (turns.count / 4) % left.count          // each reminder starts one further on
        let shown = (left[from...] + left[..<from]).prefix(2).map { "\"" + short($0) + "\"" }.joined(separator: ", ")
        return "Open threads untouched for \(span) turns: \(shown). Pick one up when the scene allows."
    }

    private static func stockPhrases(_ bodies: [String], said: [String], names: Set<String>) -> String? {
        let theirs = said.map { " " + words($0).joined(separator: " ") + " " }
        let found = phrases(bodies, names: names).filter { phrase in !theirs.contains { $0.contains(" \(phrase) ") } }
        guard !found.isEmpty else { return nil }
        return "Used again and again: " + found.map { "\"\($0)\"" }.joined(separator: ", ") + ". Find other words."
    }

    private static func sameChoice(_ turns: [Turn], names: Set<String>) -> String? {
        // The DM repeats its options after a rule answer: the same ones again are the same set.
        var sets: [Set<String>] = [], before: [String] = []
        for turn in turns.reversed() where !turn.options.isEmpty && turn.options != before {
            sets.append(Set(turn.options.compactMap { words($0).first }))
            before = turn.options
            if sets.count == 3 { break }
        }
        guard sets.count == 3 else { return nil }
        let shared = sets.dropFirst().reduce(sets[0]) { $0.intersection($1) }.subtracting(filler).subtracting(names)
        guard !shared.isEmpty else { return nil }
        let verbs = shared.sorted().map { "\"\($0)\"" }.joined(separator: " and ")
        return "Each of the last 3 sets of choices had one that starts with \(verbs). Offer other ways to act."
    }

    private static func sameOpening(_ turns: [Turn]) -> String? {
        func open(_ turn: Turn) -> String { bare(words(String(turn.body.prefix(60))).first ?? "") }
        guard let last = turns.last.map(open), !last.isEmpty else { return nil }
        let run = turns.reversed().prefix { open($0) == last }.count
        return run >= 3 ? "The last \(run) turns all opened with \"\(last)\". Open another way." : nil
    }

    private static func allTalk(_ turns: [Turn]) -> String? {
        let last = turns.suffix(4)
        guard last.count == 4 else { return nil }
        let talk = last.map { Double($0.spoken) / Double(max(1, $0.body.count)) }
        guard talk.allSatisfy({ $0 >= 0.3 }) else { return nil }
        return "The last 4 turns were heavy on talk. Unless the players are holding on to it, let something happen."
    }

    // MARK: Reading the text

    /// Phrases of three to five words that came back in three or more of these turns, the most telling first. Shorter
    /// ones are nearly always things in the scene ("fire door"), which have every right to come back.
    static func phrases(_ bodies: [String], names: Set<String> = []) -> [String] {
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

    private static func isEnglish(_ bodies: [String]) -> Bool {
        let all = bodies.flatMap(words)
        return !all.isEmpty && Double(all.filter(filler.contains).count) / Double(all.count) > 0.25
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

    /// The open threads as the story's notes list them, one a line, without the ones marked resolved. Nothing out of
    /// the Vault.
    static func threads(in bible: String) -> [String] {
        NotesSections.split(NotesSections.withoutVaults(bible))
            .filter { !$0.isVault && ($0.name.lowercased().contains("open thread") || $0.name.lowercased() == "threads") }
            .flatMap { NotesSections.lines($0.body) }
            .map { $0.replacing(#/^\s*(?:[-*•]|\d+[.)])\s+/#, with: "").replacingOccurrences(of: "**", with: "") }
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { line in
                let w = words(line)
                return w.count > 2 && !line.hasPrefix("#") && !line.hasSuffix(":") && !w.contains("resolved")
            }
    }

    private static func clauses(_ text: String) -> [String] {
        text.split { ".!?,;:\n\r\"“”()—–".contains($0) }.map(String.init)
    }

    private static let quote = CharacterSet(charactersIn: "'")

    private static func words(_ text: String) -> [String] {
        text.lowercased().replacingOccurrences(of: "’", with: "'")
            .split { !($0.isLetter || $0 == "'") }
            .map { $0.trimmingCharacters(in: quote) }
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
