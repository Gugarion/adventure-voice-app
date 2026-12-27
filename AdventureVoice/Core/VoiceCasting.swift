import Foundation

/// Which voice suits a new character: a woman gets a woman's voice, a man a man's, and someone old sounds a little
/// lower. Read from how the story says they sound and from how they look, since either may leave something out.
enum VoiceCasting {
    struct Option: Hashable {
        var id: String
        var label: String
        /// Nil when nothing says whose voice it is.
        var female: Bool?
        var british: Bool
    }

    /// The voice for a new character, or nil when none of these is known to fit. Of the fitting ones, one nobody
    /// has yet comes first, but a used voice of the right gender goes before a free one of the wrong gender.
    /// The same character always gets the same voice.
    static func pick(key: String, voice: String, look: String, from options: [Option], avoid: Set<String>) -> Option? {
        var fitting = options
        if let sex = sex(voice: voice, look: look) { fitting = fitting.filter { $0.female == (sex == .female) } }
        if has(#"\b(?:british|english\s+accent|scottish|irish|welsh|london|posh)\b"#, voice), fitting.contains(where: \.british) {
            fitting = fitting.filter(\.british)
        }
        let free = fitting.filter { !avoid.contains($0.id) }
        let pool = free.isEmpty ? fitting : free
        guard !pool.isEmpty else { return nil }
        let hash = key.unicodeScalars.reduce(5381) { ($0 &* 33 &+ Int($1.value)) & 0x7fffffff }
        return pool[hash % pool.count]
    }

