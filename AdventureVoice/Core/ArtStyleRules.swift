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

    /// "Paperback cover art", "book cover", "poster": the painter makes a cover, with a made-up title in big
    /// letters and the picture cut into panels (a ship's reference sheet came out like that, 2026-12-09).
    private static let coverWords = #"\b(?:(?:paperback|pulp|book|novel|album|magazine|comic|movie|film)\s+)?cover\s+art(?:work)?\b|\b(?:paperback|pulp|book|novel|album|magazine|comic|movie|film)\s+covers?\b|\b(?:(?:movie|film|travel)\s+)?posters?(?:\s+art)?\b"#

    static func forPainting(_ style: String) -> String {
        var t = style
        for pattern in [listed, single] {
            t = t.replacingOccurrences(of: pattern, with: "mood", options: [.regularExpression, .caseInsensitive])
        }
        t = t.replacingOccurrences(of: coverWords, with: "illustration", options: [.regularExpression, .caseInsensitive])
        return withoutItems(t) { matches($0, colourItem) }
    }

    /// Light and air effects in the style ("dramatic rim lighting", "soft airbrushed haze") are wanted in scenes,
    /// but on a character sheet they became coloured glows, smoke and halos around every figure on the plain
    /// grey (PC test, Qwen Image Edit, 2026-12-09). Sheets get the style without those items, and without the
    /// subject items below.
    private static let effectWords = #"\b(?:light|lights|lighting|lit|backlit|backlight(?:ing)?|rim[- ]light(?:ing)?|glow\w*|haze|hazy|fog\w*|mist\w*|smoke|smoky|smokey|atmospher\w*|volumetric|bloom|flares?|sparkl\w*|auras?|halos?|rays|neon|shadows?|chiaroscuro|golden hour|sunset|sunrise|dusk|twilight|candle\w*|moonlit|moonlight|starlight|starlit|silhouett\w*)\b"#

    /// Things a style says the world is full of ("retro-futurist machinery with chunky panels and cabling") are
    /// subject matter, not a way of painting. On a character sheet there is no world to put them in, so the
    /// painter put them on the people: boxy tech packs and cable harnesses on nearly every back view, which
    /// scenes then copied from the sheet (build 56; PC test, Qwen Image Edit, 2026-12-10). Sheets get the style
    /// without those items; scenes and place sheets keep them.
    private static let subjectWords = #"\b(?:machine\w*|mechanical|mechs?|panel\w*|cabl\w*|wires?|wiring|pipes?|piping|tubes?|tubing|gears?|cogs?|clockwork|gadget\w*|gizmos?|tech|technology|devices?|contraptions?|hardware|engines?|vehicles?|(?:space|star|air)?ships?|spacecraft|robots?|droids?|cit(?:y|ies)|cityscapes?|buildings?|architecture|ruins?|landscapes?|scenery|skies|sky|planets?|forests?|castles?|interiors?)\b"#

    static func forSheets(_ style: String) -> String {
        let t = withoutItems(forPainting(style)) { matches($0, effectWords) || matches($0, subjectWords) }
        return t.trimmingCharacters(in: .whitespacesAndNewlines.union(.punctuationCharacters)).isEmpty ? "Painted illustration" : t
    }

    private static func matches(_ text: String, _ pattern: String) -> Bool {
        text.range(of: pattern, options: [.regularExpression, .caseInsensitive]) != nil
    }

    /// Drops the matching items from each sentence's comma list, keeping the rest of the wording as written.
    private static func withoutItems(_ style: String, dropping drop: (String) -> Bool) -> String {
        var out = ""
        var pieces: [String] = []          // items of the current sentence
        func flush(_ end: String) {
            var kept: [String] = []
            for raw in pieces {
                if matches(raw, monochrome) { kept.append(raw); continue }
                if drop(raw) { continue }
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
