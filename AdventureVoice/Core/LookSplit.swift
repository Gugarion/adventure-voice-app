import Foundation

/// Splits a character's look written as prose into lines, one per fact, by plain rules and without a model. For a look
/// typed in one's own words, and for prose the storyteller sends anyway. The converter on the PC follows the same rules;
/// both are tested on tools/look-split/examples.json, so a rule changes in both.
enum LookSplit {
    struct Result: Equatable {
        /// At most one per key, in the order found.
        var lines: [LookTrait] = []
        /// Clauses that belong to no line: shown to whoever asked, never guessed.
        var left: [String] = []
        /// Clauses about a figure (chest, hips). Never placed by themselves: they are dropped for anyone who isn't a known adult.
        var figure: [String] = []
    }

    // MARK: Words

    private static let person = #"(?:\w*(?:woman|man)|girl|boy|lady|gentleman|person|male|female|child|youth|teenager|matron|crone)"#
    private static let kind = #"(?:human|elf|elven|half-elf|dwarf|dwarven|gnome|halfling|orc|half-orc|goblin|troll|ogre|giant|giantess|fairy|faun"#
        + #"|satyr|centaur|mermaid|merman|demon|angel|vampire|ghost|spirit|automaton|robot|android|golem|dragon|tiefling|kobold"#
        + #"|lizardfolk)"#
    private static let animal = #"(?:wolf|dog|hound|cat|horse|mare|stallion|pony|mule|donkey|raven|crow|owl|hawk|falcon|eagle|fox|bear|lion|lioness"#
        + #"|tiger|snake|serpent|rat|mouse|goat|ram|stag|deer|boar|pig|bird|parrot|toad|frog|spider|lizard|creature|beast)"#
    private static let number = #"(?:(?:twenty|thirty|forty|fifty|sixty|seventy|eighty|ninety)(?:-(?:one|two|three|four|five|six|seven|eight|nine))?|ten"#
        + #"|eleven|twelve|thirteen|fourteen|fifteen|sixteen|seventeen|eighteen|nineteen|\d+)"#
    private static let age = #"(?:(?:(?:about|around|nearly|almost|roughly|some)\s+)?(?:one|two|three|four|five|six|seven|eight|nine|"#
        + number + #")(?:\s+|-)years?(?:\s+|-)old(?:,?\s+(?:but\s+)?looks\s+(?:about\s+)?"#
        + number + #")?|(?:aged|of)\s+(?:about\s+)?"#
        + number + #"\b(?!\s*(?:cm|kg|m)\b)|(?:in\s+(?:her|his|their)\s+)(?:(?:early|mid|late)[ -])?(?:teens|twenties|thirties|forties|fifties|sixties|seventies|eighties|nineties|[2-9]0s)|(?:who\s+)?looks\s+(?:about\s+)?"#
        + number + #"\b|^"#
        + number + #"$)"#
    private static let height = #"(?:(?:(?:about|around|nearly|almost)\s+)?(?:\d+(?:[.,]\d+)?\s*(?:cm|centimet(?:er|re)s?|met(?:er|re)s?|m)"#
        + #"|\d+\s*(?:feet|foot|ft|['’′])(?:\s*\d+\s*(?:inches|inch|in|[\"”″])?)?)(?:[ -](?:tall|high))?)"#
    private static let weight = #"(?:(?:weight:\s*|weigh(?:s|ing)\s+(?:about\s+)?)?\d+(?:[.,]\d+)?\s*(?:kg|kilos?|kilograms?|pounds?|lbs?)\b)"#

