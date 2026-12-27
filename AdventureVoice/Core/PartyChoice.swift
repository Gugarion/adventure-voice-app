import Foundation

/// How a player whose pick lost goes along with the party's choice. The vote decides what the party attempts;
/// it never makes a character want it, so the DM writes dissenters as reluctant, never converted.
enum Stance: String, Codable, CaseIterable, Identifiable {
    case along, grumbling, own
    var id: String { rawValue }
    var label: String {
        switch self {
        case .along: return "Go along"
        case .grumbling: return "Go along, grumbling"
        case .own: return "Do my own thing"
        }
    }
    var forDM: String {
        switch self {
        case .along: return "goes along"
        case .grumbling: return "goes along, grumbling"
        case .own: return "does their own thing instead (their Meanwhile move, or what fits their character)"
        }
    }
}

/// Something a player does in a Party choice round, from any phone, by tap or by voice.
enum ChoiceAction: Codable, Hashable {
    case vote(String)                       // an option's id, or PartyChoice.dmPicks
    case unvote                             // takes their vote back (tapping the option they voted for again)
    case add(String)                        // their one added option (replaces their earlier one)
    case withdraw                           // takes their added option back
    case react(option: String, emoji: String)
    case stance(Stance)
    case meanwhile(String)                  // empty clears it
    case writing(Bool)                      // they started (or stopped) writing an option
    case assist(help: Bool, text: String)   // Spotlight: one committed line helping or hindering (empty clears it)
    case claim                              // "This should be my call": it becomes their Spotlight
    case weighIn                            // "Let's all weigh in": a Spotlight becomes a table vote
}

/// A bystander's committed line during someone's Spotlight.
struct Assist: Codable, Hashable {
    var help: Bool
    var text: String
}

/// One option to vote on: the DM's A, B, C, or one a player added.
/// A long option shows as a short summary, with the whole text a tap away; the DM always gets the whole text.
struct ChoiceOption: Codable, Hashable, Identifiable {
    var id: String
    var letter: String
    var text: String
    var author: UUID? = nil
    var summary: String? = nil          // a short version of a long option, written by Claude

    /// Longer than this, an option is summed up for the row.
    static let summaryOver = 90

    var isLong: Bool { text.count > Self.summaryOver }
    var needsSummary: Bool { isLong && summary == nil }
    /// What the option row shows: the summary of a long option (until it's in, its opening words), else the text.
    var shown: String { isLong ? (summary ?? Self.opening(text)) : text }

    /// The first sentence, or the first words, of a long option, until its summary is in.
    static func opening(_ text: String) -> String {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if let end = t.firstIndex(where: { ".!?".contains($0) }), t.distance(from: t.startIndex, to: end) < summaryOver {
            return String(t[...end])
        }
        var out = ""
        for word in t.split(separator: " ") {
            if out.count + word.count + 1 > summaryOver - 1 { break }
            out += (out.isEmpty ? "" : " ") + word
        }
        return (out.isEmpty ? String(t.prefix(summaryOver - 1)) : out) + "…"
    }

    /// What Claude is asked, to sum a long option up.
    static func summaryPrompt(_ text: String) -> String {
        """
        A player in a tabletop role-playing game proposed this option for their party to vote on. Sum it up for \
        a button in at most 12 words, in the same voice (an action, like "Sneak in through the vents and cut the \
        power"). Keep names and the key action. Reply with only the summary.

        \(text)
        """
    }

    /// Claude's reply made into a summary: one line, no quotes or markdown, not longer than a row. Nil when
    /// there's nothing usable (the row keeps the opening words).
    static func cleanSummary(_ reply: String) -> String? {
        var s = reply.split(separator: "\n").first.map(String.init) ?? ""
        for junk in ["**", "__", "`"] { s = s.replacingOccurrences(of: junk, with: "") }
        s = s.trimmingCharacters(in: CharacterSet(charactersIn: "\"'\u{201C}\u{201D} ").union(.whitespaces))
        if s.lowercased().hasPrefix("summary:") { s = String(s.dropFirst(8)).trimmingCharacters(in: .whitespaces) }
        guard s.contains(where: \.isLetter) else { return nil }
        return s.count > summaryOver ? opening(s) : s
    }
}

