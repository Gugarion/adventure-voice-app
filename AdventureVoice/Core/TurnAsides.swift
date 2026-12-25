import Foundation

/// The lines of a turn the storyteller writes to the app instead of telling them to the table: the moment line
/// (`[[moment: choice | hidden]]`) and the questions to named players (`[[ask: ben | private | otherwise: you say
/// nothing]] Do you tell her?` with its own lettered answers).
///
/// One reading for the screen, the voices and what goes back to the storyteller, because a question can be private:
/// its words, its answers and even the fact that it was asked may never reach the shared text. So a question's block
/// is cut out before anything else reads the turn.
struct TurnAsides {
    enum Piece: Hashable {
        case story(String)
        case moment(String)
        case ask(String, AskLine)
    }

    /// The whole text in order (together with `held`), split into what's told and what isn't.
    private(set) var pieces: [Piece] = []
    /// The turn's first moment line; a later one is taken out of the text and ignored.
    private(set) var moment: MomentLine?
    private(set) var questions: [AskLine] = []
    /// While the turn is still being written: the end of it that may yet turn out to be one of these lines.
    private(set) var held = ""

    /// The text as it's told, without these lines.
    var story: String {
        pieces.reduce(into: "") { if case .story(let s) = $1 { $0 += s } }
    }

    /// - Parameter whole: false while the turn is still being written.
    init(_ text: String, whole: Bool = true) {
        guard text.contains("[") else {
            if !text.isEmpty { pieces = [.story(text)] }
            return
        }
        let s = Array(text.unicodeScalars)
        var from = 0, at = 0                                    // what's told and not in `pieces` yet; where to look on
        func tell(upTo end: Int) {
            if end > from { pieces.append(.story(Self.string(s[from..<end]))) }
        }
        while let open = Self.brackets(in: s, from: at) {
            let word = Self.wordStart(in: s, after: open)
            let end: Int?
            switch Self.kind(of: s[word...], whole: whole) {
            case .other:
                at = word
                continue
            case .unsure:
                end = nil
            case .moment:
                end = Self.momentEnd(in: s, from: word, whole: whole)
            case .ask:
                end = Self.askEnd(in: s, from: word, whole: whole)
            }
            tell(upTo: open)
            guard let end else {
                held = Self.string(s[open...])
                return
            }
            let aside = Self.string(s[open..<end]), inside = Self.string(s[word..<end])
            if Self.kind(of: s[word...], whole: true) == .moment {
                if moment == nil { moment = MomentLine(reading: inside) }
                pieces.append(.moment(aside))
            } else {
                let question = AskLine(reading: inside)
                questions.append(question)
                pieces.append(.ask(aside, question))
            }
            from = end
            at = end
        }
        if !whole, from < s.count, s[s.count - 1] == "[" {      // the first bracket of what may be one
            tell(upTo: s.count - 1)
            held = "["
        } else {
            tell(upTo: s.count)
        }
    }

    // MARK: Line by line

    struct Line {
        /// What the line tells everyone.
        var text = ""
        /// The part of it that belongs to a moment line or a question.
        var aside = ""
        /// The question that starts on it.
        var question: AskLine?
        /// Whether a moment line or a question touches it.
        var taken = false

        /// Nothing on it is told: at most the markdown or the speaker tag around the brackets.
        var isOnlyAside: Bool {
            taken && !StoryText.stripTags(text).contains { $0.isLetter || $0.isNumber }
        }
    }

    /// The text's lines, as many as it has, each with what's told on it.
    var lines: [Line] {
        var out = [Line()]
        func add(_ part: String, _ change: (inout Line, String) -> Void) {
            for (i, words) in part.components(separatedBy: "\n").enumerated() {
                if i > 0 { out.append(Line()) }
                change(&out[out.count - 1], words)
            }
        }
        for piece in pieces {
            switch piece {
            case .story(let s):
                add(s) { $0.text += $1 }
            case .moment(let s):
                add(s) { $0.aside += $1; $0.taken = true }
            case .ask(let s, let question):
                if out[out.count - 1].question == nil { out[out.count - 1].question = question }
                add(s) { $0.aside += $1; $0.taken = true }
            }
        }
        return out
    }

