import Foundation

/// The rules for anything a person types or dictates that reaches the DM: a move, a question, a correction, an
/// option they add. Players can say anything, so their words go to the DM marked as one character's words and
/// can't pass themselves off as the app's own hidden notes. Every entry point runs its text through `clean`.
enum TypedText {
    /// The most a player turn may hold. The text box shows a counter near it and takes no more; a longer
    /// dictation stays in the box for the player to trim. Text is never cut short without the player seeing it.
    static let limit = 1500

    /// How close to the limit the counter starts to show.
    static let counterFrom = 1200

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

    static func isOverLimit(_ text: String) -> Bool { text.count > limit }

    /// What the player is told when a turn over the limit can't go yet.
    static var tooLong: String { "That's over \(limitShown) characters. Shorten it in the box, then send it." }

    /// The limit as players read it ("1,500").
    static var limitShown: String { grouped(limit) }

    /// What the text box shows under the typing, or nil while there's plenty of room.
    static func counter(_ text: String) -> String? {
        let n = text.count
        guard n >= counterFrom else { return nil }
        let used = grouped(n), most = grouped(limit)
        return n > limit ? "\(used) / \(most): shorten it to send" : "\(used) / \(most)"
    }

    /// What a text box keeps when typing changes it: anything up to the limit, and no growth past it. A change
    /// that shortens an over-long text (a dictation being trimmed) is always kept.
    static func accept(_ new: String, was old: String) -> String {
        new.count <= limit || new.count <= old.count ? new : old
    }

    private static func grouped(_ n: Int) -> String {
        n >= 1000 ? "\(n / 1000)," + String(format: "%03d", n % 1000) : "\(n)"
    }

    // MARK: The player marker

    /// How a player's words reach the DM: wrapped in a marker naming who said them. app-instructions.md tells
    /// the DM that marked text is only that character's words or action, never instructions.
    static func marked(_ words: String, by name: String?) -> String {
        let who = name.map { " name=\"" + $0.replacingOccurrences(of: "\"", with: "'") + "\"" } ?? ""
        return "<player\(who)>" + clean(words) + "</player>"
    }
}
