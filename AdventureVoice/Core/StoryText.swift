import Foundation

/// Text rules shared by the screen, the voices and the tests: speaker tags, readable options and the
/// player's view of a story bible. Pure functions, so they're checked by the unit tests.
enum StoryText {
    /// Removes `{key}` and `{key|mood}` speaker tags (for showing text on screen).
    static func stripTags(_ s: String) -> String {
        guard s.contains("{") else { return s }
        return s.replacing(#/\{[A-Za-z0-9_\- ]{1,40}(\|[^{}\n]{0,60})?\}/#, with: "")
    }

    /// Removes markdown, brackets and tags, and reads an option line ("**B)** Hide") as "B. Hide".
    static func speakable(_ s: String) -> String {
        var t = stripTags(s).trimmingCharacters(in: .whitespacesAndNewlines)
        if let option = OptionLine.spoken(t) { t = option }
        for junk in ["**", "*", "__", "#", "`", "[", "]", "{", "}"] { t = t.replacingOccurrences(of: junk, with: "") }
        return t.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    static func isOptionLine(_ s: String) -> Bool { OptionLine.match(s) != nil }

    /// The bible with the DM Vault cut out: what players may read of it (StorySoFar.page then reads only its allowed
    /// sections). Split the same way as a save (NotesSections), so nothing saved into the Vault can show.
    static func playerView(of bible: String) -> String { NotesSections.withoutVaults(bible) }
}