    /// Old voices sit a little lower, children's a little higher.
    static func pitch(voice: String, look: String) -> Double {
        let facts = AdultLooks.facts(look: look, voice: voice)
        if facts.stage == .child || has(#"\b(?:high-pitched|squeak\w*|shrill)\b"#, voice) { return 1.08 }
        if (facts.age ?? 0) >= 60 || has(#"\b(?:elderly|deep|gravel\w*|[6-9]0s|(?:six|seven|eigh|nine)ties|aged(?!\s*:?\s*\d)|(?<!years?[\s-])old)\b"#, voice)
            || has(#"\belderly\b"#, look) { return 0.92 }
        return 1
    }

    /// What the voice designer is told of someone: who they are, then how the story says they sound. Nil while
    /// neither is known, so nobody gets a voice made from nothing.
    static func designText(voice: String, look: String) -> String? {
        let voice = voice.trimmingCharacters(in: .whitespacesAndNewlines)
        let facts = AdultLooks.facts(look: look, voice: voice), sex = sex(voice: voice, look: look)
        guard !voice.isEmpty || sex != nil || facts.age != nil else { return nil }
        if soundsFrail(voice: voice, look: look, facts) {
            let (who, whose) = sex == nil ? ("person", "Their") : sex == .female ? ("grandmother", "Her") : ("grandfather", "His")
            return "A very old, frail \(who) of ninety. \(whose) voice: " + frail + (voice.isEmpty ? "" : ". " + voice)
        }
        var who = ""
        if sex != nil || facts.age != nil {
            switch (sex, facts.stage) {
            case (.female?, .child?): who = "A girl"
            case (.male?, .child?): who = "A boy"
            case (nil, .child?): who = "A child"
            case (.female?, _): who = "A woman"
            case (.male?, _): who = "A man"
            default: who = "Someone"
            }
            // The designer knows human ages only: an elf of 130 isn't an old woman.
            if let age = facts.age, age < 75 || !has(longLived, look), age <= 100 { who += " of about \(age)" }
            if let build = first(#"\b[a-z]+(?:\s+and\s+[a-z]+)?\s+build\b"#, look) { who += ", " + build }
        }
        guard !voice.isEmpty else { return who + "." }
        let whose = sex == nil ? "The" : sex == .female ? "Her" : "His"
        return (who.isEmpty ? "" : who + ". ") + "\(whose) voice: \(voice)"
    }

    /// An age alone gave voices that were older but not elderly. Of six wordings tried (2026-12) only this one, with
    /// "of ninety" before it, was heard as an old woman both times.
    private static let frail = "weak, thin and creaky, trembling strongly on every long sound, short of breath, slow, with pauses"
    private static let longLived = #"\b(?:elf|elven|elvish|half-elf|dwarf|dwarven|gnome|halfling|fairy|faerie|fae|vampire|immortal|dragon\w*|orc|giant|goblin|troll|demon|angel|spirit|ghost|robot|android)\b"#

    /// Someone at the end of a human life, or called old in words, unless the story says they are hale or the story gives them a voice that is anything but.
    private static func soundsFrail(voice: String, look: String, _ facts: AdultLooks.Facts) -> Bool {
        guard facts.stage != .child,
              !has(#"\b(?:strong|booming|powerful|firm|loud|commanding|deep|rich|youthful|young|lively|brisk|smooth|resonant|thunder\w*)\b"#, voice) else { return false }
        let human = !has(longLived, look)
        guard let age = facts.age else { return has(#"\belderly\b"#, voice + " " + look) || (human && AdultLooks.readsOld(look)) }
        // With an age given, "elderly" may be said of somebody else: "a man of 30 in his elderly father's coat".
        if age >= 65, has(#"\belderly\b"#, voice + " " + look) { return true }
        return human && (80...100).contains(age) && !has(#"\b(?:muscular|athletic|burly|strapping|powerful|very fit)\b"#, look)
    }

    // MARK: Woman or man

    /// What the words for the voice call them, then what the look calls them. "She" or "he" goes before a title or a
    /// trade ("a wizard in grey, she carries a staff"). People they only have to do with don't count: "speaks softly
    /// to the girl", "his father's coat".
    static func sex(voice: String, look: String) -> AdultLooks.Sex? {
        let voice = withoutOthers(voice), look = withoutOthers(look)
        return named(voice, plainly) ?? named(look, plainly) ?? subject(look) ?? subject(voice)
            ?? named(voice, person) ?? named(look, person) ?? pronoun(look) ?? pronoun(voice)
    }

    private static let women = "woman|girl|lady|lass|queen|princess|duchess|countess|baroness|empress|priestess|sorceress|huntress|witch|matron|widow|nun|mother|grandmother|sister|daughter|aunt|wife"
    private static let men = "man|boy|gentleman|lad|king|prince|duke|baron|emperor|wizard|widower|monk|father|grandfather|brother|son|uncle|husband"
    private static let person = "(?:" + AdultLooks.grownPerson + "|" + women + "|" + men + ")"

    /// Leaves out other people: whoever something is done to or belongs to, who they sound like, and their relatives.
    private static func withoutOthers(_ text: String) -> String {
        let few = #"(?:[\w-]+\s+){0,2}"#
        let others = [
            #"\b"# + person + #"s?['’]s?(?!\w)"#,
            #"\b(?:to|for|with|towards?|at|about|from|beside|like|than|carr(?:y|ies|ying)|holds?|holding|protects?|guards?|of(?=\s+(?:the|her|his|their)\b))\s+(?:an?|the|her|his|their|another)\s+"# + few + person + #"\b"#,
            #"\b(?:her|his|their)\s+"# + few + person + #"\b"#,
        ]
        return others.reduce(text) { $0.replacingOccurrences(of: $1, with: " ", options: [.regularExpression, .caseInsensitive]) }
    }

    /// Words that only say woman or man, unlike a title or a trade.
    private static let plainly = "(?:" + AdultLooks.grownPerson + "|girl|lady|lass|boy|gentleman|lad)"

    /// "She" or "he" doing something.
    private static func subject(_ text: String) -> AdultLooks.Sex? {
        first(#"\b(?:she|he)\b"#, text).map { $0 == "she" ? .female : .male }
    }

    /// "Female" and "male" say it outright; otherwise the first of these words for a woman or a man.
    private static func named(_ text: String, _ words: String) -> AdultLooks.Sex? {
        if let word = first(#"\b(?:female|feminine|male|masculine)\b"#, text) { return word.hasPrefix("fem") ? .female : .male }
        guard let word = first(#"\b"# + words + #"\b(?!-made)"#, text) else { return nil }
        return word.hasSuffix("woman") || women.split(separator: "|").contains(Substring(word)) ? .female : .male
    }

    /// "She", "he", and "her" or "his" before something of their own: "to her" at the end is someone else.
    private static func pronoun(_ text: String) -> AdultLooks.Sex? {
        guard let word = first(#"\b(?:she|he|his|her(?=\s+(?!(?:and|or|but|when|while|if|as|in|on|at|with|because|only|alone|too)\b)[a-z]))\b"#, text) else { return nil }
        return word == "she" || word == "her" ? .female : .male
    }

    private static func has(_ pattern: String, _ text: String) -> Bool { first(pattern, text) != nil }

    private static func first(_ pattern: String, _ text: String) -> String? {
        text.range(of: pattern, options: [.regularExpression, .caseInsensitive]).map { text[$0].lowercased() }
    }
}
