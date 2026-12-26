import Foundation

/// Keeps grown-up characters grown up in pictures. The storyteller's scene line calls a nineteen-year-old "a small
/// winged girl", and the painter paints what it reads: a child, or, for someone without a reference picture, a tiny
/// fairy. So the picture's words are corrected here from the facts the story has about them: child words said of an
/// adult are replaced, an adult who may be taken for a child is said to be one, with an adult's face, height and
/// proportions, and someone in view without a picture gets a short description. Only the words for the painter
/// change, never the story's text. Children stay children, and whoever has a size of their own (a giant, someone a
/// foot tall) keeps it.
enum AdultLooks {
    enum Stage { case adult, child }
    enum Sex { case female, male }

    /// What the story says of someone, as far as it says it.
    struct Facts: Equatable {
        /// Nil for an animal, and when nothing tells.
        var stage: Stage?
        var age: Int?
        var sex: Sex?
        /// Young, or of an age nobody gave: the ones a painter makes into children.
        var isYoung = false
        /// Their own words give them a size.
        var hasSize = false
        var hasWings = false
    }

    struct Person {
        var key: String
        /// Everything their pictures say of them, their kind's shared look included.
        var look: String
        /// How they sound ("female, 40s, low and gravelly"), which often names what the look leaves out.
        var voice: String? = nil
        /// From the year they were born, when the story keeps one.
        var age: Int? = nil

        var facts: Facts { AdultLooks.facts(look: look, voice: voice, age: age) }
    }

    /// The one sentence about an adult's body, for sheets and scenes alike.
    static let proportions = "realistic adult proportions, about eight heads tall, long legs, hands in proportion"
    private static let ofTheirAge = "Natural proportions for their age, hands in proportion."

    /// The sentence about the body on a character sheet. A child's sheet used to ask for an adult's too.
    static func sheetProportions(look: String) -> String {
        if facts(look: look).stage == .child { return ofTheirAge }
        return proportions.prefix(1).uppercased() + proportions.dropFirst() + "."
    }

    // MARK: What is known