/// A Party choice round: after a DM turn with shared options at a multiplayer table, everyone here votes (and
/// can change their vote), reacts, adds one option of their own, picks how they go along if outvoted, and
/// may give a private Meanwhile move. It closes when everyone has voted, when the host goes on without the
/// rest, or when the host's optional time limit runs out. Plain rules here, so they're under test.
/// In a Spotlight (`decider` set) the decision is that player's: everyone else's votes are leans (advice),
/// they can commit one Help or Hinder line, and it closes as soon as the spotlight player picks, or isn't here
/// to pick any more.
struct PartyChoice: Codable, Hashable {
    static let dmPicks = "dm"
    static let quickReactions = FaceExpression.allCases.map(\.emoji)     // each shows as the player's own drawn face at a table

    var turn: Int                           // the DM turn it answers (its entry id)
    var options: [ChoiceOption]
    var voters: [UUID]                      // the players here when it opened (players who leave stop counting)
    var votes: [String: String] = [:]       // player id -> option id (or dmPicks)
    var stances: [String: Stance] = [:]     // player id -> how they go along if outvoted
    var meanwhile: [String: String] = [:]   // player id -> their private move this round
    var reactions: [String: [String]] = [:] // option id -> one "<player id>|<emoji>" per tap
    var writing: [UUID] = []                // players writing an option right now
    var started = Date()
    var ends: Date? = nil                   // the host's time limit, if one is set
    var hidden = false                      // who voted shows, not what, nor anyone's emoji, until it closes
    var decider: UUID? = nil                // Spotlight: the player whose call it is
    var deciderLeft: Left? = nil            // that player's names, once they left the table (they're out of the party)
    var assists: [String: Assist] = [:]     // Spotlight: player id -> their Help or Hinder line

    /// How a player who left the table is named when their call closes.
    struct Left: Codable, Hashable {
        var name: String
        var label: String
    }

    /// Whose call it is, as the cards name them, also once they left the table.
    func callName(_ name: (UUID) -> String) -> String? { decider.map { deciderLeft?.name ?? name($0) } }

    /// Why a call goes on without its player, who hadn't chosen.
    enum Gone: CaseIterable {
        case away, left

        /// What everyone reads.
        func line(_ who: String) -> String {
            "\(who) \(self == .away ? "stepped away" : "left the table") before choosing."
        }
        /// What the DM does about it.
        func forDM(_ who: String) -> String {
            switch self {
            case .away: "If it can wait, hold it for \(who) (held_decisions); if not, \(who)'s autopilot wishes decide."
            case .left: "\(who)'s autopilot wishes decide."
            }
        }
    }

    static func start(turn: Int, options: [TurnOption], voters: [UUID], limitMinutes: Int?, hidden: Bool,
                      decider: UUID? = nil, now: Date = Date()) -> PartyChoice {
        var c = PartyChoice(turn: turn, options: options.map { ChoiceOption(id: $0.letter, letter: $0.letter, text: $0.text) },
                            voters: voters, started: now, hidden: hidden, decider: decider)
        if let m = limitMinutes, m > 0 { c.ends = now.addingTimeInterval(Double(m) * 60) }
        return c
    }

    /// Beside the typing dots: who is writing an option right now.
    /// Whether the DM's latest turn was already answered by a Party choice result (`messages` is the conversation,
    /// newest last). A round never opens again on it: the vote is over, even if no new DM turn followed.
    static func answered(since messages: [DMMessage]) -> Bool {
        for m in messages.reversed() {
            if m.role == .dm {
                if m.hasNarration { return false }
            } else if m.texts.contains(where: { $0.hasPrefix("[[party choice]]") }) {
                return true
            }
        }
        return false
    }

    /// What a new option does to the votes already cast. For now everyone votes again, so the new option gets a
    /// fair look (the player's rule, 2026-12). One switch, so it's easy to change: `.keep` leaves votes as they are.
    enum NewOptionVotes { case clearAll, keep }
    static let newOptionVotes = NewOptionVotes.clearAll

