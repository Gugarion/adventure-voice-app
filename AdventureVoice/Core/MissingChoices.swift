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
        let t = turn.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty, !t.hasPrefix("[") || t.hasPrefix("[["), !t.contains("[[options:") else { return false }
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
        let added = "\n\n" + lines.joined(separator: "\n")
        return TurnParser.parse(turn + added).options.count == read.options.count ? added : nil
    }
}
