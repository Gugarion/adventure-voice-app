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
           endsTheTurn(after: run[run.count - 1], in: lines), !isInTheStory(run, in: lines) {
            out.chosen = run
        }
        guard let first = out.chosen.first, let last = out.chosen.last else {
            if !whole { out.repeated.formUnion(unfinished(runs, in: lines)) }
            return out
        }
        out.closing = endsTheTurn(after: last, in: lines) && !isInTheStory(out.chosen, in: lines)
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

    /// The list being written at the end of the text. It isn't shown until it's clear what it is.
    private static func unfinished(_ runs: [[Int]], in lines: [Line]) -> [Int] {
        guard let run = runs.last, let first = told(lines[run[0]]).flatMap(mark), first.style != .bullet,
              lines[(run[run.count - 1] + 1)...].allSatisfy({ told($0) == nil }), !isInTheStory(run, in: lines) else { return [] }
        return run
    }

    private static func endsTheTurn(after last: Int, in lines: [Line]) -> Bool {
        let after = lines.indices.dropFirst(last + 1)
        let aside = bracketed(lines)
        let rest = after.filter { !aside.contains($0) }.compactMap { told(lines[$0]) }
        return rest.isEmpty || (rest.count == 1 && rest[0].hasSuffix("?") && rest[0].count <= 80)
    }

    /// "The sign reads:" before a list that isn't put to the players, or a list somebody says. Bullets only count as
    /// choices right after a question.
    private static func isInTheStory(_ run: [Int], in lines: [Line]) -> Bool {
        if let first = text(of: lines[run[0]]), let c = first.first, "\"\u{201C}".contains(c),
           run.allSatisfy({ text(of: lines[$0])?.first.map { "\"\u{201C}".contains($0) } == true }) { return true }
        let lead = lines[..<run[0]].reversed().lazy.compactMap { told($0) }.first ?? ""
        if told(lines[run[0]]).flatMap(mark)?.style == .bullet { return !lead.hasSuffix("?") }
        guard lead.hasSuffix(":") else { return false }
        let asks: Set<String> = ["you", "your", "option", "options", "choice", "choices", "choose", "pick"]
        return Set(lead.lowercased().split { !$0.isLetter }.map(String.init)).isDisjoint(with: asks)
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
        guard list.count >= 2, told(lines[run[0]]).flatMap(mark)?.style != .bullet, !isInTheStory(run, in: lines) else { return false }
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

    /// Whether the line only says a choice again. Otherwise it counts as heard from here on.
    mutating func isRepeat(_ line: String) -> Bool {
        guard let m = ChoiceList.mark(line), m.place > 0 else { return false }
        if let before = texts[m.place], ChoiceList.isSameChoice(before, m.text) { return true }
        texts[m.place] = m.text
        return false
    }

    /// Whether the start of a line, still being written, may turn out to be a choice said again.
    func mayRepeat(_ partial: String) -> Bool {
        guard !texts.isEmpty else { return false }
        let t = StoryText.stripTags(partial).trimmingCharacters(in: .whitespaces)
        if let m = ChoiceList.mark(t) { return m.place > 0 }
        return t.count < 6 && t.allSatisfy { "-•*(). ".contains($0) || ("a"..."h").contains($0) || ("1"..."9").contains($0) }
    }
}