    /// The players writing a new option (not editing their own), each with the letter it will get, in order.
    /// Their ghost rows show where it will appear.
    func ghosts(except me: UUID?) -> [(player: UUID, letter: String)] {
        let new = writing.filter { $0 != me && added(by: $0) == nil }
        let first = UInt32(nextLetter().unicodeScalars.first?.value ?? 90)
        return new.enumerated().map { i, p in
            (p, UnicodeScalar(min(first + UInt32(i), 90)).map { String(Character($0)) } ?? "Z")
        }
    }

    /// Players rewriting the option they already added.
    func editing(except me: UUID?) -> Set<UUID> {
        Set(writing.filter { $0 != me && added(by: $0) != nil })
    }

    func option(_ id: String) -> ChoiceOption? { options.first { $0.id == id } }

    /// Puts in a long option's summary, if the option still says what was summed up. False otherwise.
    @discardableResult
    mutating func setSummary(_ summary: String, for id: String, of text: String) -> Bool {
        guard let i = options.firstIndex(where: { $0.id == id }), options[i].text == text, options[i].isLong else { return false }
        options[i].summary = summary
        return true
    }
    func added(by player: UUID) -> ChoiceOption? { options.first { $0.author == player } }

    /// Applies a player's action. Returns false when nothing changed (a repeat, or something not allowed).
    @discardableResult
    mutating func apply(_ action: ChoiceAction, by player: UUID) -> Bool {
        guard !action.isOverLimit else { return false }     // taken whole or not at all, never cut
        let key = player.uuidString
        switch action {
        case .vote(let id):
            guard id == Self.dmPicks || option(id) != nil, votes[key] != id else { return false }
            votes[key] = id
        case .unvote:
            guard votes[key] != nil else { return false }
            votes[key] = nil
        case .add(let raw):
            let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            writing.removeAll { $0 == player }
            guard !text.isEmpty else { return false }
            if let i = options.firstIndex(where: { $0.author == player }) {
                guard options[i].text != text else { return false }
                options[i].text = text
                options[i].summary = nil                         // summed up again
                let id = options[i].id
                votes = votes.filter { $0.value != id }          // editing resets only the votes on it
            } else {
                options.append(ChoiceOption(id: "p-" + key, letter: nextLetter(), text: text, author: player))
                if Self.newOptionVotes == .clearAll { votes = [:] }
            }
        case .withdraw:
            guard let mine = added(by: player) else { return false }
            options.removeAll { $0.id == mine.id }
            votes = votes.filter { $0.value != mine.id }
            reactions[mine.id] = nil
        case .react(let id, let emoji):
            let e = emoji.trimmingCharacters(in: .whitespaces)
            guard option(id) != nil, !e.isEmpty, e.count <= 2 else { return false }
            var list = reactions[id] ?? []
            guard list.filter({ $0.hasPrefix(key + "|") }).count < 10 else { return false }
            list.append(key + "|" + e)
            reactions[id] = list
        case .stance(let s):
            guard stances[key] != s else { return false }
            stances[key] = s
        case .meanwhile(let raw):
            let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            guard meanwhile[key] != (text.isEmpty ? nil : text) else { return false }
            meanwhile[key] = text.isEmpty ? nil : text
        case .writing(let on):
            guard on != writing.contains(player) else { return false }
            if on { writing.append(player) } else { writing.removeAll { $0 == player } }
        case .assist(let help, let raw):
            guard let d = decider, d != player else { return false }
            let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            let new = text.isEmpty ? nil : Assist(help: help, text: text)
            guard assists[key] != new else { return false }
            assists[key] = new
        case .claim:
            guard decider != player else { return false }
            decider = player
            assists[key] = nil
        case .weighIn:
            guard decider != nil else { return false }
            decider = nil
            assists = [:]
        }
        return true
    }

    /// The letter after the last one used: D after the DM's A, B, C.
    private func nextLetter() -> String {
        let used = options.compactMap { $0.letter.unicodeScalars.first?.value }
        let next = (used.max() ?? 64) + 1
        return UnicodeScalar(min(next, 90)).map { String(Character($0)) } ?? "Z"
    }

