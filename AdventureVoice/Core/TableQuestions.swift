import Foundation

/// A question to named players as the storyteller wrote it, with everything that belongs to it:
/// `[[ask: ben | private | otherwise: you say nothing]] Do you tell her?` and its own A) B) C) lines.
struct AskLine: Hashable {
    /// Lowercased keys, as written.
    var players: [String] = []
    /// Empty when the line held no question.
    var text = ""
    var answers: [TurnOption] = []
    /// What happens when the player doesn't answer. Without it the question waits for them.
    var otherwise: String?
    var isPrivate = false

    init(players: [String], text: String, answers: [TurnOption] = [], otherwise: String? = nil, isPrivate: Bool = false) {
        self.players = players
        self.text = text
        self.answers = answers
        self.otherwise = otherwise
        self.isPrivate = isPrivate
    }

    /// - Parameter block: the question's block from the word "ask" on.
    init(reading block: String) {
        let header: Substring, tail: Substring
        let lines = block.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline)
        let answersFrom = lines.dropFirst().first { OptionLine.match(String($0)) != nil }?.startIndex ?? block.endIndex
        if let close = block[..<answersFrom].firstIndex(of: "]") {      // one in an answer closes nothing
            header = block[..<close]
            tail = block[close...].drop { $0 == "]" }
        } else {                                                // brackets never closed: they end with their line
            header = block.prefix { !$0.isNewline }
            tail = block[header.endIndex...]
        }
        let parts = Self.parts(String(header), after: "ask")
        players = Self.keys(parts.first ?? "")
        for part in parts.dropFirst() where !part.isEmpty {
            if let words = Self.value(of: part, "otherwise") {
                let said = Self.withoutPrivate(words, at: ",(")
                if said.isPrivate { isPrivate = true }
                let plain = Self.plain(said.left.hasSuffix(".") ? String(said.left.dropLast()) : said.left)
                otherwise = plain.isEmpty ? nil : plain
            } else {
                isPrivate = true                                // "private", or a word nobody knows: rather too private
            }
        }
        if players.contains(where: { Self.saysPrivate($0) }) {      // "ben, private" and "ben privately"
            isPrivate = true
            players = Self.keys(players.map { Self.withoutPrivate($0, at: " (:").left }.joined(separator: ","))
        }
        var asked: [String] = [], inAnswer = false
        for (i, part) in tail.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline).enumerated() {
            let line = String(part), plain = Self.plain(line)
            if i > 0, let answer = OptionLine.match(line) {
                inAnswer = !answers.contains { $0.letter == answer.letter }
                if inAnswer { answers.append(TurnOption(letter: answer.letter, text: answer.text)) }
            } else if answers.isEmpty {
                asked.append(plain)
            } else if plain.isEmpty || OptionLine.isPastC(line) {
                inAnswer = false
            } else if inAnswer {                                // the answer runs over its line
                answers[answers.count - 1].text += " " + plain
            }
        }
        let words = asked.filter { !$0.isEmpty }.joined(separator: " ")
        text = words.contains { $0.isLetter || $0.isNumber } ? words : ""
    }

    // MARK: Reading what's inside the brackets (the moment line's too)

    static let privateWords = ["private", "privately", "secret", "secretly"]

    private static func words(_ s: some StringProtocol) -> [String] { s.lowercased().split { !$0.isLetter }.map(String.init) }

    /// Whether the word is in there anywhere. Someone called "Private Jones" gets every question in private: rather
    /// that than one read out to the table.
    private static func saysPrivate(_ s: String) -> Bool { words(s).contains { privateWords.contains($0) } }

    /// "private" or "private only", with nothing else to it.
    static func isJustPrivate(_ words: [String]) -> Bool {
        words.contains { privateWords.contains($0) } && words.allSatisfy { privateWords.contains($0) || $0 == "only" }
    }

    /// "ben privately", "tess (private)", "private only", "privately: ben" and "you say nothing, private" without the
    /// word, which stands at either end, past one of the `marks`. In "private jones" it's a name.
    private static func withoutPrivate(_ s: String, at marks: String) -> (left: String, isPrivate: Bool) {
        func isJustThat(_ part: some StringProtocol) -> Bool { isJustPrivate(words(part)) }
        if marks.contains(" "), isJustThat(s) { return ("", true) }
        if marks.contains(":"), let colon = s.firstIndex(of: ":"), isJustThat(s[..<colon]) {
            return (String(s[s.index(after: colon)...]), true)
        }
        if let mark = s.indices.first(where: { marks.contains(s[$0]) && isJustThat(s[$0...]) }) {
            return (String(s[..<mark]), true)
        }
        return (s, false)
    }

    /// "ask: ben | private" as ["ben", "private"].
    static func parts(_ header: String, after word: String) -> [String] {
        var parts = header.components(separatedBy: "|").map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
        let rest = parts[0].dropFirst(word.count).drop { $0.isLetter }       // "asks: ben"
        parts[0] = String(rest.drop { $0 == ":" || $0.isWhitespace })
        return parts
    }

    /// The value of "otherwise: you say nothing" for "otherwise"; nil when the part is something else.
    static func value(of part: String, _ word: String) -> String? {
        guard part.lowercased().hasPrefix(word) else { return nil }
        let rest = part.dropFirst(word.count)
        guard rest.first?.isLetter != true else { return nil }
        return String(rest.drop { ":,=–—-".contains($0) || $0.isWhitespace })
    }

    static func key(_ s: String) -> String {
        s.trimmingCharacters(in: CharacterSet(charactersIn: "{}*_\"'`").union(.whitespacesAndNewlines)).lowercased()
    }

    /// "Ben, {tess}" as ["ben", "tess"], each once.
    static func keys(_ list: String) -> [String] {
        list.components(separatedBy: ",").map(key).reduce(into: []) { if !$1.isEmpty, !$0.contains($1) { $0.append($1) } }
    }

    private static func plain(_ line: String) -> String { OptionLine.clean(StoryText.stripTags(line)) }
}