    /// Words that describe without a noun ("lean", "bald", "dark-skinned"), by line.
    private static let describing: [(key: String, rx: Rx)] = [
        ("build", Rx("^(?:" + #"(?:lean|slim|slender|slight|thin|wiry|petite|lanky|stocky|sturdy|burly|broad|broad-shouldered|heavy|heavyset|heavy-set|stout|plump|fat|obese|overweight|muscular|athletic|gaunt|bony|skinny|scrawny|thickset|willowy|rangy|barrel-chested|well-built|round-bellied|curvy|powerful|powerfully|strongly|solidly|lightly|small-framed|compact|spare|hulking|narrow-shouldered|long-limbed)"# + ")$")),
        ("height", Rx("^(?:" + #"(?:tall|short|towering|huge|tiny)"# + ")$")),
        ("skin", Rx("^(?:" + #"(?:pale|fair-skinned|sallow|tanned|freckle-skinned|[\w]+(?:-[\w]+)*-skinned)"# + ")$")),
        ("hair", Rx("^(?:" + #"(?:bald|balding|bearded|clean-shaven|blond|blonde|brunette|(?:[\w]+-)+(?:haired|bearded))"# + ")$")),
        ("eyes", Rx("^(?:" + #"(?:(?:[\w]+-)+eyed|one-eyed)"# + ")$")),
        ("face", Rx("^(?:" + #"(?:(?:[\w]+-)+(?:faced|cheeked|jawed|nosed|browed|lipped)|weathered|wrinkled|handsome|beautiful|pretty|plain-faced)"# + ")$")),
        ("marks", Rx("^(?:" + #"(?:scarred|tattooed|freckled|one-armed|one-legged|winged|horned)"# + ")$")),
    ]

    /// Nouns by line. The last one named before a preposition decides ("leather boots", "a scar through her eyebrow").
    private static let nouns: [(key: String, rx: Rx)] = [
        ("figure", noun(#"chest|bust|breasts?|bosom|cleavage|hips?|thighs?|buttocks|bottom|curves|cup"#)),
        ("footwear", noun(#"boots?|shoes?|sandals?|slippers?|clogs?|bare feet|barefoot|barefooted|sabatons?|moccasins?|paws?|hooves|hoof|feet"#)),
        ("marks", noun(#"scars?|tattoos?|birthmarks?|freckles|moles?|horns?|antlers|wings?|tails?|tusks?|fangs?|claws?|brands?|runes?|burns?|hands?|fingers|toes|gills?|tentacles?|halo|glow|stump|prosthetic|hook|mandibles|spines|mark|bandages?|limps?"#)),
        ("hair", noun(#"hair|beard|moustache|mustache|braids?|plaits?|ponytail|bun|curls|locks|dreadlocks|stubble|sideburns|goatee|mane|mohawk|topknot|fringe|bangs|shaved head|shaven head|bald head|crew cut|scalp"#)),
        ("eyes", noun(#"eyes?|irises|pupils?|gaze"#)),
        ("face", noun(#"face|cheeks?|cheekbones?|jaw|jawline|chin|nose|brows?|eyebrows?|forehead|mouth|lips?|smile|grin|expression|ears?|features|wrinkles|dimples?|teeth|tooth|eyelashes|lashes|muzzle|snout|beak"#)),
        ("skin", noun(#"skin|complexion|fur|scales|feathers|plumage|hide|bark|pelt"#)),
        ("fitness", noun(#"fitness"#)),
        ("carried", noun(#"sword|longsword|broadsword|dagger|knife|knives|axe|hatchet|bow|longbow|crossbow|quiver|spear|staff|walking stick|cane|shield|satchel|bag|backpack|pack|pouch|pouches|lantern|torch|book|lute|harp|flute|fiddle|pistol|rifle|musket|mace|hammer|warhammer|wand|basket|rope|scythe|sickle|toolbox|cudgel|club|halberd|lance|sabre|saber|rapier|scimitar|crutch|pipe|sidearm|carbine|spade|shovel|scroll"#)),
        ("clothing", noun(#"clothes|clothing|clothed|dressed|garb|attire|outfit|dress|gown|robes?|tunic|smock|shirt|blouse|trousers|breeches|pants|leggings|skirts?|cloak|cape|coat|greatcoat|jacket|vest|waistcoat|doublet|jerkin|surcoat|tabard|armou?r|mail|chainmail|chain mail|breastplate|plate|gauntlets?|gloves?|mittens|helm|helmet|hat|cap|hood|scarf|shawl|veil|mask|goggles|spectacles|glasses|eyepatch|eye patch|monocle|crown|circlet|tiara|belt|sash|apron|uniform|livery|habit|cassock|leathers?|furs|silks|linen|rags|necklace|pendant|amulet|earrings?|rings?|bracelets?|brooch|collar|bandolier|bracers?|pauldrons?|stockings|socks|overalls|suit|tie|bandana|headscarf|turban|kerchief|bodice|corset|kilt|jewell?ery|wool|velvet|sleeves|coveralls|jumpsuits?"#)),
        ("build", noun(#"build|frame|physique|shoulders|arms|legs|limbs|belly|paunch|body|muscles|waist|neck"#)),
    ]

    private static func noun(_ words: String) -> Rx { Rx(#"(?<![\w-])(?:"# + words + #")(?![\w-])"#) }

    private static let preposition = Rx(#"\s(?:through|across|over|under|beneath|in|on|of|from|with|at|to|along|down|around|above|below|behind|between|against|capped|worn|tied|cut|streaked|pulled|held|slung|hanging|that|which|like|where|by)\s"#)
    private static let joining = Rx(#"^(?:(?:and|with|has|have|having|wears?|wearing|dressed in|clad in|carries|carrying|holds|holding|bears|bearing|in(?=\s+an?\s))\b|(?:she|he|they|it)\b(?:\s+(?:is|are|has|have|wears?|carr(?:ies|y)|holds?|keeps)\b)?|(?:an?|the|her|his|their|its)(?=\s))\s*"#)
    /// A describing clause that goes on about the one before it: "long black hair, tied back".
    private static let goesOn = Rx(#"^(?:usually|always|often|mostly|now|tied|cut|worn|held|pulled|pinned|streaked|braided|cropped|shaved|combed|swept|loose|faded|patched)\b"#)
    /// "A short, neatly trimmed beard": the word waits for its noun, it isn't the height.
    private static let opens = Rx(#"^\s*(?:(?:and|with|has|have|having)\s+)?an?\s"#)
    private static let ages = Rx("^(?:" + age + ")$")
    private static let heights = Rx("^(?:" + height + ")$")
    private static let weights = Rx("^(?:" + weight + ")$")
    private static let fitnesses = Rx(#"^(?:(?:very fit|fit|average|weak)\s+fitness|very fit|fit|weak|frail)$"#)
    private static let missing = Rx(#"^(?:is\s+)?missing\b"#)
    private static let opening = Rx(#"^((?:[\w'’-]+,?\s+(?:and\s+)?){0,7}?)((?:"# + kind + #"\s+)?"# + person + "|" + kind + "|" + animal
                                    + #")(?![\w-])(.*)$"#, dots: true)
    private static let afterWho = Rx(#"^\s*(?:$|[,.;(]|(?:with|of|in|who|and|wearing|dressed|clad|carrying|aged|about|has|looks)\b|\d)"#)
    private static let yearsAfterWho = Rx("^(" + age.replacingOccurrences(of: "|^" + number + "$", with: "") + #")(?![\w-])"#)
    private static let looksAfterAge = Rx(#"^(?:and\s+)?((?:who\s+)?looks\s+(?:about\s+)?"# + number + #")(?![\w-])"#)
    private static let yearOld = Rx("^(?:one|two|three|four|five|six|seven|eight|nine|" + number + ")-year-old$")
    private static let sexed = Rx(person + "$")
    private static let bareNumber = Rx(#"^(?:(?:about|around|nearly|almost)\s+)?"# + number + "$")
    private static let named = Rx(#"^(face|eyes|hair|skin|marks|clothing|footwear|carried|build|fitness):\s*(.+)$"#, dots: true)
    private static let clauseEnd = Rx(#",\s+(?:and\s+)?|\s+and\s+|\s+(?=(?:wearing|dressed in|clad in|carrying|holding)\s)"#)
    /// The capital after a number is a real one, so this one minds case.
    private static let sentenceEnd = Rx(#"(?<=[^\d\s])[.;]\s+|(?<=\d)\.\s+(?=[A-Z])|\n+"#, cased: true)

    // MARK: Splitting

    static func split(_ prose: String) -> Result {
        var out = Result()
        var found: [(key: String, text: String)] = []
        for part in sentenceEnd.pieces(of: prose.trimmingCharacters(in: .whitespacesAndNewlines)).parts {
            let sentence = trim(part)
            guard !sentence.isEmpty else { continue }
            var rest = sentence
            if let h = head(sentence) {
                found += h.lines
                rest = h.rest
            }
            guard !trim(rest).isEmpty else { continue }
            for piece in clauses(rest) {
                var text = lead(piece.text)
                var key = piece.key
                if let m = named.first(text), let k = m[1], let t = m[2] { (key, text) = (k.lowercased(), t) }
                if key == "weight" { text = text.replacingOccurrences(of: #"^weigh\w*:?\s*"#, with: "", options: [.regularExpression, .caseInsensitive]) }
                if let key, key != "figure" { found.append((key, text)) }
                else if !text.isEmpty { if key == nil { out.left.append(text) } else { out.figure.append(text) } }
            }
        }
        for f in found {
            if let i = out.lines.firstIndex(where: { $0.key == f.key }) {
                if !out.lines[i].text.lowercased().contains(f.text.lowercased()) { out.lines[i].text += ", " + f.text }
            } else {
                out.lines.append(LookTrait(key: f.key, text: f.text))
            }
        }
        for i in out.lines.indices where out.lines[i].key == "age" { out.lines[i].text = tidyAge(out.lines[i].text) }
        return out
    }

    /// The opening "a lean, dark-skinned elf woman of 44 with ...": its lines, and the rest of the sentence.
    private static func head(_ sentence: String) -> (lines: [(key: String, text: String)], rest: String)? {
        guard let m = opening.first(lead(sentence)), let before = m[1], let who = m[2], var rest = m[3],
              preposition.first(" " + before + " ") == nil, nounKey(before) == nil,
              rest.isEmpty || afterWho.first(rest) != nil else { return nil }
        var lines: [(key: String, text: String)] = []
        var keep: [String] = []
        let words = before.replacingOccurrences(of: ",", with: " ")
            .replacingOccurrences(of: #"\b(?:and|very)\s+(?=\w)"#, with: "", options: [.regularExpression, .caseInsensitive])
        for w in words.split(whereSeparator: \.isWhitespace).map(String.init) {
            if yearOld.first(w) != nil { lines.append(("age", w)) }
            else if let k = describingKey(w) { lines.append((k, w)) }
            else { keep.append(w) }
        }
        let isPerson = sexed.first(who) != nil
        let noun = who.split(whereSeparator: \.isWhitespace).map(String.init)
        // "Old", "young", "grey" and the like stay with the noun, as long as it stays a short line.
        guard keep.count + noun.count <= (isPerson ? 3 : 5) else { return nil }
        lines.append((isPerson ? "gender" : "being", (keep + noun).joined(separator: " ")))
        let edge = CharacterSet(charactersIn: " ,;")
        rest = rest.trimmingCharacters(in: edge)
        var next = yearsAfterWho.first(rest)
        while let a = next, let said = a[1], !rest.isEmpty {
            lines.append(("age", trim(said)))
            rest = String(rest.dropFirst(a[0]?.count ?? 0)).trimmingCharacters(in: edge)
            next = looksAfterAge.first(rest)
        }
        return (lines, rest)
    }

    /// The clauses of one sentence. A comma or "and" ends a clause only when both sides have a line of their own.
    private static func clauses(_ sentence: String) -> [(text: String, key: String?)] {
        let (parts, between) = clauseEnd.pieces(of: sentence)
        var out: [(text: String, key: String?)] = []
        var waiting = ""
        for (i, p) in parts.enumerated() {
            var text = waiting + p
            guard !trim(p).isEmpty else { waiting = text; continue }
            let more = i + 1 < parts.count
            var key = keyOf(p)
            let follows = goesOn.first(trim(p)) != nil
            let bare = opens.first(p) != nil && describingKey(lead(p)) != nil
            if key == nil || bare, more, out.isEmpty || !waiting.isEmpty || !follows {
                waiting = text + between[i]     // "short, spiky teal hair": describing words wait for their noun
                continue
            }
            // Only a few describing words may go with the noun after them; a clause of its own stands alone.
            if !waiting.isEmpty, waiting.split(whereSeparator: \.isWhitespace).count > 3 || preposition.first(" " + lead(waiting) + " ") != nil {
                out.append((waiting, nil))
                text = p
            }
            waiting = ""
            key = key ?? keyOf(text)
            if let last = out.last, (key == nil && follows) || (key != nil && last.key == key) {
                out[out.count - 1].text += (i > 0 ? between[i - 1] : "") + text
            } else {
                out.append((text, key))
            }
        }
        if !waiting.isEmpty { out.append((waiting, nil)) }
        return out
    }

    // MARK: Which line

    private static func keyOf(_ clause: String) -> String? {
        let c = lead(clause)
        return factKey(c) ?? describingKey(c) ?? nounKey(c)
    }

    private static func factKey(_ c: String) -> String? {
        if missing.first(c) != nil { return "marks" }
        if ages.first(c) != nil { return "age" }
        if heights.first(c) != nil { return "height" }
        if weights.first(c) != nil { return "weight" }
        return fitnesses.first(c) != nil ? "fitness" : nil
    }

    private static func describingKey(_ clause: String) -> String? {
        let filler: Set<String> = ["and", "very", "quite", "rather", "but", "almost", "nearly"]
        let words = clause.split { $0.isWhitespace || $0 == "," }.map(String.init).filter { !filler.contains($0.lowercased()) }
        guard !words.isEmpty else { return nil }
        return describing.first { d in words.allSatisfy { d.rx.first($0) != nil } }?.key
    }

    private static func nounKey(_ clause: String) -> String? {
        var parts = [clause]
        if let cut = preposition.range(" " + clause + " ") {
            let head = String(clause.prefix(max(0, cut.start - 1))).trimmingCharacters(in: .whitespaces)
            if !head.isEmpty, head != clause { parts.insert(head, at: 0) }
        }
        for part in parts {
            // The last noun wins; of two ending together the longer one ("eye patch").
            var best: (end: Int, length: Int, key: String)?
            for n in nouns {
                for r in n.rx.all(part) where best == nil || (r.upperBound, r.count) > (best!.end, best!.length) {
                    best = (r.upperBound, r.count, n.key)
                }
            }
            if let best { return best.key }
        }
        return nil
    }

    // MARK: Text

    /// "Of 90, who looks about 45" is "90 years old, looks about 45".
    private static func tidyAge(_ text: String) -> String {
        func swap(_ pattern: String, _ with: String, _ s: String) -> String {
            s.replacingOccurrences(of: pattern, with: with, options: [.regularExpression, .caseInsensitive])
        }
        var t = swap(#"-(years?)-(old)\b"#, " $1 $2", swap(#"^(?:of|aged)\s+"#, "", text))
        t = swap(#",?\s*(?:but\s+|who\s+)*looks\b"#, ", looks", t)
        t = String(t.drop { $0 == "," || $0 == " " })
        let first = String(t.prefix { $0 != "," })
        return bareNumber.first(first) == nil ? t : first + " years old" + t.dropFirst(first.count)
    }

    private static func trim(_ s: String) -> String { s.trimmingCharacters(in: CharacterSet(charactersIn: " .,;:\n\t")) }

    /// The clause without the joining words in front: "and wearing a green coat" is "green coat".
    private static func lead(_ clause: String) -> String {
        var s = trim(clause)
        while let m = joining.first(s), let taken = m[0], !taken.isEmpty, taken.count < s.count { s = trim(String(s.dropFirst(taken.count))) }
        return s
    }

    /// A pattern kept ready: a look is split clause by clause, against many of them.
    private struct Rx {
        let re: NSRegularExpression

        init(_ pattern: String, dots: Bool = false, cased: Bool = false) {
            var options: NSRegularExpression.Options = cased ? [] : [.caseInsensitive]
            if dots { options.insert(.dotMatchesLineSeparators) }
            // The patterns are fixed text in this file, and every one is used by the tests.
            re = try! NSRegularExpression(pattern: pattern, options: options)
        }

        /// The first match and its groups.
        func first(_ s: String) -> [String?]? {
            guard let m = re.firstMatch(in: s, range: NSRange(s.startIndex..., in: s)) else { return nil }
            return (0..<m.numberOfRanges).map { i in Range(m.range(at: i), in: s).map { String(s[$0]) } }
        }

        /// Where the first match starts, in characters.
        func range(_ s: String) -> (start: Int, end: Int)? {
            guard let m = re.firstMatch(in: s, range: NSRange(s.startIndex..., in: s)), let r = Range(m.range, in: s) else { return nil }
            return (s.distance(from: s.startIndex, to: r.lowerBound), s.distance(from: s.startIndex, to: r.upperBound))
        }

        func all(_ s: String) -> [Range<Int>] {
            re.matches(in: s, range: NSRange(s.startIndex..., in: s)).map { $0.range.location..<($0.range.location + $0.range.length) }
        }

        /// The text between the matches, and the matches.
        func pieces(of s: String) -> (parts: [String], between: [String]) {
            var parts: [String] = [], between: [String] = []
            var at = s.startIndex
            for m in re.matches(in: s, range: NSRange(s.startIndex..., in: s)) {
                guard let r = Range(m.range, in: s) else { continue }
                parts.append(String(s[at..<r.lowerBound]))
                between.append(String(s[r]))
                at = r.upperBound
            }
            parts.append(String(s[at...]))
            return (parts, between)
        }
    }
}