    static func facts(look: String, voice: String? = nil, age: Int? = nil) -> Facts {
        var f = Facts()
        f.hasSize = has(size, look)
        f.hasWings = has(#"\bwing(?:s|ed)\b"#, look)
        f.sex = sex(look) ?? voice.flatMap(sex)
        guard SheetSubject.firstSign(look) != .animal, !SheetSubject.hasAnimalBody(look) else { return f }
        let own = swap(someoneElsesChild, "", in: look)
        // How old they look is what's painted, whatever their years.
        let seems = first(#"\b(?:looks?|appears?|seems?)\s+(?:(?:to\s+be|like|about|around|no\s+(?:more|older)\s+than|an?|as)\s+)*("# + number + #"|child|toddler|kid)\b"#, own)
        f.age = seems.flatMap(value) ?? age ?? statedAge(own)
        if let seems, value(seems) == nil {
            f.stage = .child
        } else if let years = f.age {
            f.stage = years >= 18 ? .adult : .child
        } else if let word = first("(" + childWord + "|" + adultWord + ")", own) {
            f.stage = has("^" + childWord + "$", word) ? .child : .adult
        } else if let voice, has(#"\b(?:child|boy|girl|kid)\b"#, voice) {
            f.stage = .child
        } else if let voice, has("(?:" + adultWord + #"|\b[2-9]0s\b)"#, voice) {
            f.stage = .adult
        }
        f.isYoung = f.age.map { $0 < 30 } ?? (f.stage == .adult && has(#"\b(?:young|twenties|youthful)\b"#, own))
        return f
    }

    /// A number, or at least the decade ("early thirties", "middle-aged"), in the look, the voice or the story's record.
    static func ageIsKnown(_ p: Person) -> Bool {
        p.facts.age != nil || has(#"\b(?:(?:twen|thir|for|fif|six|seven|eigh|nine)ties|[2-9]0s|middle-aged|elderly)\b"#, p.look + " " + (p.voice ?? ""))
    }

    private static func sex(_ text: String) -> Sex? {
        guard let word = first(#"\b(female|woman|girl|lady|lass|she|her|male|man|boy|gentleman|lad|he|his)\b"#, text)?.lowercased() else { return nil }
        return ["female", "woman", "girl", "lady", "lass", "she", "her"].contains(word) ? .female : .male
    }

    /// "Nineteen. Slight build.", "young man, 19", "a woman of sixty", "a nineteen-year-old sailor", "Early twenties".
    private static func statedAge(_ look: String) -> Int? {
        let about = #"(?:(?:aged?|about|around|roughly|nearly|almost|barely|just|only|some|over)\s*:?\s+)*"#
        let patterns = [
            #"(?:^|[.,;:(]\s*)"# + about + "(" + number + #")(?:\s+(?:years?(?:\s+old)?|summers|winters)|[\s-]years?[\s-]old)?\s*(?=[.,;)]|$)"#,
            #"\b(?:aged?:?|(?:man|woman|person|human|adult|boy|girl|child)\s+of)\s+"# + about + "(" + number + #")(?![\w-])"#,
            "\\b(" + number + #")[\s-]years?[\s-]old(?=\s*(?:[.,;)]|$)|\s+(?:[\w'’-]+\s+){0,3}(?:"# + people + #")\b)"#,
        ]
        for p in patterns { if let n = first(p, look).flatMap(value) { return n } }
        return nil
    }

    private static let units = ["one", "two", "three", "four", "five", "six", "seven", "eight", "nine", "ten", "eleven", "twelve", "thirteen",
                                "fourteen", "fifteen", "sixteen", "seventeen", "eighteen", "nineteen"]
    private static let tens = ["twenty", "thirty", "forty", "fifty", "sixty", "seventy", "eighty", "ninety"]
    /// Longest first, or "six" would be read in "sixteen".
    private static let number = #"(?:\d{1,4}|(?:"# + tens.joined(separator: "|") + #")(?:[\s-](?:"# + units.prefix(9).joined(separator: "|")
        + "))?|" + units.reversed().joined(separator: "|") + #"|(?:an?\s+|several\s+)?(?:hundreds?|thousands?|centuries))"#

    private static func value(_ text: String) -> Int? {
        let words = text.lowercased().split { !$0.isLetter && !$0.isNumber }.map(String.init)
        if let n = words.first.flatMap(Int.init) { return n }
        if words.contains(where: { $0.hasPrefix("hundred") || $0.hasPrefix("thousand") || $0 == "centuries" }) { return 100 }
        var n = 0
        for w in words {
            if let i = tens.firstIndex(of: w) { n += (i + 2) * 10 } else if let i = units.firstIndex(of: w) { n += i + 1 } else { return nil }
        }
        return n > 0 ? n : nil
    }

    private static let childNoun = "girl|boy|child|kid|lad|lass|toddler|infant|teenager|teen|youngster|urchin|waif"
    private static let childWord = #"\b(?:"# + childNoun + #"|baby|adolescent|preteen)\b(?!['’]s)"#
    private static let adultWord = #"\b(?:(?:[a-z]+)?(?:woman|man)|adult|lady|elderly|elder|middle-aged|(?:twen|thir|for|fif|six|seven|eigh|nine)ties)\b"#
    private static let people = childNoun + "|(?:[a-z]+)?(?:woman|man)|lady|person|captain|courier|sailor|deckhand|warrior|knight|soldier|guard|mage|wizard|witch|priest|priestess|merchant|healer|pilot|hunter|archer|thief|scholar|servant"
    /// "with a child on her hip", "the boy's mother" is somebody else.
    private static let someoneElsesChild = #"\b(?:with|carr(?:y|ies|ying)|holds?|holding|beside|mother|father)\s+(?:of\s+)?(?:an?|the|her|his|two|three)\s+(?:[\w-]+\s+){0,2}(?:"# + childNoun + #"|children|baby)\b"#

    /// A height, a comparison or a kind that isn't as tall as people are.
    private static let size = [
        #"\b(?:\d+(?:[.,]\d+)?|one|two|three|four|five|six|seven|eight|nine|ten|twelve|an?|half\s+an?)[\s-]*(?:cm|centimet\w+|inch(?:es)?|feet|foot|ft|met(?:er|re)s?|hands?)(?:[\s-]+\w+)?[\s-]+(?:tall|high)"#,
        #"\b\d+(?:[.,]\d+)?\s*(?:cm|ft|feet|inches)\b"#,
        #"\b(?:thumb|palm|hand|finger|doll|cat|bird|child|pocket|fist|knee|waist)[\s-]*(?:sized?|high|tall)\b(?!\s+(?:[\w-]+\s+){0,2}(?:boots?|socks?|stockings?|gaiters))"#,
        #"\b(?:the\s+)?(?:size|height)\s+of\b|\b(?:half|twice)\s+(?:as\s+tall|the\s+(?:size|height)|(?:human|a\s+(?:man|human)['’]s)\s+(?:size|height))|\btiny\s+(?:people|folk|fey|fairy|creature|being|person|body|as|winged)"#,
        #"\b(?:dwar(?:f|ves|ven|fish)|halflings?|gnom(?:e|es|ish)|goblins?|kobolds?|pixies?|fair(?:y|ies)|faer(?:y|ies)|sprites?|imps?|leprechauns?|brownies|giants?|giantess|ogres?|trolls?|gigantic)\b"#,
    ].joined(separator: "|")

    // MARK: How they're described

    /// "an adult woman of 19, with a grown-up face, as tall as other adults, realistic adult ..." for an adult the painter
    /// may take for a child: a young or winged one, or one the storyteller called a child. Nil for everyone else, whose
    /// tested wording stays as it is.
    static func clause(_ f: Facts, calledChild: Bool = false) -> String? {
        guard f.stage == .adult, f.isYoung || f.hasWings || calledChild else { return nil }
        let noun = f.sex == .female ? "woman" : f.sex == .male ? "man" : "person"
        let age = f.age.map { $0 < 100 ? " of \($0)" : "" } ?? ""
        return "an adult \(noun)\(age) with a grown-up face" + (f.hasSize ? "" : grownBody)
    }

    /// Without a size in their own words, an adult is as big as a human, wings or not.
    private static let grownBody = ", human-sized and as tall as other adults, " + proportions

    /// Without the sentence about the body, for a painter that reads only so much.
    static func shortened(_ text: String) -> String { text.replacingOccurrences(of: grownBody, with: ", human-sized") }

    /// A look for a scene or a sheet, with `clause` in front. A small build makes a child of an adult: they're petite.
    static func look(_ look: String, facts f: Facts, calledChild: Bool = false) -> String {
        guard let clause = clause(f, calledChild: calledChild) else { return look }
        let body = f.hasSize ? look : swap(#"\b([Ss])mall(,?\s+(?:(?!and\b)[\w-]+,?\s+){0,2}(?:build|frame|body|stature|figure)\b)"#, "petite$2", in: look, caseless: false)
            .replacingOccurrences(of: ". petite", with: ". Petite")
        let start = clause.prefix(1).uppercased() + clause.dropFirst() + "."
        return body.isEmpty ? start : start + " " + body.prefix(1).uppercased() + body.dropFirst()
    }

    /// The same for a sheet, whose layout already says the proportions.
    static func sheetLook(_ look: String, facts known: Facts? = nil) -> String {
        let f = known ?? facts(look: look)
        guard clause(f) != nil else { return look }
        return self.look(look, facts: f).replacingOccurrences(of: grownBody, with: f.hasWings ? ", human-sized" : "")
    }

    // MARK: The scene line

    struct Scene: Equatable {
        /// The scene line with the adults called adults, marks kept.
        var text: String
        /// The keys of the adults it called children.
        var calledChildren: Set<String> = []
        /// The words that stand for each person in view ("winged young woman"), as far as they could be told.
        var words: [String: String] = [:]
        /// It speaks of someone who couldn't be told to be anyone in view.
        var hasStrangers = false
    }

    /// A noun phrase about one person: "a small winged girl with grey wings".
    private static let phrase = #"\b(an?|the|another|this|that)\s+((?:(?!(?:an?|the|and|or|of|in|on|at|with|to|by|from|who|whose|her|his|their|near|over|as|while|is|are)\b)[\w'’-]+,?\s+){0,5}?)("#
        + people + #")\b(?!-)"#

    /// `people`: everyone from the visual guide who is in view, children too.
    static func scene(_ text: String, people cast: [Person]) -> Scene {
        var out = Scene(text: text)
        let known = cast.map { (person: $0, facts: $0.facts) }
        let whole = NSRange(text.startIndex..., in: text)
        guard !known.isEmpty, let re = try? NSRegularExpression(pattern: phrase, options: .caseInsensitive) else { return out }
        let marked = Set(known.map(\.person.key).filter { has("@" + NSRegularExpression.escapedPattern(for: $0) + #"(?![\w-])"#, text) })
        struct Found { var range: Range<String.Index>; var article, adjectives, noun: String; var key: String?; var isChild: Bool }
        var found: [Found] = re.matches(in: text, range: whole).compactMap { m in
            guard let r = Range(m.range, in: text), let a = Range(m.range(at: 1), in: text), let n = Range(m.range(at: 3), in: text) else { return nil }
            let adjectives = Range(m.range(at: 2), in: text).map { String(text[$0]) } ?? ""
            let noun = String(text[n])
            let after = String(text[r.upperBound...])
            var key = markAfter(after, keys: marked)
            if key == nil {
                // Nobody marked: the one in view whom the words fit best, and never one marked elsewhere.
                let window = adjectives + " " + noun, more = tail(after)
                let fits = known.filter { !marked.contains($0.person.key) && $0.facts.stage != nil }.compactMap { k -> (key: String, score: Int, facts: Facts)? in
                    if let s = sex(noun), let own = k.facts.sex, s != own { return nil }
                    guard let score = likeness(window + " " + more, k.person.look), score > 0 else { return nil }
                    return (k.person.key, score, k.facts)
                }
                let best = fits.map(\.score).max() ?? 0
                let top = fits.filter { $0.score == best }
                // Called a child, it's rather the younger one; and with a real child as likely, it's the child.
                key = (top.first { $0.facts.stage == .child } ?? top.min { ($0.facts.age ?? 40) < ($1.facts.age ?? 40) })?.key
            }
            return Found(range: r, article: String(text[a]), adjectives: adjectives, noun: noun, key: key, isChild: has("^(?:" + childNoun + ")$", noun))
        }
        // "the boy's hands" after "a tired young archer @corin": him, unless there's a child it could be.
        for i in found.indices where found[i].isChild && found[i].key == nil && found[i].article.lowercased() == "the" {
            let s = sex(found[i].noun)
            func agrees(_ other: Sex?) -> Bool { s == nil || other == nil || s == other }
            let aChild = known.contains { $0.facts.stage != .adult && agrees($0.facts.sex) }
                || found.contains { $0.isChild && $0.key == nil && $0.article.lowercased() != "the" && agrees(sex($0.noun)) }
            guard !aChild else { continue }
            let them = known.filter { marked.contains($0.person.key) && agrees($0.facts.sex) }
            found[i].key = (them.filter(\.facts.isYoung).first ?? (them.count == 1 ? them[0] : nil))?.person.key
        }
        out.hasStrangers = found.contains { $0.key == nil }
        for f in found.reversed() {
            guard let key = f.key, let facts = known.first(where: { $0.person.key == key })?.facts else { continue }
            guard facts.stage == .adult else { out.words[key] = out.words[key] ?? f.adjectives + f.noun; continue }
            var adjectives = f.adjectives, noun = f.noun
            if !facts.hasSize { adjectives = swap(#"\b(?:small|little|tiny|childlike|diminutive)\b,?\s*"#, "", in: adjectives) }
            if f.isChild {
                adjectives = swap(#"\byoung\b,?\s*"#, "", in: adjectives)
                noun = grownNoun(f.noun, facts)
                out.calledChildren.insert(key)
            }
            // The first of someone's phrases is the one that introduces them.
            out.words[key] = adjectives + noun
            guard adjectives != f.adjectives || noun != f.noun else { continue }
            var article = f.article
            if ["a", "an"].contains(article.lowercased()) {
                let vowel = "aeiou".contains((adjectives + noun).lowercased().first ?? "x")
                article = String(article.prefix(1)) + (vowel ? "n" : "")
            }
            out.text.replaceSubrange(f.range, with: article + " " + adjectives + noun)
        }
        return out
    }

    /// Someone in view without a reference picture, in a few words, so the painter doesn't make them up. `words` is
    /// how the scene names them; without it the scene doesn't show them, and a description would add a stranger.
    static func bystander(_ p: Person, words: String?, calledChild: Bool) -> String? {
        guard let words else { return nil }
        let f = p.facts
        guard f.stage != nil else { return nil }
        let own = look(p.look, facts: f, calledChild: calledChild)
        let clause = clause(f, calledChild: calledChild).map { $0 + ". " } ?? ""
        let rest = clause.isEmpty ? own : String(own.dropFirst(clause.count))
        let about = f.stage == .child ? "a child. " : clause
        let text = "The \(words) is \(about.isEmpty ? "described so: " : about)\(shortLook(rest))"
        return text.hasSuffix(".") ? text : text + "."
    }

    /// The parts of a look that tell people apart from some way off, at most about thirty words.
    private static func shortLook(_ look: String) -> String {
        var out: [String] = [], words = 0
        for s in SceneShotRules.sentences(look) where has(#"\b(?:hair\w*|skin|beard\w*|wing\w*|feather\w*|horn\w*|tail|crest|build|coat|cloak|robes?|dress|armou?r|tunic|smock|shirt|breastplate|uniform)\b"#, s) {
            let count = s.split(separator: " ").count
            if words > 0, words + count > 30 { break }
            words += count
            out.append(s)
        }
        return out.joined(separator: " ")
    }

    private static func grownNoun(_ word: String, _ f: Facts) -> String {
        let noun = switch f.sex ?? sex(word) {
        case .female: "woman"
        case .male: "man"
        case nil: "adult"
        }
        return f.isYoung || f.age == nil ? "young " + noun : noun
    }

    /// The key marked right after a phrase, with at most a few words of its own in between ("the boy in the red
    /// cap @pip") and nobody else.
    private static func markAfter(_ after: String, keys: Set<String>) -> String? {
        guard let hit = first(#"^((?:\s+(?:with|in|of|from)(?:\s+(?!(?:"# + people + #")\b)[\w'’-]+){1,6}?)?\s*@[\w-]+)"#, after),
              let at = hit.lastIndex(of: "@") else { return nil }
        let key = hit[hit.index(after: at)...].lowercased()
        return keys.first { $0.lowercased() == key }
    }

    /// What follows a phrase and still belongs to it: "with folded grey wings".
    private static func tail(_ after: String) -> String {
        first(#"^\s+(with(?:\s+(?!(?:who|while|as|and|is|are|"# + people + #")\b)[\w'’-]+){1,7})"#, after) ?? ""
    }

    // MARK: Telling who is meant

    private static let features = ["wing", "feather", "crest", "horn", "antler", "tail", "tusk", "scale", "fur", "freckle", "beard", "hair", "eye"]
    private static let colours: Set<String> = ["red", "black", "white", "brown", "blond", "blonde", "golden", "gold", "silver", "grey", "gray", "green", "blue",
                                               "cream", "copper", "auburn", "violet", "purple", "pink", "amber", "hazel", "bronze", "yellow", "orange"]

    /// How well the words of a scene fit a look, by what shows on the body: one for each feature that is there, and
    /// one for each colour of it that agrees. Nil when they speak of something the look hasn't got, or in other colours.
    private static func likeness(_ words: String, _ look: String) -> Int? {
        func tokens(_ t: String) -> [String] { t.lowercased().split { !$0.isLetter }.map(String.init) }
        func feature(_ t: String) -> String? { features.first { [$0, $0 + "s", $0 + "ed", $0 + "red"].contains(t) } }
        let said = tokens(words), looks = SceneShotRules.sentences(look.replacingOccurrences(of: ";", with: ".")).map(tokens)
        var score = 0
        for (i, word) in said.enumerated() {
            guard let f = feature(word) else { continue }
            let there = looks.filter { $0.contains { feature($0) == f } }
            guard !there.isEmpty else { if f == "hair" || f == "eye" { continue } else { return nil } }
            let named = Set(said[max(0, i - 3)..<i]).intersection(colours)
            let own = Set(there.joined()).intersection(colours)
            if !named.isEmpty, !own.isEmpty {
                guard !named.isDisjoint(with: own) else { return nil }
                score += 1 + named.intersection(own).count
            } else if f != "hair", f != "eye" {
                score += 1
            }
        }
        return score
    }

    // MARK: Helpers

    private static func has(_ pattern: String, _ text: String) -> Bool {
        text.range(of: pattern, options: [.regularExpression, .caseInsensitive]) != nil
    }

    private static func swap(_ pattern: String, _ with: String, in text: String, caseless: Bool = true) -> String {
        text.replacingOccurrences(of: pattern, with: with, options: caseless ? [.regularExpression, .caseInsensitive] : .regularExpression)
    }

    /// The first group of the first match.
    private static func first(_ pattern: String, _ text: String) -> String? {
        guard let re = try? NSRegularExpression(pattern: pattern, options: .caseInsensitive),
              let m = re.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
              let r = Range(m.range(at: 1), in: text) else { return nil }
        return String(text[r])
    }
}