    /// Players who are still expected to vote: those here when it opened who are still here.
    func voting(here: Set<UUID>) -> [UUID] { voters.filter { here.contains($0) } }
    /// Who the round waits on: in a Spotlight, only its player; otherwise everyone who votes. Nobody is waited on
    /// while they aren't here.
    func waitingOn(here: Set<UUID>) -> [UUID] {
        if let d = decider { return votes[d.uuidString] == nil && here.contains(d) ? [d] : [] }
        return voting(here: here).filter { votes[$0.uuidString] == nil }
    }
    /// Everyone still here has voted, or the spotlight player has picked or isn't here to. Never while nobody is here.
    func isComplete(here: Set<UUID>) -> Bool {
        guard decider == nil ? !voting(here: here).isEmpty : !here.isEmpty else { return false }
        return waitingOn(here: here).isEmpty
    }
    func timeUp(now: Date = Date()) -> Bool { ends.map { $0 <= now } ?? false }

    /// Votes per option (and for letting the DM pick), most first, in option order on a tie.
    func voteCounts() -> [(id: String, voters: [UUID])] {
        let ids = options.map(\.id) + [Self.dmPicks]
        let counted = ids.map { id in (id: id, voters: votes.filter { $0.value == id }.compactMap { UUID(uuidString: $0.key) }) }
        return counted.filter { !$0.voters.isEmpty }.enumerated()
            .sorted { $0.element.voters.count != $1.element.voters.count ? $0.element.voters.count > $1.element.voters.count : $0.offset < $1.offset }
            .map(\.element)
    }

    /// The options with the most votes (more than one on a tie; empty with no votes).
    func leaders() -> [String] {
        let t = voteCounts()
        guard let top = t.first?.voters.count else { return [] }
        return t.filter { $0.voters.count == top }.map(\.id)
    }

    /// What the party does: the leading option. On a tie, the pick of the player whose turn it is (`current`) if
    /// they voted for one of the tied options; otherwise the pick of the quietest player who did (fewest turns),
    /// so nobody has to be asked again. Nil when nobody voted.
    func winner(turns: [UUID: Int], current: UUID? = nil) -> String? {
        if let d = decider, let pick = votes[d.uuidString] { return pick }
        let lead = leaders()
        guard lead.count > 1 else { return lead.first }
        return tieBreaker(turns: turns, current: current).flatMap { votes[$0.uuidString] } ?? lead.first
    }

    /// Whose pick settles a tie: the player whose turn it is if they backed a tied option, else the quietest
    /// backer of one (fewest turns). Nil without a tie.
    func tieBreaker(turns: [UUID: Int], current: UUID? = nil) -> UUID? {
        let lead = leaders()
        guard lead.count > 1 else { return nil }
        if let c = current, let pick = votes[c.uuidString], lead.contains(pick) { return c }
        let backers = lead.flatMap { id in votes.filter { $0.value == id }.compactMap { UUID(uuidString: $0.key) } }
        return backers.min { (turns[$0] ?? 0, $0.uuidString) < (turns[$1] ?? 0, $1.uuidString) }
    }

    /// Another option has more votes than this player's pick, so "if the party picks something else" matters.
    func isBehind(_ player: UUID) -> Bool {
        guard decider == nil, let mine = votes[player.uuidString], mine != Self.dmPicks, let lead = leaders().first else { return false }
        let counts = voteCounts()
        let mineCount = counts.first { $0.id == mine }?.voters.count ?? 0
        let leadCount = counts.first { $0.id == lead }?.voters.count ?? 0
        return leadCount > mineCount
    }

    /// Emoji on an option, most used first.
    func reactionCounts(_ id: String) -> [(emoji: String, count: Int)] {
        var counts: [String: Int] = [:]
        var order: [String] = []
        for r in reactions[id] ?? [] {
            let e = String(r.split(separator: "|", maxSplits: 1).last ?? "")
            if counts[e] == nil { order.append(e) }
            counts[e, default: 0] += 1
        }
        return order.map { (emoji: $0, count: counts[$0] ?? 0) }.sorted { $0.count > $1.count }
    }

    /// Who reacted to an option with what, each player's emoji once, in the order they came.
    func reactionsBy(_ id: String) -> [(player: String, emoji: String)] {
        var seen: Set<String> = []
        var out: [(player: String, emoji: String)] = []
        for r in reactions[id] ?? [] where seen.insert(r).inserted {
            let parts = r.split(separator: "|", maxSplits: 1).map(String.init)
            if parts.count == 2 { out.append((player: parts[0], emoji: parts[1])) }
        }
        return out
    }

