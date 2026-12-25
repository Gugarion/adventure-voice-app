import Foundation

/// An A/B/C option line, in every shape the DM writes it: "A) Run", "B. Hide", "C: Fight", "**A)** Run",
/// "**B) Hide**", "(C) Fight", "- A) Run", "Option B: Hide", "B — Hide", with speaker tags anywhere. One rule
/// for the buttons (TurnParser) and for reading options aloud (Narrator), so what shows is what's read.
enum OptionLine {
    /// "[bullet] [**] [Option ] [(]X[)|.|:| —] [**] text"
    private static let pattern = #/^(?:[-•]\s+|\*\s+)?\**\s*(?:[Oo]ption\s+)?\(?([ABC])(?:\)|\.|:|\s+[—–-])\**\s*(\S.*)$/#

    /// The letter and the text of an option line, with tags and markdown removed; nil for any other line.
    static func match(_ line: String) -> (letter: String, text: String)? {
        let t = StoryText.stripTags(line).trimmingCharacters(in: .whitespaces)
        guard let m = t.firstMatch(of: pattern) else { return nil }
        let text = clean(String(m.2))
        guard text.contains(where: { $0.isLetter || $0.isNumber }) else { return nil }
        return (String(m.1), text)
    }

    /// "D) Lie": a list that goes on past the letters the app has buttons for.
    static func isPastC(_ line: String) -> Bool {
        let t = StoryText.stripTags(line).trimmingCharacters(in: .whitespaces)
        return t.prefixMatch(of: #/(?:[-•*]\s+)?\**\s*(?:[Oo]ption\s+)?\(?[D-H][).:]\**\s*\S/#) != nil
    }

    /// What's read aloud for an option line: "B. Hide in the crates."
    static func spoken(_ line: String) -> String? {
        match(line).map { "\($0.letter). \($0.text)" }
    }

    /// Whether the start of a line, still being written, could turn out to be an option. While it could, the
    /// reader waits for the whole line, so an option is never split up.
    static func mayBeOption(_ partial: String) -> Bool {
        let t = partial.trimmingCharacters(in: .whitespaces)
        if t.isEmpty { return true }
        if t.hasPrefix("{") && !t.contains("}") { return t.count < 60 }      // a speaker tag still coming in
        let s = StoryText.stripTags(t).trimmingCharacters(in: .whitespaces)
        if s.isEmpty { return true }
        if match(s) != nil { return true }
        guard s.count < 14 else { return false }
        // Too short to tell yet: could it still become one? Skip bullets, bold, "Option " and "(".
        var rest = Substring(s).drop { "-•* ".contains($0) }
        for word in ["Option ", "option "] where rest.hasPrefix(word) || word.hasPrefix(rest) {
            rest = rest.hasPrefix(word) ? rest.dropFirst(word.count) : ""
        }
        if rest.hasPrefix("(") { rest = rest.dropFirst() }
        guard let first = rest.first else { return true }
        guard "ABC".contains(first) else { return false }
        let after = rest.dropFirst().drop { $0 == " " }
        guard let sep = after.first else { return true }
        return ").:—–-*".contains(sep)
    }

    /// Markdown around and inside the option's text goes; quotes, dashes and the words stay.
    static func clean(_ s: String) -> String {
        var t = s
        for junk in ["**", "__", "`"] { t = t.replacingOccurrences(of: junk, with: "") }
        t = t.trimmingCharacters(in: CharacterSet(charactersIn: "* ").union(.whitespaces))
        return t
    }
}
