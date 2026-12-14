import Foundation

/// Keeps writing out of the pictures. The picture models (Qwen Image Edit on the PC, FLUX.2 klein on the iPhone)
/// read prompts with a language model and draw any words they're handed: a quoted phrase is painted as lettering,
/// a name next to a figure becomes a label, and "character sheet" or "art book" brings captions and headings.
/// The negative prompt can't help, since both run at CFG 1, where it's ignored. So every prompt is cleaned here
/// and ends with one plain line saying the picture has no writing.
enum PictureWords {
    /// Last in every prompt.
    static let noWriting = "A purely visual image with no writing anywhere: no letters, words, names, numbers, labels, captions, titles, speech bubbles, signatures, logos or watermarks. Any signs, pages, maps or screens are blank or show only pictures."

    /// Words that put the phrase after them onto a surface ("a sign reading \"The Anchor\"").
    private static let cue = #"(?:,?\s*(?:that\s+|which\s+)?\b(?:reads?|reading|says?|saying|labell?ed|marked|inscribed|engraved|stamped|printed|painted|titled|entitled|spelling(?:\s+out)?|emblazoned|written)(?:\s+(?:with|in|on))?(?:\s+the\s+words?)?\s*:?\s*)"#
    /// The cues that only ever name what's written, so a name after them is the writing ("a map labelled Port
    /// of Saints"); "painted" or "marked" can be followed by ordinary words ("painted with Roman murals").
    private static let nameCue = #"(?:,?\s*(?:that\s+|which\s+)?\b(?:reads?|reading|labell?ed|inscribed|titled|entitled|named|spelling(?:\s+out)?)\s*:?\s*)"#
    private static let quoted = #"(?:"[^"]*"|“[^”]*”|„[^“”]*[“”]|«[^»]*»|'[^']{2,}'(?![a-z])|‘[^’]{2,}’)"#
    /// A name: capitalised words, maybe joined by "of", "the" or "and" ("The Gilded Gull", "Port of Saints").
    private static let name = #"(?:[A-Z][\w’'-]*(?:\s+(?:(?:of|the|and)\s+)?[A-Z][\w’'-]*)*)"#
    /// Someone speaking, and what they say written out after it without quotes ("shouts: Look out!").
    private static let speech = #"\b(shouts?|shouted|yells?|yelled|screams?|screamed|cries|cried|calls?(?:\s+out)?|called(?:\s+out)?|says?|said|whispers?|whispered|mutters?|muttered|asks?|asked|replies|replied|answers?|answered|exclaims?|exclaimed|roars?|roared|bellows?|bellowed|hisses|hissed|snaps?|snapped|growls?|growled)\b"#
    private static let signs = "sign|signboard|banner|plaque|placard|poster|nameplate|label|flag|crest|board"
    /// Things that carry writing. Even with every word gone the model letters them with nearby words
    /// ("WEATHER PLAHLE" on a weathered sign), so they're said to be blank, or to show only a picture.
    private static let surfaces = #"(?:sign(?:board|post)?|banner|plaque|placard|poster|nameplate|label|board|page|map|screen|scroll)s?"#
    /// Of those, the ones that can carry an emblem instead ("a tavern sign that shows only a painted gull").
    private static let emblemSurfaces = #"(?:sign(?:board)?|banner|plaque|placard|poster|board)"#
    /// Words in a place's name that aren't a picture ("the Drowned Man Inn": a man, not an inn).
    private static let notEmblems: Set<String> = ["inn", "tavern", "house", "hall", "company", "guild", "shop", "store",
                                                  "bank", "bar", "pub", "arms", "rest", "lodge", "the", "and", "of"]

