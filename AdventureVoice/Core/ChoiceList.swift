import Foundation

/// Which lines of a turn are its choices. They are shown as buttons, so they may not stand in the story text as well,
/// however the storyteller wrote them: the list twice (once more after a note or a tool call), numbered, in small
/// letters, with bullets, or one choice too few or too many. A list that belongs to the story (a letter, a riddle, a
/// menu) stays where it is. One rule for the parser (TurnParser) and for replacing the choices (ApplyNow).
enum ChoiceList {
    enum Line {
        case told(String)
        /// A note to the host stood here (TurnAsides); it isn't told.
        case note
    }

    struct Reading {
        /// The lines that are the buttons, in order.
        var chosen: [Int] = []
        /// Lines that only say the choices once more, or, while the turn is still being written, a list not finished yet.
        var repeated: Set<Int> = []
        /// Nothing is told after the buttons, apart from notes and a short "What do you do?".
        var closing = false
    }

    enum Style { case capital, small, number, bullet }

    struct Mark {
        var style: Style
        /// Its place in the list, from 1; 0 for a bullet, which doesn't say.
        var place: Int
        var text: String
    }

    static let most = 6

    /// The mark a line of a list starts with; nil for any other line.
    static func mark(_ line: String) -> Mark? {
        if let m = OptionLine.match(line) { return Mark(style: .capital, place: place(of: m.letter), text: m.text) }
        let t = StoryText.stripTags(line).trimmingCharacters(in: .whitespaces)
        if let m = t.firstMatch(of: #/^(?:[-•]\s+|\*\s+)?\**\s*(?:[Oo]ption\s+)?\(?([D-H]|[a-h]|[1-9])[).:]\**\s+(\S.*)$/#) {
            let sign = String(m.1), text = OptionLine.clean(String(m.2))
            guard text.contains(where: { $0.isLetter }) else { return nil }
            if let n = Int(sign) { return Mark(style: .number, place: n, text: text) }
            return Mark(style: sign == sign.uppercased() ? .capital : .small, place: place(of: sign), text: text)
        }
        if let m = t.firstMatch(of: #/^[-•*]\s+(\S.*)$/#) {
            let text = OptionLine.clean(String(m.1))
            return text.contains(where: { $0.isLetter }) ? Mark(style: .bullet, place: 0, text: text) : nil
        }
        return nil
    }

    /// Whether a line still being written may turn out to start with such a mark.
    static func mayBeMark(_ partial: String) -> Bool {
        let t = StoryText.stripTags(partial).trimmingCharacters(in: .whitespaces)
        if t.isEmpty { return false }
        if mark(t) != nil { return true }
        var rest = Substring(t).drop { "-•*( ".contains($0) }
        for word in ["Option ", "option "] where rest.hasPrefix(word) || (rest.count > 1 && word.hasPrefix(rest)) {
            rest = rest.hasPrefix(word) ? rest.dropFirst(word.count) : ""
        }
        guard let first = rest.first else { return true }
        guard ("A"..."H").contains(first) || ("a"..."h").contains(first) || ("1"..."9").contains(first) else { return false }
        let after = rest.dropFirst()
        guard let sign = after.first else { return true }
        return ").:".contains(sign) && after.dropFirst().allSatisfy { "* ".contains($0) }
    }

    /// What's read aloud for a choice after C: "D. Wait for dawn".
    static func spoken(_ line: String) -> String? {
        mark(line).flatMap { $0.style == .capital ? "\(letter($0.place - 1)). \($0.text)" : nil }
    }

    static func letter(_ index: Int) -> String { String(Character(UnicodeScalar(UInt8(65 + index)))) }

    private static func place(of letter: String) -> Int {
        Int(letter.uppercased().unicodeScalars.first?.value ?? 64) - 64
    }