    // MARK: Finding them

    private enum Kind { case moment, ask, other, unsure }

    private static func string(_ s: ArraySlice<Unicode.Scalar>) -> String {
        String(String.UnicodeScalarView(s))
    }

    private static func isBlank(_ c: Unicode.Scalar) -> Bool { CharacterSet.whitespacesAndNewlines.contains(c) }

    /// The next "[[" at or after `from`.
    private static func brackets(in s: [Unicode.Scalar], from: Int) -> Int? {
        var i = from
        while i + 1 < s.count {
            if s[i] == "[", s[i + 1] == "[" { return i }
            i += 1
        }
        return nil
    }

    /// Where the word after the brackets starts, past spaces, markdown and a third bracket.
    private static func wordStart(in s: [Unicode.Scalar], after open: Int) -> Int {
        var i = open + 2
        while i < s.count, isBlank(s[i]) || "[*_`".unicodeScalars.contains(s[i]) { i += 1 }
        return i
    }

    private static func kind(of rest: ArraySlice<Unicode.Scalar>, whole: Bool) -> Kind {
        let word = string(rest.prefix(6)).lowercased()
        if word.hasPrefix("ask") { return .ask }
        if word.hasPrefix("moment") { return .moment }
        guard !whole, word.isEmpty || "ask".hasPrefix(word) || "moment".hasPrefix(word) else { return .other }
        return .unsure
    }

    /// A moment line ends with its brackets, and at the latest with its line. Nil while that isn't written yet.
    private static func momentEnd(in s: [Unicode.Scalar], from word: Int, whole: Bool) -> Int? {
        var i = word
        while i < s.count {
            if s[i] == "\n" { return i }
            if i + 1 < s.count {
                if s[i] == "]", s[i + 1] == "]" { return i + 2 }
                if s[i] == "[", s[i + 1] == "[" { return i }
            }
            i += 1
        }
        return whole ? s.count : nil
    }

    /// A question's block goes on through its answers: to the last of them, or without any to the end of its
    /// paragraph. A second A is the table's own list, so it ends the block, as any other marker does. Nil while the
    /// block may still go on.
    private static func askEnd(in s: [Unicode.Scalar], from word: Int, whole: Bool) -> Int? {
        let limit = brackets(in: s, from: word) ?? s.count
        let sure = whole || limit < s.count
        var start = word
        var inBrackets = true                                   // the first "]" isn't written yet
        var answersEnd: Int?, textEnd: Int?, textDone = false, seenA = false
        while start < limit {
            let newline = s[start..<limit].firstIndex(of: "\n")
            let end = newline ?? limit
            var line = s[start..<end]
            let isHeader = start == word
            var closes = false
            if inBrackets, let close = line.firstIndex(of: "]") {
                closes = true
                inBrackets = false
                line = line[(close + 1)...]
                textEnd = nil                                   // what came before it was still inside the brackets
                textDone = false
            }
            let words = string(line)
            if !isHeader, !closes, let answer = OptionLine.match(words) {
                if answer.letter == "A" {
                    if seenA, let answersEnd, newline != nil || sure { return answersEnd }
                    seenA = true
                }
                answersEnd = end
            } else if words.unicodeScalars.allSatisfy(isBlank) {
                if textEnd != nil { textDone = true }
            } else if !textDone, !(isHeader && inBrackets), words.contains(where: { $0.isLetter || $0.isNumber }) {
                textEnd = end
            }
            start = end + 1
        }
        return sure ? answersEnd ?? textEnd ?? limit : nil
    }
}

/// Takes these lines out of a turn while it streams in, for the voices: what comes back is told to everyone.
struct AsideFilter {
    private var held = ""

    mutating func feed(_ delta: String) -> String {
        let read = TurnAsides(held + delta, whole: false)
        held = read.held
        return read.story
    }

    /// The turn is written: what's left of it.
    mutating func finish() -> String {
        defer { held = "" }
        return TurnAsides(held).story
    }
}