    /// A picture for a sign, from the name it carried: its last word that's a thing ("The Gilded Gull": a gull).
    static func emblem(_ text: String) -> String? {
        let patterns = [cue + "(" + quoted + ")", nameCue + "(" + name + ")",
                        "(" + name + #")['’]s\s+(?:"# + signs + ")\\b", "\\b(?:" + signs + #")\s+(?:of|for|naming)\s+(?:the\s+)?("# + name + ")"]
        for (i, p) in patterns.enumerated() {
            // Names must be capitalised; only the quoted kind can be any case.
            guard let re = try? NSRegularExpression(pattern: p, options: i == 0 ? .caseInsensitive : []),
                  let m = re.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
                  let r = Range(m.range(at: 1), in: text) else { continue }
            let words = text[r].split { !$0.isLetter }.map { $0.lowercased() }
            if i == 0 && words.count < 2 { continue }     // a quoted slogan ("Freedom") isn't a name to picture
            if let w = words.last(where: { $0.count >= 3 && !notEmblems.contains($0) }) { return w }
        }
        return nil
    }

    /// A scene, look or style made safe to hand to the picture model. A model paints any words it's handed,
    /// quoted or not, so the words themselves go: whatever is quoted, what someone says ("Pip shouts Look out!"
    /// becomes "Pip shouts"), what a sign reads, and a name on a sign ("the Gilded Gull's sign" becomes "the
    /// sign"). Then signs, maps, pages and screens are said to be blank, or a sign shows the picture its name
    /// suggested. What's happening stays.
    static func clean(_ text: String) -> String {
        var t = text
        let picture = emblem(text)
        func swap(_ pattern: String, _ with: String, caseless: Bool = false) {
            t = t.replacingOccurrences(of: pattern, with: with, options: caseless ? [.regularExpression, .caseInsensitive] : .regularExpression)
        }
        // "a banner reading \"Freedom\"", "a sign reading The Gilded Gull" -> "a banner", "a sign"
        swap(cue + quoted, "", caseless: true)
        swap(nameCue + name, "")
        // "Pip shouts, \"Look out!\"" and "Pip shouts: Look out!" -> "Pip shouts"
        // The spoken words may have ended a sentence: a mark stands in, and becomes a full stop unless the
        // sentence carries on ("shouts Look out! from the dock" -> "shouts from the dock").
        let end = "\u{2063}"
        swap(speech + #"(\s*[:,]?\s*)"# + quoted + #"[.!?,]?"#, "$1" + end, caseless: true)
        swap(speech + #"\s*[:,]\s*[A-Z][^.!?]*[.!?]"#, "$1" + end)
        swap(speech + #"\s+[A-Z][^.!?]*[!?]"#, "$1" + end)     // "shouts Look out!", but not "asks Ben to hold the rope."
        swap(end + #"(?=\s+[a-z]|\s*[,;])"#, "")
        swap(end, ".")
        // Anything else in quotes is words to be painted: it goes.
        swap(quoted, "")
        // "the Gilded Gull's sign" -> "the sign"; "a sign for the Gilded Gull" -> "a sign"
        swap(#"\b(?:the\s+)?"# + name + #"['’]s\s+("# + signs + ")\\b", "the $1")
        swap("\\b(" + signs + #")\s+(?:of|for|naming)\s+(?:the\s+)?"# + name, "$1")
        for mark in ["\"", "“", "”", "„", "«", "»"] { t = t.replacingOccurrences(of: mark, with: "") }
        // The first sign shows the picture its name suggests; every other surface is blank.
        let shows = #"(?!\s+that\s+shows?\s+only)"#
        if let picture, let r = t.range(of: "\\b" + emblemSurfaces + "\\b" + shows, options: [.regularExpression, .caseInsensitive]) {
            t.insert(contentsOf: " that shows only a painted \(picture)", at: r.upperBound)
            // Wear-and-tear words right before it still get lettered onto it ("WEATHER…R"): they go.
            swap(#"\b(?:weathered|faded|worn|carved|painted|hand-painted|peeling|battered|cracked|rusted|rusty|chipped|scratched|scrawled|gilded|lettered|old-fashioned),?\s+(?=(?:[\w’'-]+\s+){0,2}"# + emblemSurfaces + #"\s+that\s+shows\s+only)"#, "", caseless: true)
            swap(#",\s+(?="# + emblemSurfaces + #"\s+that\s+shows\s+only)"#, " ", caseless: true)
        }
        let modifier = #"(?:(?!blank\b)(?![\w’'-]*['’]s\b)[\w’'-]+,?\s+)"#
        swap(#"\b(a|an|the)\s+("# + modifier + "{1,3}?)(" + surfaces + ")\\b" + shows, "$1 blank, $2$3", caseless: true)
        swap(#"\b(a|an|the)\s+("# + surfaces + ")\\b" + shows, "$1 blank $2", caseless: true)
        swap(#"(['’]s)\s+("# + surfaces + ")\\b" + shows, "$1 blank $2", caseless: true)   // "the tavern's blank sign"
        swap(#"\b([Aa])n blank\b"#, "$1 blank")
        swap(#"\s+([,.;:!?])"#, "$1")
        swap(#"([,;:])(?=[.!?])"#, "")
        swap(#"\s{2,}"#, " ")
        return t.trimmingCharacters(in: .whitespaces)
    }

    /// A finished prompt: cleaned, and ending with `noWriting`.
    static func ready(_ prompt: String) -> String {
        var t = clean(prompt)
        if !t.isEmpty, !t.hasSuffix(".") { t += "." }
        return t.isEmpty ? noWriting : t + " " + noWriting
    }

    /// A finished prompt with `style` as its very last sentence, after `noWriting` (the PC's new sheets).
    static func ready(_ prompt: String, styleLast style: String) -> String {
        let tail = clean(style)
        guard !tail.isEmpty else { return ready(prompt) }
        return ready(prompt) + " " + (tail.hasSuffix(".") ? tail : tail + ".")
    }
}