    /// - Parameters:
    ///   - separate: the turn gives its choices in another way (each player's own, a check-in, a question), so only a
    ///     clean A) B) C) is the table's.
    ///   - whole: false while the turn is still being written.
    static func read(_ lines: [Line], separate: Bool, whole: Bool = true) -> Reading {
        let runs = runs(in: lines)
        var out = Reading()
        out.chosen = lastCleanSet(in: lines)
        if let last = out.chosen.last, let run = runs.first(where: { $0.contains(last) }) {     // "D) Lie" belongs to it
            out.chosen += run.drop { $0 <= last }.prefix(most - 3)
        }
        if whole, !separate, out.chosen.isEmpty, let run = runs.last, (2...most).contains(run.count),
           endsTheTurn(after: run[run.count - 1], in: lines), isOffered(run, in: lines) {
            out.chosen = run
        }
        guard let first = out.chosen.first, let last = out.chosen.last else {
            if !whole { out.repeated.formUnion(unfinished(runs, in: lines)) }
            return out
        }
        out.closing = endsTheTurn(after: last, in: lines) && isOffered(out.chosen, in: lines)
        let choices = out.chosen.compactMap { text(of: lines[$0]) }
        for run in runs where Set(run).isDisjoint(with: out.chosen) {
            let texts = run.compactMap { text(of: lines[$0]) }
            if isSame(texts, choices) || (run[run.count - 1] < first && isBeforeNote(run, first, lines, texts, choices)) {
                out.repeated.formUnion(run)
            }
        }
        if !whole { out.repeated.formUnion(unfinished(runs, in: lines).filter { $0 > last }) }
        return out
    }

    /// Two parts of one turn, split by a tool call. The first part's closing choices go when the second part gives the
    /// choices: the story went on, or the storyteller only said them again.
    static func joined(_ earlier: String, _ later: String) -> String {
        guard !TurnParser.parse(later).options.isEmpty else { return earlier + "\n" + later }
        let kept = ApplyNow.withoutClosingChoices(earlier)
        guard kept != earlier else { return earlier + "\n" + later }
        let told = kept.trimmingCharacters(in: .whitespacesAndNewlines)
        return told.isEmpty ? later : told + "\n\n" + later
    }

    /// Whether two choices say the same, give or take a few words.
    static func isSameChoice(_ a: String, _ b: String) -> Bool {
        let x = words(a), y = words(b)
        guard !x.isEmpty, !y.isEmpty else { return a.lowercased() == b.lowercased() }
        let alike = Double(x.intersection(y).count) / Double(x.union(y).count)
        return alike >= 0.8 || (min(x.count, y.count) >= 3 && alike >= 0.5)
    }

    /// Whether two choices share a word that says something: the same choice worded anew, when the list is given again.
    static func isReworded(_ a: String, _ b: String) -> Bool {
        words(a).intersection(words(b)).contains { $0.count > 3 && !joiningWords.contains($0) }
    }

    /// Longer words that say nothing of what a choice is about.
    private static let joiningWords: Set<String> = [
        "about", "above", "across", "after", "again", "against", "ahead", "along", "another", "around", "away", "back", "before",
        "behind", "below", "beside", "between", "both", "closer", "down", "each", "everyone", "first", "from", "have", "head", "here", "hers",
        "inside", "into", "just", "keep", "leave", "let's", "like", "look", "make", "more", "near", "next", "once", "only", "onto", "other",
        "others", "outside", "over", "past", "quickly", "quietly", "right", "round", "some", "something", "still", "straight", "take", "that",
        "their", "them", "then", "there", "these", "they", "this", "those", "through", "together", "toward", "towards", "under", "until",
        "what", "when", "where", "while", "whoever", "without", "yours", "yourself",
    ]

    // MARK: Parts

    private static let smallWords: Set<String> = ["a", "an", "the", "to", "and", "of", "your", "you", "with", "for", "in", "on", "at"]

    private static func words(_ s: String) -> Set<String> {
        Set(s.lowercased().split { !$0.isLetter && !$0.isNumber }.map(String.init)).subtracting(smallWords)
    }

    private static func told(_ line: Line) -> String? {
        guard case .told(let s) = line else { return nil }
        let t = StoryText.stripTags(s).trimmingCharacters(in: .whitespaces)
        return t.isEmpty ? nil : t
    }

    private static func text(of line: Line) -> String? { told(line).flatMap(mark)?.text }

