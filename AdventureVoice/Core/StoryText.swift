import Foundation

/// Text rules shared by the screen, the voices and the tests: speaker tags, readable options and the
/// player's view of a story bible. Pure functions, so they're checked by the unit tests.
enum StoryText {
    /// Removes `{key}` and `{key|mood}` speaker tags (for showing text on screen).
    static func stripTags(_ s: String) -> String {
        guard s.contains("{") else { return s }
        return s.replacing(#/\{[A-Za-z0-9_\- ]{1,40}(\|[^{}\n]{0,60})?\}/#, with: "")
    }

    /// Removes markdown, brackets and tags, and reads "A) Run" as "A... Run".
    static func speakable(_ s: String) -> String {
        var t = stripTags(s).trimmingCharacters(in: .whitespacesAndNewlines)
        if let m = t.firstMatch(of: #/^\**([ABC])[\)\.:]\**\s*/#) {
            t = "\(m.1)... " + String(t[m.range.upperBound...])
        }
        for junk in ["**", "*", "__", "#", "`", "[", "]", "{", "}"] { t = t.replacingOccurrences(of: junk, with: "") }
        return t.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    static func isOptionLine(_ s: String) -> Bool {
        stripTags(s).trimmingCharacters(in: .whitespaces).firstMatch(of: #/^\**[ABC][\)\.:]/#) != nil
    }

    /// The bible with the DM Vault section cut out, for the player's Story guide.
    static func playerView(of bible: String) -> String {
        var out: [Substring] = []
        var skippingLevel: Int?
        for line in bible.split(separator: "\n", omittingEmptySubsequences: false) {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            let level = trimmed.prefix { $0 == "#" }.count
            let looksLikeHeading = level > 0 || trimmed.firstMatch(of: #/^\d+\.\s/#) != nil
            if let skip = skippingLevel {
                if level > 0 && level <= skip { skippingLevel = nil } else { continue }
            }
            if looksLikeHeading && trimmed.lowercased().contains("vault") {
                // Unknown structure (numbered line, no markdown heading): hide everything after it.
                skippingLevel = level > 0 ? level : 0
                continue
            }
            out.append(line)
        }
        return out.joined(separator: "\n")
    }
}
