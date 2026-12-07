import Foundation

/// The story's art style as the painters get it. A colour list in the style ("a dark palette of three colours")
/// was painted into the clothes: flecks and a rim of one listed colour on a green cloak, smudges of another at a
/// red dress's hem and in its folds. The same sheet without the list kept every garment its own colour on every
/// seed (PC test, Qwen Image Edit, 2026-12-07); a sentence asking clothes to keep their colours did not help.
/// So the list is cut and the words before it stay as the mood ("a sun-bleached palette of rust, ivory and
/// teal" becomes "a sun-bleached mood"). The style as written is kept for the player and the DM.
enum ArtStyleRules {
    private static let listed = #"\b(?:colou?r\s+)?palette\s+of\s+[^.;]*?\band\s+[\w-]+"#
    private static let single = #"\b(?:colou?r\s+)?palette\s+of\s+[^,.;]+"#

    static func forPainting(_ style: String) -> String {
        var t = style
        for pattern in [listed, single] {
            t = t.replacingOccurrences(of: pattern, with: "mood", options: [.regularExpression, .caseInsensitive])
        }
        return t
    }

    private static let colourWords = #"\b(red|crimson|scarlet|gold|golden|black|white|silver|blue|navy|green|teal|grey|gray|slate|purple|violet|brown|amber|ochre|orange|yellow|pink|copper|bronze)\b"#

    /// True when the style names colours: a "palette of", or two or more colour words.
    static func namesColours(_ style: String) -> Bool {
        if style.range(of: #"\bpalette\s+of\b"#, options: [.regularExpression, .caseInsensitive]) != nil { return true }
        guard let re = try? NSRegularExpression(pattern: colourWords, options: .caseInsensitive) else { return false }
        return re.numberOfMatches(in: style, range: NSRange(style.startIndex..., in: style)) >= 2
    }
}