    /// The last clean A, B, C among the lettered lines. The storyteller sometimes describes its ideas as a lettered
    /// list and then sums them up as short A) B) C) lines: the long ones stay in the text, the short ones are buttons.
    private static func lastCleanSet(in lines: [Line]) -> [Int] {
        let lettered = lines.indices.compactMap { i in told(lines[i]).flatMap(OptionLine.match).map { (index: i, letter: $0.letter) } }
        guard lettered.count >= 3 else { return [] }
        for start in stride(from: lettered.count - 3, through: 0, by: -1)
        where lettered[start..<start + 3].map(\.letter) == ["A", "B", "C"] {
            return lettered[start..<start + 3].map(\.index)
        }
        return []
    }

    /// Lists: lines marked 1, 2, 3 or a, b, c in a row, or bullets, with at most blank lines between them.
    private static func runs(in lines: [Line]) -> [[Int]] {
        var out: [[Int]] = [], run: [Int] = [], last: Mark?
        func close() {
            if !run.isEmpty { out.append(run) }
            run = []
            last = nil
        }
        for (i, line) in lines.enumerated() {
            guard let words = told(line) else {
                if case .note = line { close() }
                continue
            }
            guard let m = mark(words) else { close(); continue }
            if let last, last.style == m.style, m.style == .bullet || m.place == last.place + 1 {
                run.append(i)
            } else {
                close()
                guard m.place <= 1 else { continue }
                run = [i]
            }
            last = m
        }
        close()
        return out
    }

    /// What is being written at the end of the text, while it's a list that may be the choices or a mark that may
    /// start one. It isn't shown until it's clear what it is.
    private static func unfinished(_ runs: [[Int]], in lines: [Line]) -> [Int] {
        guard var end = lines.indices.last else { return [] }
        var out: [Int] = []
        if let last = told(lines[end]), mark(last) == nil, mayBeMark(last) {
            out = [end]
            end -= 1
        }
        guard let run = runs.last, let last = run.last, last <= end, lines[(last + 1)..<(end + 1)].allSatisfy({ told($0) == nil }),
              let style = style(of: run, in: lines), !isInTheStory(run, in: lines), style == .capital || asks(lead(of: run, in: lines))
        else { return out }
        return run + out
    }

    private static func endsTheTurn(after last: Int, in lines: [Line]) -> Bool {
        let after = lines.indices.dropFirst(last + 1)
        let aside = bracketed(lines)
        let rest = after.filter { !aside.contains($0) }.compactMap { told(lines[$0]) }
        return rest.isEmpty || (rest.count == 1 && rest[0].hasSuffix("?") && rest[0].count <= 80)
    }

    private static func style(of run: [Int], in lines: [Line]) -> Style? {
        run.first.flatMap { told(lines[$0]) }.flatMap(mark)?.style
    }

    /// The line before a list.
    private static func lead(of run: [Int], in lines: [Line]) -> String {
        lines[..<run[0]].reversed().lazy.compactMap { told($0) }.first ?? ""
    }

    /// Whether the sentence right before a list puts it to the players: "What do you do?", "Pick one.", "You can:".
    private static func asks(_ lead: String) -> Bool {
        let t = lead.trimmingCharacters(in: CharacterSet(charactersIn: "*_ "))
        guard let end = t.last else { return false }
        if end == "?" { return true }
        let sentence = t.dropLast().split(whereSeparator: { ".!?".contains($0) }).last.map(String.init) ?? ""
        let words = Set(sentence.lowercased().split { !$0.isLetter }.map(String.init))
        if sentence.count <= 60, !words.isDisjoint(with: ["choose", "choice", "choices", "option", "options", "pick"]) { return true }
        return end == ":" && words.contains("you") && !words.isDisjoint(with: ["can", "could", "might", "do"])
    }

    /// "The sign reads:" before a list that isn't put to the players, or a list somebody says.
    private static func isInTheStory(_ run: [Int], in lines: [Line]) -> Bool {
        if run.allSatisfy({ text(of: lines[$0])?.first.map { "\"\u{201C}".contains($0) } == true }) { return true }
        let before = lead(of: run, in: lines)
        return before.hasSuffix(":") && !asks(before)
    }