    /// What one player may see: only their own Meanwhile move and, with hidden votes, who voted but not what, and
    /// only their own emoji (an emoji on an option says as much as a vote). Nil: what everyone may see.
    func visible(to player: UUID?) -> PartyChoice {
        var c = self
        let mine = player?.uuidString
        c.meanwhile = c.meanwhile.filter { $0.key == mine }
        c.assists = c.assists.filter { $0.key == mine }      // committed lines show when the DM plays them
        if hidden {
            c.votes = Dictionary(uniqueKeysWithValues: votes.map { ($0.key, $0.key == mine ? $0.value : "?") })
            c.reactions = reactions.compactMapValues { taps in
                let own = mine.map { id in taps.filter { $0.hasPrefix(id + "|") } } ?? []
                return own.isEmpty ? nil : own
            }
        }
        return c
    }

    /// The round's result for the DM: what the party attempts, how everyone who wanted something else goes
    /// along, every Meanwhile move to weave in, and the table's reactions as mood only. `gone`: the call's player
    /// isn't here to make it, so nobody's pick goes ahead.
    func message(name: (UUID) -> String, turns: [UUID: Int], current: UUID? = nil, gone: Gone? = nil) -> String {
        func label(_ id: String) -> String {
            guard let o = option(id) else { return "letting you pick" }
            return "\(o.letter)) \(o.text)" + (o.author.map { " (\(name($0))'s idea)" } ?? "")
        }
        var lines = ["[[party choice]] " + (decider.map { "It was \(name($0))'s call (Spotlight), with the table weighing in." } ?? "The table voted.")]
        let t = voteCounts()
        if let d = decider {
            if let gone {
                lines.append(gone.line(name(d)) + " " + gone.forDM(name(d)))
            } else if let pick = votes[d.uuidString] {
                lines.append(pick == Self.dmPicks ? "\(name(d)) lets you pick." : "\(name(d)) chose \(label(pick)).")
            } else if let w = winner(turns: turns, current: current) {
                lines.append("\(name(d)) didn't decide in time, so go with the table's leaning: \(label(w)).")
            } else {
                lines.append("\(name(d)) didn't decide in time: choose what fits \(name(d))'s character best.")
            }
            let leans = votes.compactMap { k, v -> String? in
                guard k != d.uuidString, let id = UUID(uuidString: k) else { return nil }
                return "\(name(id)): \(label(v))"
            }.sorted()
            if !leans.isEmpty { lines.append("Leans from the table (advice only): " + leans.joined(separator: "; ") + ".") }
            let lines2 = assists.compactMap { k, a -> String? in
                UUID(uuidString: k).map { "\(name($0)) \(a.help ? "helps" : "hinders"): \(a.text)" }
            }.sorted()
            if !lines2.isEmpty {
                lines.append("Help or hinder (each one committed; play every one out honestly, with real effect on how it goes): "
                             + lines2.joined(separator: "; ") + ".")
            }
        } else if t.isEmpty {
            lines.append("Nobody voted, so choose what fits the party best.")
        } else {
            lines.append("Votes: " + t.map { "\(label($0.id)): \($0.voters.map(name).joined(separator: ", "))" }.joined(separator: "; ") + ".")
            let lead = leaders()
            if let w = winner(turns: turns, current: current) {
                if w == Self.dmPicks {
                    lines.append("The party lets you pick what they do.")
                } else if lead.count > 1 {
                    lines.append("Tied between " + lead.map(label).joined(separator: " and ")
                                 + ". Blend them if they fit together; if not, the party attempts \(label(w)).")
                } else {
                    lines.append("The party attempts \(label(w)).")
                }
                let dissent = votes.compactMap { k, v -> String? in
                    guard v != w, v != Self.dmPicks, let id = UUID(uuidString: k) else { return nil }
                    return "\(name(id)) wanted \(label(v)) and \((stances[k] ?? .along).forDM)"
                }.sorted()
                if !dissent.isEmpty {
                    lines.append(dissent.joined(separator: "; ") + ". Write them as reluctant if they grumble, never converted.")
                }
            }
        }
        let moves = meanwhile.compactMap { k, v in UUID(uuidString: k).map { "\(name($0)): \(v)" } }.sorted()
        if !moves.isEmpty {
            lines.append("Meanwhile moves (each player's own, private until now; weave every one into the same scene with real consequences, and use a reaction beat if one affects another player's character): "
                         + moves.joined(separator: "; ") + ".")
        }
        let mood = options.compactMap { o -> String? in
            let r = reactionCounts(o.id)
            return r.isEmpty ? nil : "\(o.letter): " + r.map { "\($0.emoji)×\($0.count)" }.joined(separator: " ")
        }
        if !mood.isEmpty { lines.append("Table reactions (mood only, never a vote): " + mood.joined(separator: "; ") + ".") }
        return lines.joined(separator: "\n")
    }