/// What a player replied to a question.
enum QuestionReply: Codable, Hashable {
    case picked(String)         // the answer's letter
    case words(String)
    case otherwise              // tapped what happens without an answer
    case later                  // a big one stays with them; the story goes on
}

/// A question that was put to one or more players. It holds up only the next move of who was asked.
struct AskedQuestion: Codable, Identifiable, Hashable {
    var id = UUID()
    var chapter: Int
    var turn: Int
    /// Empty only when one person plays without a player of their own.
    var asked: [UUID]
    var text: String
    var answers: [TurnOption] = []
    var otherwise: String?
    var isPrivate = false
    var replies: [String: QuestionReply] = [:]      // by player id
    /// Sent to the storyteller, with or without a reply.
    var closed = false

    func reply(of player: UUID?) -> QuestionReply? { replies[Self.key(player)] }

    static func key(_ player: UUID?) -> String { player?.uuidString ?? "" }

    /// Everyone it was put to, the only player too when they have no name at the table.
    var answerers: [UUID?] { asked.isEmpty ? [nil] : asked.map { $0 } }
}

enum QuestionRules {
    struct Reading: Hashable {
        var questions: [AskedQuestion] = []
        /// What was dropped and why, for the storyteller only.
        var notes: [String] = []
    }

    static let noText = "A question was dropped: it had no text."
    static let noPlayer = "A question was dropped: it named no player."

    /// The questions a turn puts to players who are here: one each at most. Alone, any question is the player's.
    static func questions(for turn: ParsedTurn, party: Party, chapter: Int, turn number: Int) -> Reading {
        var reading = Reading()
        var taken = Set<UUID>()
        for line in turn.questions {
            guard !line.text.isEmpty else { reading.notes.append(noText); continue }
            func ask(_ asked: [UUID], isPrivate: Bool) {
                reading.questions.append(AskedQuestion(chapter: chapter, turn: number, asked: asked, text: line.text, answers: line.answers,
                                                       otherwise: line.otherwise, isPrivate: isPrivate))
            }
            guard party.isMultiplayer else {
                if reading.questions.isEmpty { ask(party.players.prefix(1).map(\.id), isPrivate: false) }
                continue
            }
            guard !line.players.isEmpty else { reading.notes.append(noPlayer); continue }
            var asked: [UUID] = []
            for key in line.players {
                guard let p = party.players.first(where: { $0.optionKeys.contains(key) }) else {
                    reading.notes.append("Your question to '\(key)' was dropped: nobody plays that character.")
                    continue
                }
                if asked.contains(p.id) { continue }            // named twice
                if p.ownTime || !p.present {
                    let why = p.ownTime ? "plays on their own time" : "is away"
                    reading.notes.append("Your question to \(p.label) was dropped: \(p.name) \(why). Their autopilot decides.")
                } else if taken.contains(p.id) {
                    reading.notes.append("One question per player per turn: the second to \(p.label) was dropped.")
                } else {
                    asked.append(p.id)
                }
            }
            taken.formUnion(asked)
            if !asked.isEmpty { ask(asked, isPrivate: line.isPrivate) }
        }
        return reading
    }

    // MARK: Who sees and answers it

