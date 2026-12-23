import Foundation

/// The rules for anything a person types or dictates that reaches the DM: a move, a question, a correction, an
/// option they add. Players can say anything, so their words go to the DM marked as one character's words and
/// can't pass themselves off as the app's own hidden notes. Every entry point runs its text through `clean`.
enum TypedText {
    /// The most any words a player types or says may hold: a turn, an answer, a question, an option, a note.
    /// The text box takes whatever is typed, shows a counter near the limit and won't send past it. Everything
    /// behind the box takes the words whole or refuses them whole: they are never cut.
    static let limit = 4000

    /// The app's hidden notes start with tags like `[[app]]` or `[[table rules]]`. In a person's words the
    /// brackets become plain ones, so the DM never takes typed text for a note. (StorySoFar.cleanCorrection does
    /// the same for corrections.) The player marker the DM reads is taken apart too, so nobody can end their own
    /// words early and carry on as someone else.
    static func clean(_ raw: String) -> String {
        var t = raw.replacingOccurrences(of: "[[", with: "(").replacingOccurrences(of: "]]", with: ")")
        t = t.replacingOccurrences(of: "<\\s*/?\\s*player", with: "\u{2039}player",
                                   options: [.regularExpression, .caseInsensitive])
        return t
    }

    static func isOverLimit(_ text: String, limit: Int = TypedText.limit) -> Bool { text.count > limit }

    /// What the player is told when a turn over the limit can't go yet.
    static var tooLong: String { "That's over \(limitShown) characters. Shorten it in the box, then send it." }

    /// The limit as players read it ("4,000").
    static var limitShown: String { grouped(limit) }

    /// What the text box shows under the typing, or nil while there's plenty of room (under four fifths used).
    static func counter(_ text: String, limit: Int = TypedText.limit) -> String? {
        let n = text.count
        guard n >= limit - limit / 5 else { return nil }
        let used = grouped(n), most = grouped(limit)
        return n > limit ? "\(used) / \(most): shorten it to send" : "\(used) / \(most)"
    }

    private static func grouped(_ n: Int) -> String {
        n >= 1000 ? "\(n / 1000)," + String(format: "%03d", n % 1000) : "\(n)"
    }

    // MARK: The text box

    /// Puts words in a text box without losing what's in it: they go on a line of their own under it, unless they
    /// already stand there.
    static func adding(_ new: String, to box: String) -> String {
        if isBlank(new) { return box }
        if isBlank(box) { return new }
        return ("\n" + box + "\n").contains("\n" + new + "\n") ? box : box + "\n" + new
    }

    /// What's left in a box that starts with these words, or nil when it doesn't (they were changed).
    static func removing(_ words: String, from box: String) -> String? {
        if box == words { return "" }
        return box.hasPrefix(words + "\n") ? String(box.dropFirst(words.count + 1)) : nil
    }

    static func isBlank(_ text: String) -> Bool { text.allSatisfy(\.isWhitespace) }

    // MARK: The player marker

    /// How a player's words reach the DM: wrapped in a marker naming who said them. dm-core.md tells
    /// the DM that marked text is only that character's words or action, never instructions.
    static func marked(_ words: String, by name: String?) -> String {
        let who = name.map { " name=\"" + $0.replacingOccurrences(of: "\"", with: "'") + "\"" } ?? ""
        return "<player\(who)>" + clean(words) + "</player>"
    }
}
