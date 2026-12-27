import Foundation

/// The facts about a body every character's look has: age, gender, height, build, fitness, skin and chest size, so
/// their pictures agree with each other with or without a reference picture. They are named traits of the look
/// (LookTrait), so a change in the story swaps them like any other. What the storyteller leaves out is filled in once,
/// with a plain value that depends only on the character's key, and marked as guessed. A weight is only what the story or
/// the player says: nothing fills it in, and pictures go by the build.
enum BodyFacts {
    static let keys = ["age", "gender", "height", "weight", "build", "fitness", "skin", "chest"]
    /// Only ever said of a known adult.
    static let adultOnly: Set<String> = ["fitness", "chest"]

    /// The key a trait is saved under: the storyteller's other names for the chest are the chest.
    static func name(_ key: String) -> String {
        has(#"^(?:chest|bust|breasts?|bosom)(?:[\s_-]*size)?$"#, key) ? "chest" : key
    }

    private static let builds = ["morbidly obese", "overweight", "muscular", "athletic", "average", "lean"]
    private static let fitnesses = ["very fit", "fit", "average", "weak"]
    private static let chests = ["small", "average", "full"]

    /// The values a player picks from. A build may also be in their own words.
    static func choices(_ key: String) -> [String] {
        switch key {
        case "build": return builds.reversed()
        case "fitness": return fitnesses.reversed()
        case "chest": return chests
        default: return []
        }
    }

    // MARK: Checking what was sent

    /// A sent value in the words it's saved with, or nil when it isn't one. Other traits pass as they are.
    static func checked(_ key: String, _ value: String) -> String? {
        let text = value.trimmingCharacters(in: CharacterSet(charactersIn: " .,;\n\t"))
        let low = text.lowercased()
        guard !text.isEmpty else { return nil }
        let words = low.split(whereSeparator: { !$0.isLetter && !$0.isNumber })
        switch key {
        case "age":
            if Int(low) != nil { return "\(low) years old" }
            let f = AdultLooks.facts(look: text + ".")
            return f.age != nil || f.stage != nil || saysAge(text) ? text : nil
        case "gender":
            return words.count <= 3 ? text : nil
        case "height":
            if let n = Int(low) { return (2...2000).contains(n) ? "\(n) cm tall" : nil }
            guard saysHeight(text) else { return nil }
            return has(#"\b(?:tall|high)\b"#, text) ? text : text + " tall"
        case "weight":
            return BodyUnits.checkedWeight(text)
        case "build":
            // A word on its own says nothing to a painter: "average" is "average build".
            guard let b = builds.first(where: { low == $0 }) else { return text }
            return b == "morbidly obese" ? b : b + " build"
        case "fitness":
            return fitnesses.first { low == $0 || low == $0 + " fitness" }
        case "skin":
            return words.count <= 8 && !has(#"\b(?:chest|breasts?|bosom|cleavage|hips?|thighs?|dress|shirt|tunic|cloak|robes?|trousers)\b"#, text) ? text : nil
        case "chest":
            return chests.first { low == $0 || low == $0 + " chest" }
        default:
            return text
        }
    }

    /// What a value should look like: under its field, and when one is refused.
    static func hint(_ key: String) -> String {
        switch key {
        case "age": return "A number of years, such as 34. Someone under 18 stays a child here: only a change over time makes them older."
        case "gender": return "One to three words, such as woman, man or nonbinary."
        case "height": return "A height, such as 172 cm or 5 ft 8 in."
        case "weight": return "A weight, such as 70 kg or 155 lb."
        case "build": return "Such as wiry build with long arms."
        case "skin": return "A few words, such as warm tan skin or grey fur. Nothing about clothes."
        default: return "Pick one from the list."
        }
    }

    static func refusedNote(_ refused: [(name: String, keys: [String])]) -> String? {
        let list = refused.filter { !$0.keys.isEmpty }.map { "\($0.name): \($0.keys.joined(separator: ", "))" }
        guard !list.isEmpty else { return nil }
        return "Not saved, since the value isn't one of the allowed kind or the character isn't a known adult: \(list.joined(separator: "; "))."
    }

    // MARK: Filling in

    /// The body traits nobody stated, each with a plain value. What can't be told stays out: the gender, the age of
    /// someone who may be a child or whose year of birth is known, and the size and skin of someone who isn't human.
    /// Never the chest. `knownAdult`: only then a fitness.
    static func missing(traits: [LookTrait], look: String, voice: String?, key: String, isMember: Bool, hasBorn: Bool, bornAge: Int? = nil,
                        knownAdult: Bool) -> [LookTrait] {
        let whole = look.isEmpty ? DossierRules.text(traits) : look
        let known = Set(traits.map(\.key))
        let f = AdultLooks.facts(look: whole, voice: voice, age: bornAge)
        let animal = SheetSubject.firstSign(whole) == .animal || SheetSubject.hasAnimalBody(whole)
        var out: [LookTrait] = []
        func add(_ k: String, _ text: String?) {
            if let text, !known.contains(k) { out.append(LookTrait(key: k, text: text)) }
        }
        var age = f.age
        if !animal, !hasBorn, age == nil, let stage = f.stage, !saysAge(whole), !(voice.map(saysAge) ?? false) {
            let n = stage == .child ? 8 + pick(key, "age", 5) : AdultLooks.readsOld(whole) ? 66 + pick(key, "age", 9)
                : f.isYoung || (voice.map { has(#"\b(?:young|youthful)\b"#, $0) } ?? false) ? 20 + pick(key, "age", 8) : 28 + pick(key, "age", 15)
            age = n
            add("age", isMember ? "looks about \(n)" : "\(n) years old")
        }
        if !animal, let sex = f.sex, f.stage != nil, !says("gender", whole) {
            add("gender", f.stage == .adult ? (sex == .female ? "woman" : "man") : (sex == .female ? "girl" : "boy"))
        }
        if !animal, !isMember, !f.hasSize, !f.hasWings, let stage = f.stage, !saysHeight(whole) {
            let cm: Int? = switch stage {
            case .adult where isOf(hugeWord, whole): (f.sex == .female ? 185 : 192) + pick(key, "height", 8)
            case .adult where isOf("tall", whole): (f.sex == .female ? 177 : f.sex == .male ? 184 : 180) + pick(key, "height", 8)
            case .adult: (f.sex == .female ? 158 : f.sex == .male ? 170 : 164) + pick(key, "height", 15)
            case .child: age.map { min(168, 78 + 6 * $0) }
            }
            add("height", cm.map { "\($0) cm tall" })
        }
        if f.stage != nil || animal, !says("build", whole) {
            add("build", f.stage == .adult && !animal ? ["lean build", "average build", "athletic build"][pick(key, "build", 3)] : "average build")
        }
        if knownAdult, !says("fitness", whole) {
            add("fitness", has(#"\b(?:gaunt|emaciated|wasted|skeletal)\b"#, whole) ? "weak"
                : isOf("powerful|" + hugeWord, whole) ? "fit" : ["average", "fit"][pick(key, "fitness", 2)])
        }
        if !animal, !isMember, f.stage != nil, !says("skin", whole) {
            add("skin", ["fair skin", "light olive skin", "warm tan skin", "brown skin", "dark brown skin"][pick(key, "skin", 5)])
        }
        return out
    }

    /// The body traits a correction didn't mention keep their saved values.
    static func carried(from old: [LookTrait], into new: [LookTrait], look: String) -> [LookTrait] {
        let sent = Set(new.map(\.key))
        let f = AdultLooks.facts(look: look)
        let was = AdultLooks.facts(look: DossierRules.text(old)).stage
        return old.filter { t in
            guard keys.contains(t.key), !sent.contains(t.key) else { return false }
            switch t.key {
            // "A woman with short hair" doesn't take back "19 years old", nor a stated fifteen; "a girl" does take back thirty.
            case "age": return f.age == nil && !saysAge(look) && !(AdultLooks.readsOld(look) && (AdultLooks.facts(look: t.text + ".").age ?? 99) < 60) && !(f.stage == .child && was == .adult) && SheetSubject.firstSign(look) != .animal
            case "gender": return f.sex == nil
            case "height": return !saysHeight(look) && !f.hasSize
            case "build": return !has(buildWord, look)
            case "skin": return !has(#"\b(?:skin(?:ned)?|complexion|fur(?:red)?|scales?|scaly)\b|"# + pallor, look)
            case "weight": return !has(#"\bweigh(?:s|ing|ed)?\s+[^.;]*\d"#, look)
            case "fitness": return !has(#"\b(?:fitness|frail|weak|(?:very|physically)\s+fit)\b"#, look)
            default: return true
            }
        }
    }

    private static let weightWords = #"(?<![\w-])weight:\s*([\d.,]+\s*(?:kilograms?|kilos?|kgs?|pounds?|lbs?))\b[.,;]?\s*"#

    /// A look without the weight written in it ("Weight: 82 kg."): what a picture is painted from.
    static func unweighed(_ look: String) -> String {
        guard has(weightWords, look) else { return look }
        return look.replacingOccurrences(of: weightWords, with: "", options: [.regularExpression, .caseInsensitive])
            .replacingOccurrences(of: #"[\s,;]+$"#, with: "", options: .regularExpression)
    }

    /// Traits whose look, edited as plain words, has the weight in it: the weight is a trait of its own again, so it's
    /// there once and stays out of pictures.
    static func weightApart(_ list: [LookTrait]) -> [LookTrait] {
        guard !list.contains(where: { $0.key == "weight" }), let i = list.firstIndex(where: { $0.key == "look" }),
              let r = list[i].text.range(of: weightWords, options: [.regularExpression, .caseInsensitive]),
              let said = checked("weight", String(list[i].text[r].drop { $0 != ":" }.dropFirst()).trimmingCharacters(in: CharacterSet(charactersIn: " .,;\n")))
        else { return list }
        var out = list
        out[i].text = unweighed(list[i].text)
        out.append(LookTrait(key: "weight", text: said))
        return out.filter { !$0.text.isEmpty }
    }

    /// A look made of traits, opened the way people are spoken of: "44 years old. Man." is "A man of 44."
    static func spoken(_ look: String) -> String {
        let lead = #"^(\d+) years old(?:, looks (?:about )?(\d+))?\.\s+((?:[\w-]+ ){0,2}(?:woman|man|girl|boy|person))\.\s*"#
        guard let re = try? NSRegularExpression(pattern: lead, options: .caseInsensitive),
              let m = re.firstMatch(in: look, range: NSRange(look.startIndex..., in: look)),
              let all = Range(m.range, in: look), let age = Range(m.range(at: 1), in: look), let who = Range(m.range(at: 3), in: look) else { return look }
        let noun = look[who].prefix(1).lowercased() + look[who].dropFirst()
        let seems = Range(m.range(at: 2), in: look).map { " who looks about \(look[$0])" } ?? ""
        let rest = look[all.upperBound...]
        return "A\("aeiou".contains(noun.first ?? "x") ? "n" : "") \(noun) of \(look[age])\(seems)." + (rest.isEmpty ? "" : " " + rest)
    }

    /// "Average chest" for a character's own sheet; everywhere else the chest is never spoken of.
    static func chestWords(_ traits: [LookTrait]) -> String? {
        traits.first { $0.key == "chest" }.flatMap { checked("chest", $0.text) }.map { $0.prefix(1).uppercased() + $0.dropFirst() + " chest, fully clothed as described." }
    }

    /// A look for a picture of someone who isn't a known adult: whatever it says of their fitness, figure or bare skin is
    /// taken out, and the rest stays. Things ("a small chest of coins", "a marble bust", "a breastplate") aren't meant.
    static func plain(_ look: String) -> String {
        guard SheetSubject.firstSign(look) != .animal else { return look }
        func swap(_ pattern: String, _ with: String, _ s: String) -> String {
            s.replacingOccurrences(of: pattern, with: with, options: [.regularExpression, .caseInsensitive])
        }
        let sizes = "(?:" + size + #"[\s,-]+)+"#
        // Not a chest of coins, a chest strap or a marble bust.
        let part = #"(?:chest|bust|breast)s?(?![\w-])(?!\s+(?:of\s+\w|straps?\b|plates?\b|pockets?\b|pieces?\b|harness|guards?\b|armou?r\b|wounds?\b|scars?\b|pains?\b|cold\b|full\s+of\b))"#
        let whose = #"(?:(?:an?|the|her|his|their)\s+)?"#
        // "Straining at her bodice", "painted with runes" go with it.
        let how = #"(?:\s+(?:(?:is|are)\s+)?(?:above|straining|pushed|pushing|pressed|pressing|filling|spilling|painted|covered|marked|visible|showing)\b[^,.;]*)?"#
        // A chest that someone carries or stands by is a box: its name is hidden from the rules below.
        let box = "\u{E000}"
        // "A rune painted on the small chest" is no box.
        let drawn = swap(#"\b(painted|tattooed|drawn|inked|carved)\s+(?:on|across|over)\s+"# + whose + "(?:" + sizes + ")?" + part, "$1", look)
        var out = swap(#"\b((?:carr(?:y|ies|ying)|hold(?:s|ing)?|hugg?(?:s|ing)|lift(?:s|ing)?|drag(?:s|ging)?|pull(?:s|ing)?|push(?:es|ing)?|open(?:s|ing)?|guard(?:s|ing)?|haul(?:s|ing)?|beside|near|behind|on|atop)\s+(?:an?|the|one|two)\s+(?:(?:very|small|large|big|huge|heavy|flat|tiny|broad|wide|round|old|locked|iron|wooden|oak)\s+){0,3})chest\b"#,
                       "$1" + box, drawn)
        out = swap(#"\bfitness:\s*[\w ]+\.?"#, "", out)
        // "Chest size: full", "her chest is large", "his chest bare"
        out = swap("\\b" + whose + #"(?:chest|bust|breasts?)(?:[\s_-]*size)?\s*(?::|\bis\b|\bare\b)\s*(?:(?:still|yet|already|quite|rather)\s+)?"# + size + #"(?:(?:[\s,-]+|\s+and\s+)"# + size + #")*\b"#, "", out)
        out = swap(#"\b(?:her|his|their)\s+(?:chest|bust)\s+(?:left\s+)?(?:bare|exposed|uncovered)\b"#, "", out)
        // "Make her chest a bit bigger"
        out = swap(#"\b(?:(?:make|give)\s+)?(?:her|his|their|the)\s+(?:chest|bust|breasts?)\s+(?:look\s+)?(?:(?:much|a\s+bit|a\s+little|slightly|more)\s+)*"# + size + #"\b"#, "", out)
        out = swap(#"\s*\bwith\s+curves\b(?!\s+(?:of|in|on)\b)"#, "", out)
        // "With a flat chest under a tight red uniform" keeps the red uniform.
        out = swap(#"(?:\s*\b(?:with|and|has|having))?(?:\s*\b(?:an?|the|her|his|their))?\s*\b"# + sizes + part + #"\s+(?:(?:is|are)\s+)?(?:under|beneath|inside|in|behind|covered\s+(?:by|in|with|under|beneath)(?=\s+(?:an?|the|her|his|their)\b))\s+((?:an?|the|her|his|their)\s+)?(?:(?:tight|tight-fitting|skin-tight|snug|clinging|low-cut|sheer|revealing|thin),?\s+)*"#, " in $1", out)
        // "With a small chest and red hair" keeps the hair.
        out = swap(#"\b(with|has|having)\s+"# + whose + sizes + part + how + #"\s+and\s+"#, "$1 ", out)
        out = swap(#"(?:\s*\b(?:with|and|has|having|over|showing(?:\s+off)?|revealing|baring))?(?:\s*\b(?:an?|the|her|his|their))?\s*\b"# + sizes + part + how, "", out)
        out = swap(#"(?:\s*\b(?:with|and|showing(?:\s+off)?|revealing|baring))?(?:\s*\b(?:an?|some|much|lots\s+of|her|his|their))?(?:\s*\b"# + size + #")*\s*"# + figure
                   + #"(?:\s+(?:figure|body|build|hips|shape))?"#, "", out)
        out = out.replacingOccurrences(of: box, with: "chest")
        guard out != look else { return look }
        out = swap(#"\s+([,.;])"#, "$1", out)
        out = swap(#"(?:[,;]\s*)+([,.;])"#, "$1", out)
        out = swap(#"\.(?:\s*[,.;])+"#, ".", out)
        out = swap(#"^[\s,.;]+"#, "", out)
        return swap(#"[ \t]{2,}"#, " ", out).trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// One changed trait ("build: curvy") the same way, or nil when nothing of it may be said.
    static func plainChange(_ change: String) -> String? {
        if let colon = change.firstIndex(of: ":"), adultOnly.contains(name(String(change[..<colon]).lowercased())) { return nil }
        let text = plain(change)
        return text.isEmpty || text.hasSuffix(":") ? nil : text
    }

    private static let size = #"(?:very|full|fuller|large|larger|big|bigger|smaller|flatter|rounder|huge|heavy|ample|small|tiny|modest|flat|average|round|rounded|generous|bare|exposed|uncovered|deep|soft|firm|perky|shapely|swelling|budding|developing|(?:well[\s-])?developed|broad|wide|narrow|smooth|muscular|feminine|womanly|petite|slight|slim|ripe|pert|curvy|shapeless)"#

    /// Words that are only said of a body.
    private static let figure = #"\b(?:breasts|topless|shirtless|naked|nude|(?:wide|broad|narrow|full|round|rounded|shapely|curvy|thick|soft|swaying|womanly|feminine)\s+(?:hips|thighs|buttocks|bottom)|(?:(?:[b-h]|aa|dd|ee|ff|gg)[\s-]|a-)cups?(?!-?bearer)|well[\s-]endowed|bosom(?:y|ed)?|busty|cleavage|buxom|curvaceous|voluptuous|hourglass\s+(?:figure|shape|body|build|waist|curves)|curvy(?!\s+(?:swords?|blades?|daggers?|kni(?:fe|ves)|horns?|staff|lines?))|(?:feminine|womanly|full|ample|soft|generous|her)\s+curves|bare\s+(?:skin|midriff|thighs?)|(?:[a-z]+[\s-])?(?:chest|bust|breast)ed(?![\s-]+(?:coat|jacket|suit|doublet|waistcoat|vest|uniform|tunic|blazer)))\b"#

    // MARK: What a text already says

    /// Whether a look's words already give a body trait. The chest never counts: it isn't among them.
    static func says(_ key: String, _ look: String) -> Bool {
        switch key {
        case "age": return saysAge(look)
        case "gender": return has(#"\b(?:female|male|(?:\w+)?(?:woman|man)|girl|boy)\b"#, look)
        case "height": return saysHeight(look)
        case "build": return has(buildWord, look)
        case "fitness": return has(#"\b(?:fit|weak|frail|athletic|muscular|obese|overweight)\b"#, look)
        case "skin": return has(#"\b(?:skin(?:ned)?|complexion|fur(?:red)?|scales?|scaly|feather(?:s|ed)|hide|bark|metal|stone|translucent|ghost(?:ly)?)\b|"# + pallor, look)
        default: return false
        }
    }

    static func saysAge(_ text: String) -> Bool {
        AdultLooks.ageIsKnown(.init(key: "", look: text, voice: text))
    }

    static func saysBuild(_ text: String) -> Bool { has(buildWord, text) }

    static func saysHeight(_ text: String) -> Bool {
        has(#"(?<![\w.,])\d+(?:[.,]\d+)?[\s-]*(?:cm|centimet\w+|met(?:er|re)s?|m|feet|foot|ft|inch(?:es)?|['’′])(?![a-z])"#, text)
    }

    /// "Pale and sweat-soaked", "a pale smooth face"; not pale eyes.
    private static let pallor = #"\b(?:sallow|pallid|ashen)\b|\bpale(?=\s*(?:[,.;]|$)|\s+(?:and|with|smooth|face|woman|man|girl|boy|child)\b)"#
    private static let buildWord = #"\b(?:build|built|frame|lean|slim|slender|slight|thin|wiry|petite|lanky|stocky|sturdy|burly|broad|heavy|heavyset|stout|plump|fat|obese|overweight|muscular|athletic|gaunt|bony|skinny|scrawny|thickset|full-figured)\b"#

    private static let hugeWord = "huge|hulking|towering"

    /// Whether the word is said of the person: "a huge scarred man", "Huge, bald", "huge slab-shouldered"; not of "a huge
    /// sword", "a tall hat" or a man beside a tall woman.
    private static func isOf(_ word: String, _ look: String) -> Bool {
        // Only as far as the first person named: whoever comes after is somebody else.
        let person = #"\b(?:\w*(?:woman|man)|lady|person|male|female|elf|orc|warrior|knight|soldier|guard|captain|fighter|figure)\b"#
        let own = look.range(of: person, options: [.regularExpression, .caseInsensitive]).map { String(look[..<$0.upperBound]) } ?? look
        let clause = #"(?:^|[.,;:]\s*)(?:(?:an?|the|very|and)\s+)*"#
        let other = #"(?:(?!(?:on|of|with|in|under|by|beside|near|behind|to|who|whose)\b)[\w-]+)"#
        let thing = #"(?:\w*(?:hat|helm|boots?|horns?|hands?|eyes?|ears?|wings?|sword|blade|axe|hammer|staff|hair|beard|scars?|arms?|shoulders?|coat|cloak|collar|crown))\b"#
        return has(clause + "(?:" + other + #"[ ,]\s*){0,3}?\b(?:"# + word + #")\b(?:[ ,]\s*"# + other + #"){0,3}?\s+(?:"# + person + ")", own)
            || has(clause + "(?:" + word + #")\b(?=\s*(?:[.,;]|$)|\s+(?:and\b|[\w-]+-(?:shouldered|chested|bodied|built)\b))"#, look)
            || has(#"^(?:an?\s+)?(?:"# + word + #")\s+(?!(?:[\w-]+\s+)?"# + thing + #")\w"#, look)
    }

    /// The same number for the same character every time, on every phone.
    private static func pick(_ key: String, _ salt: String, _ n: Int) -> Int {
        var h: UInt64 = 0xcbf29ce484222325
        for b in (key + "/" + salt).utf8 { h = (h ^ UInt64(b)) &* 0x100000001b3 }
        return Int((h >> 16) % UInt64(n))
    }

    private static func has(_ pattern: String, _ text: String) -> Bool {
        text.range(of: pattern, options: [.regularExpression, .caseInsensitive]) != nil
    }
}