    /// Whether a list is one the players choose from. A) B) C) is how choices are written; any other list may as well
    /// be a letter, a recap or a row of questions, so it only counts when the players are asked right before or after it.
    private static func isOffered(_ run: [Int], in lines: [Line]) -> Bool {
        guard !isInTheStory(run, in: lines) else { return false }
        if run.count >= 3, style(of: run, in: lines) == .capital { return true }
        guard !run.allSatisfy({ text(of: lines[$0])?.hasSuffix("?") == true }) else { return false }
        return asks(lead(of: run, in: lines))
            || lines[(run[run.count - 1] + 1)...].lazy.compactMap { told($0) }.first?.hasSuffix("?") == true
    }

    /// Lines of a paragraph in [square brackets]: out of character, not the story going on.
    private static func bracketed(_ lines: [Line]) -> Set<Int> {
        var out = Set<Int>(), inside = false
        for (i, line) in lines.enumerated() {
            guard let words = told(line) else { inside = false; continue }
            if words.hasPrefix("[") { inside = true }
            if inside { out.insert(i) }
            if words.hasSuffix("]") { inside = false }
        }
        return out
    }

    /// The same choices, place by place; one in three may have changed.
    private static func isSame(_ list: [String], _ choices: [String]) -> Bool {
        guard list.count >= 2 else { return false }
        let same = zip(list, choices).filter { isSameChoice($0, $1) }.count
        return same * 3 >= list.count * 2
    }

    /// The choices, a note, and then the choices: the second list stands for the first, even if it's worded anew.
    /// Not when the first one describes the choices at length.
    private static func isBeforeNote(_ run: [Int], _ first: Int, _ lines: [Line], _ list: [String], _ choices: [String]) -> Bool {
        guard list.count >= 2, isOffered(run, in: lines) else { return false }
        let between = (run[run.count - 1] + 1)..<first
        let aside = bracketed(lines)
        var note = false
        for i in between {
            if case .note = lines[i] { note = true } else if aside.contains(i) { note = true } else if told(lines[i]) != nil { return false }
        }
        return note && list.joined().count <= choices.joined().count * 2 + 20
    }
}

/// The choices already read aloud in a turn, so a list the storyteller writes twice is heard once.
struct HeardChoices {
    private var texts: [Int: String] = [:]
    private var bullets = 0         // a bullet doesn't say its place, so they are counted
    private var inARow = 0          // A, B, C with no story in between
    private var again = false       // a whole A, B, C was read, and the list started over right after it (or after a note)
    private var inBrackets = false

    /// Whether the line only says a choice again. Otherwise it counts as heard from here on.
    mutating func isRepeat(_ line: String) -> Bool {
        guard let m = ChoiceList.mark(line) else {
            let words = Self.words(of: line)
            if words.isEmpty { inBrackets = false; return false }
            bullets = 0
            if words.hasPrefix("[") { inBrackets = true }
            if !inBrackets { (inARow, again) = (0, false) }
            if words.hasSuffix("]") { inBrackets = false }
            return false
        }
        if m.style == .bullet { bullets += 1 } else { bullets = 0 }
        let place = m.style == .bullet ? bullets : m.place
        if m.style == .capital, place == 1 {
            (again, inARow) = (inARow >= 3, 1)
        } else if m.style == .capital, place == inARow + 1 {
            inARow = place
        } else {
            (inARow, again) = (0, false)
        }
        if let before = texts[place], ChoiceList.isSameChoice(before, m.text) || (again && ChoiceList.isReworded(before, m.text)) {
            return true
        }
        texts[place] = m.text
        return false
    }

    /// Whether a line still being written belongs to a note in [square brackets], so it has to be whole for `isRepeat`
    /// to see where the note ends.
    func isInNote(_ partial: String) -> Bool { inBrackets || Self.words(of: partial).hasPrefix("[") }

    private static func words(of line: String) -> String { StoryText.stripTags(line).trimmingCharacters(in: .whitespaces) }

    /// Whether the line is a choice after C: "D) Wait for dawn".
    func goesOn(_ line: String) -> Bool {
        guard let m = ChoiceList.mark(line), m.style == .capital, m.place > 3 else { return false }
        return texts[m.place - 1] != nil
    }
}