    /// What a typed or spoken line means during a round: "I vote B", a letter or an option tapped ("B) Hide"),
    /// "let the DM pick", "meanwhile I pocket the key", "add an option: we bribe him". Anything else is the
    /// player's own added option ("say something else").
    static func interpret(_ text: String, options: [ChoiceOption]) -> ChoiceAction? {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { return nil }
        let lower = t.lowercased()
        let trim = CharacterSet(charactersIn: ",:;.- ").union(.whitespaces)
        func rest(after prefix: String) -> String { String(t.dropFirst(prefix.count)).trimmingCharacters(in: trim) }
        if lower.hasPrefix("meanwhile") { return .meanwhile(rest(after: "meanwhile")) }
        if lower.hasPrefix("help") && lower.dropFirst(4).first.map({ ":, ".contains($0) }) == true { return .assist(help: true, text: rest(after: "help")) }
        if lower.hasPrefix("hinder") { return .assist(help: false, text: rest(after: "hinder")) }
        if ["this should be my call", "my call"].contains(lower.trimmingCharacters(in: .punctuationCharacters)) { return .claim }
        if ["let's all weigh in", "let’s all weigh in", "lets all weigh in", "let us all weigh in"].contains(lower.trimmingCharacters(in: .punctuationCharacters)) { return .weighIn }
        for p in ["add an option", "add option", "new option"] where lower.hasPrefix(p) { return .add(rest(after: p)) }
        if ["let the dm pick", "let the dm choose", "dm's choice", "dm picks", "you pick", "you choose"].contains(where: lower.hasPrefix) {
            return .vote(dmPicks)
        }
        var pick = t
        for p in ["i vote for", "i vote", "vote for", "vote", "i pick", "i choose", "option"] where lower.hasPrefix(p + " ") {
            pick = rest(after: p)
            break
        }
        let turnOptions = options.map { TurnOption(letter: $0.letter, text: $0.text) }
        if let letter = TableLog.optionLetter(pick, options: turnOptions), let o = options.first(where: { $0.letter == letter }) {
            return .vote(o.id)
        }
        // "D) we bribe him" for a player-added option beyond C.
        if let first = pick.first, let o = options.first(where: { $0.letter == String(first).uppercased() }),
           pick.count == 1 || [")", ".", ":"].contains(pick.dropFirst().first.map { String($0) } ?? "") {
            return .vote(o.id)
        }
        if let o = options.first(where: { $0.text.lowercased() == pick.lowercased() }) { return .vote(o.id) }
        return .add(t)
    }
}

extension Party {
    /// Why this round's call goes on without its player: they hadn't chosen and aren't here. Nil for a vote, for a
    /// call that was made, and while its player is here.
    func gone(from c: PartyChoice) -> PartyChoice.Gone? {
        guard let d = c.decider, c.votes[d.uuidString] == nil else { return nil }
        guard let p = player(d) else { return .left }
        return p.present ? nil : .away
    }

    /// A player's name in a round that closes, also of a call's player who left the table.
    func name(of id: UUID, in c: PartyChoice) -> String {
        player(id)?.name ?? (id == c.decider ? c.deciderLeft?.name : nil) ?? "A player"
    }
    /// The same with their character, for the DM.
    func label(of id: UUID, in c: PartyChoice) -> String {
        player(id)?.label ?? (id == c.decider ? c.deciderLeft?.label : nil) ?? "A player"
    }
}
