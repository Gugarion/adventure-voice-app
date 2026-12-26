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
        /// The age comes from the app or a shared file, or the storyteller keeps the true one hidden: nobody who
        /// plays has stated it. It can only make someone less surely an adult.
        var ageGuessed = false

        var facts: Facts { AdultLooks.facts(look: look, voice: voice, age: age) }
    }

    /// The one sentence about an adult's body, for sheets and scenes alike.
    static let proportions = "realistic adult proportions, about eight heads tall, long legs, hands in proportion"
    private static let ofTheirAge = "Natural proportions for their age, hands in proportion."
    private static let ofTheirSize = "Realistic adult proportions for someone of their size, head and hands in proportion."

    /// The sentence about the body on a character sheet: an adult's only for someone the story makes an adult.
    /// `known`: what the story knows of them, where a look alone may not name the age.
    static func sheetProportions(look: String, facts known: Facts? = nil) -> String {
        let f = known ?? facts(look: look)
        guard f.stage == .adult else { return ofTheirAge }
        if f.hasSize { return ofTheirSize }
        return proportions.prefix(1).uppercased() + proportions.dropFirst() + "."
    }

    // MARK: What is known

    static func facts(look: String, voice: String? = nil, age: Int? = nil) -> Facts {
        var f = Facts()
        f.hasSize = hasOwnSize(look)
        f.hasWings = has(#"\bwing(?:s|ed)\b"#, look)
        f.sex = sex(look) ?? voice.flatMap(sex)
        guard SheetSubject.firstSign(look) != .animal, !SheetSubject.hasAnimalBody(look) else { return f }
        let own = swap(someoneElsesChild, "", in: look)
        let seems = apparentAges(own), stated = statedAges(own)
        // Any age under 18, in years or in looks, makes a child. Otherwise how old they look is what's painted.
        f.age = (seems.ages + stated + [age].compactMap { $0 }).filter { $0 < 18 }.min() ?? seems.ages.first ?? age ?? stated.first
        if seems.likeAChild {
            f.stage = .child
        } else if let years = f.age {
            f.stage = years >= 18 ? .adult : .child
        } else if has(childWord, own) {
            f.stage = .child
        } else if has(adultWord, own) || has(decade, own) {
            f.stage = .adult
        } else if let voice, has(#"\b(?:child|boy|girl|kid)\b"#, voice) {
            f.stage = .child
        } else if let voice, has(adultWord, voice) || has(anyDecade, voice) {
            f.stage = .adult
        }
        f.isYoung = f.age.map { $0 < 30 } ?? (f.stage == .adult && has(#"\b(?:young|twenties|youthful)\b"#, own))
        return f
    }

    /// A number, or at least the decade ("early thirties", "middle-aged"), in the look, the voice or the story's record.
    static func ageIsKnown(_ p: Person) -> Bool {
        p.facts.age != nil || has(decade + #"|\b(?:middle-aged|elderly)\b"#, p.look) || p.voice.map { has(anyDecade + #"|\b(?:middle-aged|elderly)\b"#, $0) } == true
    }

    /// "An old, bearded man", "a woman, very old, in grey", "a grandmother", "a village elder": no number, but nobody of
    /// thirty. Only the first person named counts, so not "a man beside an old woman", nor "19 years old. Woman."
    static func readsOld(_ look: String) -> Bool {
        let elder = #"crone|hag|granny|grandma|grandpa|grandmother|grandfather|elder(?!\s+(?:sister|brother|son|daughter|sibling|tree|wood|berr\w+)\b)"#
        guard let first = look.range(of: #"\b(?:"# + people + "|" + elder + #")\b(?!['’]s)"#, options: [.regularExpression, .caseInsensitive]) else { return false }
        let old = #"(?:old|aged(?!\s*:?\s*\d)|ageing|aging|ancient|wizened)"#
        if has(#"^(?:"# + elder + #")$"#, String(look[first])) { return true }
        // The words right in front of them, as far as they belong to them, or right after: ", very old,".
        let front = String(look[..<first.lowerBound].suffix(80)), after = String(look[first.upperBound...].prefix(40))
        return has(#"(?:^|[.;:(]\s*|\b(?:an?|the|this|that|is|very)\s+|,\s*)"# + old + #"(?:,?\s+(?!(?:an?|the|with|and|of|in|on|who|her|his|their|by|to|from|beside)\b)[\w-]+){0,3},?\s+$"#, front)
            || has(#"\b(?:an?|the|this|that)\s+(?:(?!(?:with|of|in|on|who|her|his|their|by|to|from|beside|years?)\b)[\w'’-]+,?\s+){1,3}"# + old + #"(?:,?\s+(?!(?:an?|the|with|of|in|on|who|her|his|their|by|to|from|beside)\b)[\w-]+){0,2},?\s+$"#, front)
            || has(#"^,?\s*(?:is\s+|who\s+is\s+)?(?:(?:very|quite|extremely)\s+)?"# + old + #"\s*(?:[,.;]|$)"#, after)
    }

    /// Surely an adult: someone stated an age of 18 or more, and nothing in the look is childlike.
    static func isKnownAdult(_ p: Person) -> Bool {
        p.facts.stage == .adult && ageIsKnown(p) && !p.ageGuessed && !IntimateSceneRules.isChildlike(p.look)
    }

    private static let decadeName = #"(?:(?:twen|thir|for|fif|six|seven|eigh|nine)ties|[2-9]0s)\b"#
    private static let anyDecade = #"\b"# + decadeName
    /// Said of a person: "early thirties", "in her forties", "50s" on its own. Not "a twenties flapper dress".
    private static let decade = #"(?:\b(?:early|mid|middle|late)[\s-]+(?:(?:to|or)[\s-]+(?:mid|late)[\s-]+)?|\bin\s+(?:his|her|their)\s+)"# + decadeName
        + #"|(?:^|[.,;:(]\s*)"# + decadeName + #"(?=\s*(?:[.,;)]|$))"#

    private static func sex(_ text: String) -> Sex? {
        guard let word = first(#"\b(female|woman|girl|lady|lass|she|her|male|man|boy|gentleman|lad|he|his)\b"#, text)?.lowercased() else { return nil }
        return ["female", "woman", "girl", "lady", "lass", "she", "her"].contains(word) ? .female : .male
    }

    private static let about = #"(?:(?:aged?|about|around|roughly|nearly|almost|not\s+(?:yet|quite)|(?:just\s+)?(?:under|short\s+of)|younger\s+than|barely|just|only|some|over|maybe|perhaps)\s*:?\s+)*"#
    /// "Almost eighteen" is seventeen.
    private static let notYet = #"\b(?:nearly|almost|not\s+(?:yet|quite)|under|short\s+of|younger\s+than)\b"#
    /// "Blind since the age of nine" is how old they were then.
    private static let backThen = #"\b(?:since|from|at|until|before|after|when)\s+(?:(?:the|he|she|they|was|were|an?|of|age|aged|only|just|about|child|boy|girl)\s+)+"# + number + #"(?![\w-])"#

    /// "Nineteen. Slight build.", "young man, 19", "a woman of sixty", "a nineteen-year-old sailor", "Early twenties".
    private static func statedAges(_ look: String) -> [Int] {
        // The four-year-old on somebody's hip is somebody else.
        let other = #"\b(?:with|carr(?:y|ies|ying)|holds?|holding|beside|mother|father)\s+(?:of\s+)?(?:an?|the|her|his)\s+(?:[\w-]+\s+){0,2}"# + number + #"[\s-]year[\s-]old\b"#
        let text = swap(other, "", in: swap(backThen, "", in: look))
        let years = #"\b(?:years?|summers|winters|old|century|centuries)\b"#
        let alone = #"(?:^|[.,;(]\s*|\b(?:appearance|looks?|build|body)\s*:\s*)"# + about + "(" + number + #")(?:\s+(?:years?(?:\s+old)?|summers|winters)|[\s-]years?[\s-]old)?\s*(?=[.,;)]|$)"#
        let named = #"\b(?:aged?:?|(?:man|woman|person|human|adult|boy|girl|child|lad|lass)\s+of)\s+"# + about + "(" + number + #")(?![\w-])(?:\s+years?\b)?"#
        let yearsOld = "\\b" + about + "(" + number + #")[\s-]years?[\s-]old(?=\s*(?:[.,;)]|$)|\s+(?:[\w'’-]+\s+){0,3}(?:"# + people + #")\b)"#
        // "A freckled fourteen-year-old", "a fourteen-year-old apprentice": whatever they are, wherever it stands. Not a
        // ten-year-old scar, nor "a ten-year-old's coat".
        let bare = #"(?<![\w.,-])(?<!hundred and )"# + "(" + number + #")[\s-]year[\s-]old\b(?!['’]s)(?!"# + gap + #"\s+(?:"# + things + #")\b)"#
        let young = all(bare, text).compactMap { value($0.group) }.filter { $0 < 18 }
        return young + [alone, named, yearsOld].flatMap { p in
            all(p, text).compactMap { hit -> Int? in
                guard let n = value(hit.group) else { return nil }
                // A year ("1912") or a count ("hundreds") isn't an age unless it says so.
                let digits = hit.group.contains(where: \.isNumber)
                guard has(years, hit.whole) || (digits ? n <= 120 : n < 100 || p == named) else { return nil }
                return has(notYet, hit.whole) ? n - 1 : n
            }
        }
    }

    /// What has an age of its own, and the few words that may stand before it: "a ten-year-old leather coat".
    private static let things = "scars?|burns?|brands?|wounds?|injur(?:y|ies)|tattoos?|limp|coats?|cloaks?|capes?|jackets?|dress|gowns?|robes?|shirts?|tunics?|uniforms?|suits?|hats?|caps?|scar(?:f|ves)|boots?|shoes?|gloves?|belts?|bags?|satchels?|armou?r|swords?|blades?|knife|knives|dagger|axe|bow|staff|shield|rifle|pistol|gun|rings?|necklaces?|pendants?|locket|amulet|watch|glasses|books?|pipe|bottles?|wine|whisky|whiskey|ship|boat|car|truck|horse|mare|pony|mule|dog|cat|grudge|debt|war|feud|secret|beard|braids?|prosthetic"
    private static let gap = #"(?:\s+(?!(?:with|in|and|who|whose|wearing|of|has|on|holding|carrying|is)\b)[\w'’-]+){0,2}"#

    /// "looks about ten", "seems like a child".
    private static func apparentAges(_ look: String) -> (ages: [Int], likeAChild: Bool) {
        let p = #"\b(?:looks?|appears?|seems?)\s+(?:(?:to\s+be|like|no\s+(?:more|older)\s+than|an?|as)\s+|"# + about.dropFirst(3).dropLast(2) + ")*(" + number + #"|child|toddler|kid)\b"#
        let hits = all(p, look)
        return (hits.compactMap { h in value(h.group).map { has(notYet, h.whole) ? $0 - 1 : $0 } }, hits.contains { value($0.group) == nil })
    }

    private static let units = ["one", "two", "three", "four", "five", "six", "seven", "eight", "nine", "ten", "eleven", "twelve", "thirteen",
                                "fourteen", "fifteen", "sixteen", "seventeen", "eighteen", "nineteen"]
    private static let tens = ["twenty", "thirty", "forty", "fifty", "sixty", "seventy", "eighty", "ninety"]
    /// Longest first, or "six" would be read in "sixteen".
    private static let number = #"(?:(?:(?:an?|several|many|\d+|"# + (units.reversed() + tens).joined(separator: "|") + #")\s+)?(?:hundreds?|thousands?|century|centuries)|\d{1,4}|(?:"# + tens.joined(separator: "|") + #")(?:[\s-](?:"# + units.prefix(9).joined(separator: "|")
        + "))?|" + units.reversed().joined(separator: "|") + ")"

    private static func value(_ text: String) -> Int? {
        let words = text.lowercased().split { !$0.isLetter && !$0.isNumber }.map(String.init)
        if words.contains(where: { $0.hasPrefix("hundred") || $0.hasPrefix("thousand") || $0.hasPrefix("centur") }) { return 100 }
        if let n = words.first.flatMap(Int.init) { return n }
        var n = 0
        for w in words {
            if let i = tens.firstIndex(of: w) { n += (i + 2) * 10 } else if let i = units.firstIndex(of: w) { n += i + 1 } else { return nil }
        }
        return n > 0 ? n : nil
    }

    private static let childNoun = "girl|boy|child|kid|lad|lass|toddler|infant|teenager|teen|youngster|urchin|waif"
    /// Not kid gloves, a baby blue coat or a sea urchin.
    private static let childWord = #"\b(?!(?<=sea[ -])urchin)(?:"# + childNoun + #"|baby|adolescent|preteen|teenaged?|school(?:girl|boy|child))\b(?!['’]s|[\s-]+(?:gloves?|leather|boots|blue|pink)\b)"#
    /// Written out: "human" and "German" say nothing of an age.
    static let grownPerson = "(?:fisher|noble|boat|hunts|swords|crafts|trades|clans|watch|guards|horse|gentle|police|fire|spokes|states|business)?(?:woman|man)"
    private static let adultWord = #"\b(?:"# + grownPerson + #"|adult|lady|elderly|elder|middle-aged)\b"#
    private static let people = childNoun + "|" + grownPerson + "|lady|person|captain|courier|sailor|deckhand|warrior|knight|soldier|guard|mage|wizard|witch|priest|priestess|merchant|healer|pilot|hunter|archer|thief|scholar|servant"
    /// "with a child on her hip", "the boy's mother" is somebody else.
    private static let someoneElsesChild = #"\b(?:with|carr(?:y|ies|ying)|holds?|holding|beside|mother|father)\s+(?:of\s+)?(?:an?|the|her|his|two|three)\s+(?:[\w-]+\s+){0,2}(?:"# + childNoun + #"|children|baby)\b(?:(?:\s*,|\s+aged?|\s+of)\s+(?:"# + number + #")(?![\w-]))?"#

    /// A comparison or a kind that isn't as tall as people are; about the body, not "a pendant the size of a coin".
    private static let size = [
        #"\b(?:thumb|palm|hand|finger|doll|cat|bird|child|pocket|fist|knee|waist)[\s-]*(?:sized?|high|tall)\b(?=\s*(?:[.,;)]|$)|\s+(?:to|with|and|who)\b|\s+(?:[\w-]+\s+){0,3}(?:"# + people + #"|people|folk|fey|creature|being|fairy|pixie|sprite)\b)"#,
        #"(?:^|[.;]\s*|\b(?:"# + people + #"|creature|being|is|stands|standing)\s+)(?:(?:about|only|barely|roughly|just|no\s+(?:more|bigger|larger|taller)\s+than)\s+)*(?:the\s+)?(?:size|height)\s+of\b"#,
        #"\b(?:half|twice)\s+(?:as\s+tall|the\s+(?:size|height)|(?:human|a\s+(?:man|human)['’]s)\s+(?:size|height))|\btiny\s+(?:people|folk|fey|fairy|creature|being|person|body|as|winged)"#,
        #"\b(?:dwar(?:f|ves|ven|fish)|halflings?|gnom(?:e|es|ish)|goblins?|kobolds?|pix(?:ie|ies)(?!['’]?s?[\s-]+(?:cut|crop|hair\w*))|fair(?:y|ies)(?![\s-]+tale)|faer(?:y|ies)|sprites?|imps?|leprechauns?|brownies|giants?|giantess|ogres?|trolls?|gigantic)\b"#,
    ].joined(separator: "|")

    private static let count = #"\d+(?:[.,]\d+)?|"# + units.prefix(12).reversed().joined(separator: "|")
    private static let height = "(" + count + #"|half\s+an?|an?)[\s-]*(cm|centimet\w+|inch(?:es)?|feet|foot|ft|met(?:er|re)s?|m|hands?|['’′])(?![a-z])(?:[\s-]*("# + count + #")(?:[\s-]*(?:inch(?:es)?|in|["”″]))?(?![\w]))?"#
    /// "one foot tall", "30 cm tall", or a length on its own: "Slight build, 40 cm."
    private static let heights = [#"(?<![\w.,])"# + height + #"[\s-]*(?:tall|high)\b"#,
                                  #"(?:^|[.,;:(]\s*|\b(?:of|stands?|standing|height|is)\s+)(?:(?:about|only|barely|roughly|just|around|height)\s*:?\s+)*"# + height + #"\s*(?=[.,;)]|$)"#]

    /// A kind, a comparison, or a height people don't have. Anything from 135 to 215 cm is a grown human's.
    private static func hasOwnSize(_ look: String) -> Bool {
        has(size, look) || heights.contains { p in
            groups(p, look).contains { g in
                func number(_ t: String) -> Double? {
                    let t = t.lowercased()
                    if t.hasPrefix("half") { return 0.5 }
                    return t == "a" || t == "an" ? 1 : Double(t.replacingOccurrences(of: ",", with: ".")) ?? value(t).map(Double.init)
                }
                guard g.count > 2, let n = g[1].flatMap(number), let unit = g[2]?.lowercased() else { return false }
                let rest = g.count > 3 ? g[3].flatMap(number) ?? 0 : 0
                let cm = if unit.hasPrefix("c") { n } else if unit.hasPrefix("i") { n * 2.54 } else if unit.hasPrefix("m") { n < 4 && rest >= 10 ? n * 100 + rest : n * 100 }
                    else if unit.hasPrefix("h") { n * 10 } else { n * 30.48 + rest * 2.54 }
                return !(135...215).contains(cm)
            }
        }
    }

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
            // The clause says it already.
            .replacingOccurrences(of: #"^An? (?:young )?(?:woman|man|person) of \d+\.\s*"#, with: "", options: .regularExpression)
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
        struct Found {
            var range: Range<String.Index>
            var article, adjectives, noun, after: String
            var key: String?
            var isChild: Bool { AdultLooks.has("^(?:" + AdultLooks.childNoun + ")$", noun) }
            /// A storyteller may call a young adult a girl or a boy, but these are children unless marked.
            var isSurelyChild: Bool { isChild && !AdultLooks.has("^(?:girl|boy|lad|lass)$", noun) }
            var isSurelyGrown: Bool { AdultLooks.has("^(?:" + AdultLooks.grownPerson + "|lady)$", noun) }
        }
        var found: [Found] = re.matches(in: text, range: whole).compactMap { m in
            guard let r = Range(m.range, in: text), let a = Range(m.range(at: 1), in: text), let n = Range(m.range(at: 3), in: text) else { return nil }
            let after = String(text[r.upperBound...])
            return Found(range: r, article: String(text[a]), adjectives: Range(m.range(at: 2), in: text).map { String(text[$0]) } ?? "",
                         noun: String(text[n]), after: after, key: markAfter(after, keys: marked))
        }
        // Nobody marked: the one in view whom the words fit best, never one marked elsewhere, and each of them once.
        // The words for a grown-up choose first: beside "a winged woman", "a winged girl" is somebody else.
        var taken = marked
        for i in found.indices.filter({ !found[$0].isChild }) + found.indices.filter({ found[$0].isChild }) where found[i].key == nil {
            let f = found[i], words = f.adjectives + " " + f.noun + " " + tail(f.after)
            let fits = known.compactMap { k -> (key: String, score: Int, facts: Facts)? in
                guard !taken.contains(k.person.key), let stage = k.facts.stage else { return nil }
                if stage == .adult ? f.isSurelyChild : f.isSurelyGrown { return nil }
                if let s = sex(f.noun), let own = k.facts.sex, s != own { return nil }
                guard let score = likeness(words, k.person.look), score > 0 else { return nil }
                return (k.person.key, score, k.facts)
            }
            // Called a child, it's rather the younger one; and with a real child it could be, it's the child.
            let children = fits.filter { $0.facts.stage == .child }
            let best = f.isChild && !children.isEmpty ? children : fits
            let top = best.filter { $0.score == best.map(\.score).max() }
            guard let key = top.min(by: { ($0.facts.age ?? 40) < ($1.facts.age ?? 40) })?.key else { continue }
            found[i].key = key
            taken.insert(key)
        }
        // "the boy's hands" after "a tired young archer @corin": him, unless there's a child it could be.
        let marks = groups(#"@([\w-]+)"#, text).compactMap { $0[1]?.lowercased() }
        let everyMarkKnown = marks.allSatisfy { m in marked.contains { $0.lowercased() == m } }
        for i in found.indices where everyMarkKnown && !has(relatedChild, text) && found[i].isChild && !found[i].isSurelyChild && found[i].key == nil
            && found[i].article.lowercased() == "the" && has("^['’]s\\b", found[i].after) {
            let s = sex(found[i].noun)
            func agrees(_ other: Sex?) -> Bool { s == nil || other == nil || s == other }
            let aChild = known.contains { $0.facts.stage != .adult && agrees($0.facts.sex) }
                || found.contains { $0.isChild && $0.key == nil && $0.article.lowercased() != "the" && agrees(sex($0.noun)) }
            guard !aChild else { continue }
            // The young adult marked last before these words.
            let before = String(text[..<found[i].range.lowerBound])
            let last = groups(#"@([\w-]+)"#, before).compactMap { $0[1]?.lowercased() }.last { m in
                known.contains { $0.person.key.lowercased() == m && $0.facts.stage == .adult && $0.facts.isYoung && agrees($0.facts.sex) }
            }
            found[i].key = known.first { $0.person.key.lowercased() == last }?.person.key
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
        // "the baker @marl", "the elf @odile": any words right before a mark stand for them.
        for key in marked where out.words[key] == nil {
            let before = #"\b(?:an?|the)\s+((?:(?!(?:an?|the|and|or|of|in|on|at|with|to|by|from)\b)[\w'’-]+\s+){1,5})@"#
            out.words[key] = groups(before + NSRegularExpression.escapedPattern(for: key) + #"(?![\w-])"#, text).first?[1]?.trimmingCharacters(in: .whitespaces)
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
        let short = shortLook(rest)
        let opens = has(opening, short)
        let text = "The \(words) is " + (!about.isEmpty ? about + short : opens ? short.prefix(1).lowercased() + short.dropFirst() : "described so: " + short)
        return text.hasSuffix(".") ? text : text + "."
    }

    /// "A man of 44.", as BodyFacts.spoken starts a look.
    private static let opening = #"^An? (?:[\w-]+ ){1,3}of \d+\b"#

    /// The parts of a look that tell people apart from some way off, at most about forty words.
    private static func shortLook(_ look: String) -> String {
        var out: [String] = [], words = 0
        for s in SceneShotRules.sentences(look) where has(opening, s) || BodyFacts.saysHeight(s) || BodyFacts.saysBuild(s) || has(#"\b(?:hair\w*|skin|beard\w*|wing\w*|feather\w*|horn\w*|ears|tail|crest|build|coat|cloak|robes?|dress|gown|armou?r|tunic|smock|shirt|jacket|sweater|breastplate|uniform)\b"#, s) {
            let count = s.split(separator: " ").count
            if words > 0, words + count > 40 { break }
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

    /// Somebody's child, named without an article of its own.
    private static let relatedChild = #"\b(?:sons?|daughters?|children|baby|nephews?|nieces?|grand(?:son|daughter|child)\w*|(?:his|her|their|little|younger)\s+(?:brother|sister|child|kid|boy|girl))\b"#

    private static let worn = #"(?:[\w]+-)*(?:(?:over|rain|sur|trench|great|waist)?coat|cloak|cape|cowl|veil|turban|crown|tiara|cap|hat|hood|scarf|shirt|tunic|smock|dress|gown|robes?|armou?r|(?:chain)?mail|breastplate|plate|cuirass|hauberk|gauntlets|tabard|doublet|jerkin|jacket|parka|poncho|vest|boots?|shoes|sandals|jeans|leggings|hoodie|bandana|bandages?|goggles|visor|apron|uniform|trousers|breeches|skirt|shawl|gloves?|helmet|helm|mask|glasses|spectacles|sash|belt|blouse|sweater|overalls|rags|furs?|leathers?|silks?|suit|hair|curls|braids?|wings?|feathers?|horns?|tail|eyes?|beard|moustache|stubble|ponytail|tattoos?|freckles|scars?|crest|satchel|backpack|sword|knife|dagger|axe|hammer|shield|bow|staff|spear|rifle|pistol|lute|basket|lantern|red|black|white|brown|gr[ea]y|green|blue|gold|silver|purple|yellow)"#

    /// The key marked right after a phrase, with at most what they wear or where they're from in between ("the boy in
    /// the red cap @pip"). Never across somebody else: "a boy with his mother @ida".
    private static func markAfter(_ after: String, keys: Set<String>) -> String? {
        let word = #"(?!(?:an?|the|and|his|her|their|its|"# + people + #")\b)[\w'’-]+"#
        let thing = #"(?:\s+(?:an?|the|two))?(?:\s+"# + word + #"){0,3}?\s+"# + worn
        guard let hit = first(#"^((?:\s+(?:with|in)"# + thing + "(?:\\s+and" + thing + #")?|\s+from\s+the\s+"# + word + #")?\s*@[\w-]+)"#, after),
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
    private static func first(_ pattern: String, _ text: String) -> String? { groups(pattern, text).first?[1] }

    private static func all(_ pattern: String, _ text: String) -> [(group: String, whole: String)] {
        groups(pattern, text).compactMap { g in g[1].map { ($0, g[0] ?? "") } }
    }

    /// Every match, each as its groups, the whole match first.
    private static func groups(_ pattern: String, _ text: String) -> [[String?]] {
        guard let re = try? NSRegularExpression(pattern: pattern, options: .caseInsensitive) else { return [] }
        return re.matches(in: text, range: NSRange(text.startIndex..., in: text)).map { m in
            (0..<m.numberOfRanges).map { Range(m.range(at: $0), in: text).map { String(text[$0]) } }
        }
    }
}
