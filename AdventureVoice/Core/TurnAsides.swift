import Foundation

/// The lines of a turn the storyteller writes to the app instead of telling them to the table: the moment line
/// (`[[moment: choice | hidden]]`) and the questions to named players (`[[ask: ben | private | otherwise: you say
/// nothing]] Do you tell her?` with its own lettered answers). And a note to the host about the app, which the
/// storyteller sometimes writes into the story (`[Note for the host: ...]`): the host sees it beside the text.
///
/// One reading for the screen, the voices and what goes back to the storyteller, because a question can be private:
/// its words, its answers and even the fact that it was asked may never reach the shared text. So a question's block
/// is cut out before anything else reads the turn.
struct TurnAsides {
    enum Piece: Hashable {
        case story(String)
        case moment(String)
        case ask(String, AskLine)
        case hostNote(String)
    }

    /// The whole text in order (together with `held`), split into what's told and what isn't.
    private(set) var pieces: [Piece] = []
    /// The turn's first moment line; a later one is taken out of the text and ignored.
    private(set) var moment: MomentLine?
    private(set) var questions: [AskLine] = []
    /// What the notes to the host say.
    private(set) var hostNotes: [String] = []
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
        while let open = s[at...].firstIndex(of: "[") {
            switch Self.hostNote(in: s, from: open, whole: whole) {
            case .unsure:
                tell(upTo: open)
                held = Self.string(s[open...])
                return
            case .note(let words, let end):
                tell(upTo: open)
                pieces.append(.hostNote(Self.string(s[open..<end])))
                if !words.isEmpty { hostNotes.append(words) }
                from = end
                at = end
                continue
            case .other:
                break
            }
            guard open + 1 < s.count, s[open + 1] == "[" else {
                at = open + 1
                continue
            }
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
        /// Whether a moment line, a question or a note to the host touches it.
        var taken = false
        /// Whether a note to the host does.
        var isHostNote = false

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
            case .hostNote(let s):
                add(s) { $0.aside += $1; $0.taken = true; $0.isHostNote = true }
            case .ask(let s, let question):
                if out[out.count - 1].question == nil { out[out.count - 1].question = question }
                add(s) { $0.aside += $1; $0.taken = true }
            }
        }
        return out
    }

    // MARK: Notes to the host

    private enum HostNote { case other, unsure, note(String, end: Int) }

    private static let hostNoteNames = ["note for the host", "note to the host", "note for host", "note to host",
                                        "notes for the host", "notes to the host", "note for you as the host",
                                        "message for the host", "message to the host", "reminder for the host",
                                        "reminder to the host", "heads-up for the host", "heads up for the host",
                                        "host note", "app note", "note about the app", "note from the app"]

    /// A note named as one for the host, then a colon or a dash: "[Note to the host of the inn: ...]" is the story's.
    /// It ends with its bracket, or, left open, with its paragraph or before the choices.
    private static func hostNote(in s: [Unicode.Scalar], from open: Int, whole: Bool) -> HostNote {
        let marks = "*_` ".unicodeScalars
        var i = open, brackets = 0
        while i < s.count, s[i] == "[" || marks.contains(s[i]) {
            if s[i] == "[" { brackets += 1 }
            i += 1
        }
        let start = string(s[i..<min(s.count, i + 48)]).lowercased()
        if !whole, hostNoteNames.contains(where: { $0.hasPrefix(start) }) { return .unsure }
        guard let name = hostNoteNames.first(where: { start.hasPrefix($0) }) else { return .other }
        i += name.unicodeScalars.count
        while i < s.count, marks.contains(s[i]) { i += 1 }
        guard i < s.count else { return whole ? .other : .unsure }
        guard ":,—–-".unicodeScalars.contains(s[i]) else { return .other }
        let words = i + 1
        i = words
        var depth = 0, below: Int?          // where the choices or a marker start, should it turn out to be left open
        while i < s.count {
            if s[i] == "\n", below == nil {
                let line = string(s[(i + 1)...].prefix { $0 != "\n" }).trimmingCharacters(in: .whitespaces)
                if line.hasPrefix("[[") || OptionLine.match(line) != nil { below = i }
            }
            if s[i] == "[" { depth += 1 }
            if s[i] == "]" {
                if depth == 0 {
                    var end = i
                    while end < s.count, end - i < brackets, s[end] == "]" { end += 1 }
                    if !whole, end == s.count, end - i < brackets { return .unsure }
                    return .note(hostWords(s[words..<i]), end: end)
                }
                depth -= 1
            }
            if s[i] == "\n", let next = s[(i + 1)...].first(where: { $0 == "\n" || !isBlank($0) }), next == "\n" {
                return .note(hostWords(s[words..<(below ?? i)]), end: below ?? i)
            }
            i += 1
        }
        return whole ? .note(hostWords(s[words..<(below ?? s.count)]), end: below ?? s.count) : .unsure
    }

    private static func hostWords(_ s: ArraySlice<Unicode.Scalar>) -> String {
        let words = OptionLine.clean(string(s).split(whereSeparator: \.isWhitespace).joined(separator: " "))
        return words.prefix(1).uppercased() + words.dropFirst()
    }

    /// Whether a text starts with a note to the host, or, still being written, may yet.
    static func mayOpenHostNote(_ text: String, whole: Bool) -> Bool {
        if case .other = hostNote(in: Array(text.unicodeScalars), from: 0, whole: whole) { return false }
        return true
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

    /// Where the word after the brackets starts, past spaces, markdown and a third bracket, on the same line.
    private static func wordStart(in s: [Unicode.Scalar], after open: Int) -> Int {
        var i = open + 2
        while i < s.count, s[i] != "\n", isBlank(s[i]) || "[*_`".unicodeScalars.contains(s[i]) { i += 1 }
        return i
    }

    /// Only the word itself counts, or a longer one with a colon ("asks:"), a bar after it ("[[asks ben | private]]")
    /// or one that says it's private: "[[asking ben, private]]", "[[asks ben privately]]". "[[asking for a private
    /// word]]" and "[[Moments later]]" are the story's.
    private static func kind(of rest: ArraySlice<Unicode.Scalar>, whole: Bool) -> Kind {
        let letters = rest.prefix { CharacterSet.letters.contains($0) }
        let word = string(letters).lowercased(), after = rest[letters.endIndex...]
        if after.isEmpty, !whole, word.isEmpty || "ask".hasPrefix(word) || "moment".hasPrefix(word) { return .unsure }
        for (name, kind) in [("ask", Kind.ask), ("moment", Kind.moment)] where word.hasPrefix(name) {
            if word == name { return kind }
            guard let next = after.first(where: { $0 != " " }) else { return whole ? .other : .unsure }
            if next == ":" { return kind }
            guard let end = after.firstIndex(where: { "|]\n".unicodeScalars.contains($0) }) else { return whole ? .other : .unsure }
            if after[end] == "|" { return kind }
            guard kind == .ask else { return .other }
            let parts = string(after[..<end]).lowercased().split(omittingEmptySubsequences: false) { ",:".contains($0) }
                .map { $0.split { !$0.isLetter }.map(String.init) }
            if parts.count > 1, parts.contains(where: {     // "secret in hand" is no such word
                $0.first?.hasPrefix("private") == true || AskLine.isJustPrivate($0)
            }) { return .ask }
            let words = parts.joined()
            return words.last == "privately" || (word == "asks" && words.contains { $0.hasPrefix("private") }) ? .ask : .other
        }
        return .other
    }

    /// A scene line may start with any of its parts, but it always holds a scene.
    private static let sceneParts = ["shot", "focus", "cast", "place", "view"]

    /// What else the storyteller writes to the app.
    private static let markers = ["options", "scene", "snap", "interviews", "reconcile", "clock", "at stake", "your call"]

    /// Whether brackets hold a line for the app and not just words of the story; nil while that can't be told yet.
    private static func isMarker(_ rest: ArraySlice<Unicode.Scalar>, whole: Bool) -> Bool? {
        switch kind(of: rest, whole: whole) {
        case .ask, .moment: return true
        case .unsure: return nil
        case .other: break
        }
        let start = string(rest.prefix(12)).lowercased()
        for name in markers + sceneParts {
            if start.hasPrefix(name) {
                guard let next = rest.dropFirst(name.count).first(where: { $0 != " " }) else { return whole ? false : nil }
                if markers.contains(name) {
                    if next == ":" || next == "]" { return true }
                } else if next == ":" {
                    return holdsScene(rest, whole: whole)
                }
            } else if !whole, name.hasPrefix(start) {
                return nil
            }
        }
        return false
    }

    /// "[[place: old mill]]" is the question's own; "[[place: mill | scene: the wheel turns]]" is the scene line.
    private static func holdsScene(_ rest: ArraySlice<Unicode.Scalar>, whole: Bool) -> Bool? {
        let text = string(rest), close = text.range(of: "]]")
        if close == nil, !whole { return nil }
        return text[..<(close?.lowerBound ?? text.endIndex)].split(separator: "|").contains { part in
            guard let colon = part.firstIndex(of: ":") else { return false }
            return part[..<colon].trimmingCharacters(in: .whitespacesAndNewlines).lowercased() == "scene"
        }
    }

    /// Where a question's block ends at the latest: at the next brackets that hold a line for the app. Any others
    /// are the question's own words ("Do you tell her about [[the key]]?"). `sure`: false while more of the block
    /// may come.
    private static func blockLimit(in s: [Unicode.Scalar], from word: Int, whole: Bool) -> (end: Int, sure: Bool) {
        var at = word
        while let open = brackets(in: s, from: at) {
            let next = wordStart(in: s, after: open)
            guard let marker = isMarker(s[next...], whole: whole) else { return (open, false) }
            if marker { return (open, true) }
            at = next
        }
        return (s.count, whole)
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

    /// A question's block goes on through its answers: to the end of the last one's paragraph (an answer may run
    /// over its line, or there may be a fourth), or without any to the end of its own. A second A is the table's own
    /// list, so it ends the block, as any other marker does. Nil while the block may still go on.
    private static func askEnd(in s: [Unicode.Scalar], from word: Int, whole: Bool) -> Int? {
        let (limit, sure) = blockLimit(in: s, from: word, whole: whole)
        var start = word
        var inBrackets = true                                   // the first "]" isn't written yet
        var answersEnd: Int?, textEnd: Int?, textDone = false, seenA = false, inAnswer = false
        while start < limit {
            let newline = s[start..<limit].firstIndex(of: "\n")
            let end = newline ?? limit
            let isHeader = start == word
            var words = string(s[start..<end]).trimmingCharacters(in: .newlines)        // "\r\n" ends a line too
            let answer = isHeader ? nil : OptionLine.match(words)
            if inBrackets, answer == nil, answersEnd == nil, let close = words.firstIndex(of: "]") {
                inBrackets = false
                words = String(words[words.index(after: close)...])
                textEnd = nil                                   // what came before it was still inside the brackets
                textDone = false
            }
            if let answer {
                if answer.letter == "A" {
                    if seenA, let answersEnd, newline != nil || sure { return answersEnd }
                    seenA = true
                }
                answersEnd = end
                inAnswer = true
            } else if words.unicodeScalars.allSatisfy(isBlank) {
                if textEnd != nil { textDone = true }
                inAnswer = false
            } else if inAnswer || (answersEnd != nil && OptionLine.isPastC(words)) {
                answersEnd = end
                inAnswer = true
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