    /// The question as a player's phone may have it; nil when they may not know it was asked. Of a private question
    /// put to two, each sees only their own part.
    static func visible(_ q: AskedQuestion, to reader: UUID?) -> AskedQuestion? {
        guard q.isPrivate else { return q }
        guard let reader, q.asked.contains(reader) else { return nil }
        var own = q
        own.asked = [reader]
        own.replies = q.replies.filter { $0.key == AskedQuestion.key(reader) }
        return own
    }

    /// The question a player still has to answer before their next move.
    static func waiting(for player: UUID?, in questions: [AskedQuestion]) -> AskedQuestion? {
        questions.first { !$0.closed && $0.answerers.contains(player) && $0.reply(of: player) == nil }
    }

    /// What typed or spoken words answer. A letter alone is always meant for the question, never for the table's
    /// options: nil when the question has no such answer.
    static func reply(_ typed: String, to q: AskedQuestion) -> QuestionReply? {
        let words = typed.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !words.isEmpty else { return nil }
        let letter = words.trimmingCharacters(in: CharacterSet(charactersIn: " \n().:")).uppercased()
        if letter.count == 1, let c = letter.first, c.isASCII, c.isLetter {
            return q.answers.contains { $0.letter == letter } ? .picked(letter) : nil
        }
        if let answer = q.answers.first(where: { words == line($0) }) { return .picked(answer.letter) }
        return .words(words)
    }

    // MARK: What the storyteller reads

    /// How a question ended, as one line of the next message.
    /// - Parameters:
    ///   - name: the player's name, passed in since they may have left the table.
    ///   - steppedAway: they went before answering.
    ///   - inNewChapter: the storyteller no longer has the turn that asked it.
    static func answersLine(_ q: AskedQuestion, of player: UUID?, name: String, steppedAway: Bool = false, inNewChapter: Bool = false,
                            solo: Bool = false) -> String {
        let mark = q.isPrivate ? privateMark : ""
        let question = "\(name) was asked \"\(q.text)\""
        if let answer = told(q.reply(of: player), to: q, quoted: true) {
            return mark + (inNewChapter ? question : name) + ": " + answer
        }
        let ending: String
        if let otherwise = q.otherwise {
            ending = (steppedAway ? "\(name) stepped away without answering" : "\(name) gave no answer") + ", so: " + sentence(otherwise)
        } else {
            ending = "\(name) hasn't decided; it waits for \(name)\(solo ? "" : " (decisions waiting)"). Ask again in a later scene, not this one."
        }
        return mark + (inNewChapter ? question + ". " : "") + ending
    }

    // MARK: What the players read

    /// How a closed question shows in the story. Nothing at all for anyone who may not know of it, nor on a phone
    /// that's passed around.
    static func resultLines(for q: AskedQuestion, reader: UUID?, solo: Bool = false, name: (UUID) -> String) -> [String] {
        guard q.closed, let shown = solo ? q : visible(q, to: reader) else { return [] }
        return shown.answerers.map { (player: UUID?) -> String in
            let answer = told(shown.reply(of: player), to: shown, quoted: false)
            guard !solo, let player, player != reader else {
                if let answer { return "You answered: " + answer }
                guard let otherwise = shown.otherwise else { return "This one still waits for you." }
                return "The story went on. So: " + sentence(otherwise)
            }
            let who = name(player)
            if let answer { return "\(who) was asked: \(sentence(shown.text)) Answer: \(answer)" }
            guard let otherwise = shown.otherwise else { return "It waits for \(who)." }
            return "\(who) gave no answer, so: " + sentence(otherwise)
        }
    }

    // MARK: Decisions that wait

    private static let privateMark = "(private) "

    /// How a big question nobody answered yet waits with its player ("decisions waiting").
    static func heldDecision(_ q: AskedQuestion) -> String { (q.isPrivate ? privateMark : "") + q.text }

    /// How a waiting decision shows on a screen others can see.
    static func heldShown(_ decision: String) -> String {
        decision.hasPrefix(privateMark) ? "A private question" : decision
    }

    /// The answer itself; nil without one, and for "later".
    private static func told(_ reply: QuestionReply?, to q: AskedQuestion, quoted: Bool) -> String? {
        switch reply {
        case .picked(let letter): return q.answers.first { $0.letter == letter }.map { sentence(line($0)) } ?? letter
        case .words(let words): return quoted ? "\"\(words)\"" : words
        case .otherwise: return q.otherwise.map(sentence)
        case .later, nil: return nil
        }
    }

    private static func line(_ answer: TurnOption) -> String { "\(answer.letter)) \(answer.text)" }

    private static func sentence(_ s: String) -> String {
        guard let last = s.last(where: { !"\"”’')".contains($0) }) else { return s }
        return ".!?…".contains(last) ? s : s + "."
    }
}
