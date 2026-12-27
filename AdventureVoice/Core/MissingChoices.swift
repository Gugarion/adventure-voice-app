import Foundation

/// A story turn that ends without its choices leaves the players with nothing to tap. The storyteller is asked for
/// them once more (TurnEngine), and what it answers becomes the end of the same turn, as if it had been written
/// there. The turn itself is never lost or held up for it: without a usable answer it stands as it is.
enum MissingChoices {
    /// Marks the app's own words to the storyteller. The question isn't kept in the conversation.
    static let tag = "[[app]] Your turn has no choices"

    static let ask = tag + """
         and the players have nothing to tap. Write only what is missing, for the moment your turn ended on: the three option \
        lines A) B) C), and the scene line after them if you left it out. Don't tell any of the story again and don't mention this note.
        """

    /// Whether this turn, whole, should have ended with choices and has none. A reply out of character (in [brackets])
    /// needs none, and a check-in, a clash, a question to one player or the start of the interviews brings its own.
    static func due(_ turn: String) -> Bool {
        let t = withoutOpeningAside(turn)
        guard !t.isEmpty, !t.contains("[[options:") else { return false }
        let read = TurnParser.parse(t)
        return !read.body.isEmpty && read.options.isEmpty && read.playerOptions.isEmpty && read.yourCall == nil
            && read.reconcile == nil && read.questions.isEmpty && !read.startsInterviews
    }

    /// What the answer adds to the end of the turn: its choices, and its scene line if the turn has none. Anything else
    /// in it, such as the story told again, is left out. Nil when it holds no choices either.
    static func addition(from answer: String, to turn: String) -> String? {
        let read = TurnParser.parse(answer)
        guard (2...ChoiceList.most).contains(read.options.count) else { return nil }
        var lines = read.options.map { "\($0.letter)) \($0.text)" }
        if TurnParser.parse(turn).scene == nil {
            lines += answer.components(separatedBy: "\n").map { $0.trimmingCharacters(in: .whitespaces) }
                .filter { TurnParser.parseScene($0) != nil }.prefix(1)
        }
        let added = lines.joined(separator: "\n")
        return TurnParser.parse(completed(turn, with: added)).options.count == read.options.count ? added : nil
    }

    /// A message of the turn with its choices where the storyteller should have written them.
    static func completed(_ message: DMMessage, with added: String) -> DMMessage {
        var out = message
        var place: Int?
        for i in out.parts.indices.reversed() {
            guard case .text(let t) = out.parts[i] else { continue }
            if TurnParser.parse(t).scene != nil { place = i; break }
            if place == nil { place = i }
        }
        if let place, case .text(let t) = out.parts[place] {
            out.parts[place] = .text(completed(t, with: added))
        } else {
            out.parts.append(.text(added))
        }
        return out
    }

    static func hasScene(_ message: DMMessage) -> Bool {
        message.role == .dm && message.texts.contains { TurnParser.parse($0).scene != nil }
    }

    /// Before the scene line: the voices read nothing after it.
    private static func completed(_ text: String, with added: String) -> String {
        var lines = text.components(separatedBy: "\n")
        let scene = lines.firstIndex { TurnParser.parseScene($0.trimmingCharacters(in: .whitespaces)) != nil } ?? lines.count
        let told = lines[..<scene].joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
        lines.removeFirst(scene)
        return ([told + (told.isEmpty ? "" : "\n\n") + added] + lines).joined(separator: "\n")
    }

    /// The turn after any reply [in brackets] it opens with; empty when it's nothing but that.
    private static func withoutOpeningAside(_ turn: String) -> String {
        var t = Substring(turn.trimmingCharacters(in: .whitespacesAndNewlines))
        while t.hasPrefix("["), !t.hasPrefix("[[") {
            var depth = 0
            guard let end = t.firstIndex(where: { c in
                if c == "[" { depth += 1 } else if c == "]" { depth -= 1 }
                return depth == 0
            }) else { return "" }
            t = t[t.index(after: end)...].drop { $0.isWhitespace }
        }
        return String(t)
    }
}
