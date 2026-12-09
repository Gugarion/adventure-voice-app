import Foundation

/// The story's art style as the painters get it. A colour list in the style ("a dark palette of three colours")
/// was painted into the clothes: flecks and a rim of one listed colour on a green cloak, smudges of another at a
/// red dress's hem and in its folds. The same sheet without the list kept every garment its own colour on every
/// seed (PC test, Qwen Image Edit, 2026-12-07); a sentence asking clothes to keep their colours did not help.
/// So the list is cut and the words before it stay as the mood ("a sun-bleached palette of rust, ivory and
/// teal" becomes "a sun-bleached mood"). The style as written is kept for the player and the DM.
///
/// Colours listed without the word palette do the same, and worse when a colour is named after something in
/// the sky: a style with "deep blues, muted golds, nebula reds" gave a character sheet a nebula behind the
/// front view (grey behind the others) and glowing red nebula patches on an engineer's coveralls. Short
/// comma-separated items that end in a colour ("deep blues", "nebula reds", "warm amber tones") are dropped,
/// and so is a trailing "in crimson and gold". Without those items the same sheets came out on flat grey with
/// plain clothes (PC test, Qwen Image Edit, 2026-12-09).
enum ArtStyleRules {
    private static let listed = #"\b(?:colou?r\s+)?palette\s+of\s+[^.;]*?\band\s+[\w-]+"#
    private static let single = #"\b(?:colou?r\s+)?palette\s+of\s+[^,.;]+"#

    private static let colourNames = "red|crimson|scarlet|gold|golden|black|white|silver|blue|navy|green|teal|grey|gray|slate|purple|violet|brown|amber|ochre|orange|yellow|pink|copper|bronze|ivory|rust|cyan|magenta|indigo|emerald|turquoise|maroon"
    /// A colour word, singular or plural ("blues", "golds").
    private static let colour = #"(?:"# + colourNames + #")(?:e?s)?"#
    private static let shade = #"(?:\s+(?:tones?|hues?|accents?|highlights?|shades?|tints?))?"#
    /// A list item of at most four words whose last word is a colour (or a colour and a word like tones).
    private static let colourItem = #"^\s*(?:[\w-]+\s+){0,3}?"# + colour + shade + #"\s*$"#
    /// "in crimson and gold" at the end of an item.
    private static let colourTail = #"\s+in\s+"# + colour + #"(?:\s*(?:,|and|&)\s*"# + colour + #")*"# + shade + #"\s*$"#
    /// Styles that are colour words themselves stay whole.
    private static let monochrome = #"black[- ]and[- ]white|monochrome|greyscale|grayscale"#

    static func forPainting(_ style: String) -> String {
        var t = style
        for pattern in [listed, single] {
            t = t.replacingOccurrences(of: pattern, with: "mood", options: [.regularExpression, .caseInsensitive])
        }
        return withoutColourItems(t)
    }

    private static func matches(_ text: String, _ pattern: String) -> Bool {
        text.range(of: pattern, options: [.regularExpression, .caseInsensitive]) != nil
    }

    /// Drops the colour items from each sentence's comma list, keeping the rest of the wording as written.
    private static func withoutColourItems(_ style: String) -> String {
        var out = ""
        var pieces: [String] = []          // items of the current sentence
        func flush(_ end: String) {
            var kept: [String] = []
            for raw in pieces {
                if matches(raw, monochrome) { kept.append(raw); continue }
                if matches(raw, colourItem) { continue }
                kept.append(raw.replacingOccurrences(of: colourTail, with: "", options: [.regularExpression, .caseInsensitive]))
            }
            if !kept.isEmpty || pieces.isEmpty {
                var sentence = kept.enumerated().map { i, item in
                    i == 0 ? item : " " + item.trimmingCharacters(in: .whitespaces)
                }.joined(separator: ",")
                if !out.isEmpty, !sentence.hasPrefix(" "), !sentence.isEmpty { sentence = " " + sentence.trimmingCharacters(in: .whitespaces) }
                out += sentence + end
            }
            pieces = []
        }
        var current = ""
        for ch in style {
            switch ch {
            case ",": pieces.append(current); current = ""
            case ".", ";", "!", "?":
                pieces.append(current); current = ""; flush(String(ch))
            default: current.append(ch)
            }
        }
        if !current.trimmingCharacters(in: .whitespaces).isEmpty || !pieces.isEmpty {
            pieces.append(current); flush("")
        }
        return String(out.drop { $0 == " " })
    }

    private static let colourWords = #"\b(?:"# + colourNames + #")(?:e?s)?\b"#

    /// True when the style names colours: a "palette of", or two or more colour words.
    static func namesColours(_ style: String) -> Bool {
        if style.range(of: #"\bpalette\s+of\b"#, options: [.regularExpression, .caseInsensitive]) != nil { return true }
        guard let re = try? NSRegularExpression(pattern: colourWords, options: .caseInsensitive) else { return false }
        return re.numberOfMatches(in: style, range: NSRange(style.startIndex..., in: style)) >= 2
    }
}
