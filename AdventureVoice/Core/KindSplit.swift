import Foundation

/// A detail of a people is shared or it varies, never both. Written in both places, every member is painted alike
/// in the very thing they should differ in. Plain word rules find where both say something about the same aspect of
/// the same part: "silver hair" against hair that varies in colour, but not "has horns" against horns that vary in
/// shape. A false hit would change someone's words and a miss changes nothing, so any doubt is no overlap.
enum KindSplit {
    enum Aspect: String, Codable, CaseIterable { case colour, length, shape, pattern, build, size }
    enum Place: Equatable { case look, mustShow(Int) }

    struct Overlap: Equatable {
        /// The key in `varies`.
        var trait: String
        var aspect: Aspect
        /// The describing words, in order, as written ("grey-green", "to", "olive").
        var words: [String]
        /// The part as written ("skin", "horns"), or the word for the whole person. Empty: the words stand alone.
        var part: String
        /// The describing words and the part, as written ("long curled horns").
        var phrase: String
        var place: Place
        /// Every word is already in the varying range, so taking it out of the shared text loses nothing.
        var isCovered: Bool

        /// What every member had of this aspect, said on its own ("silver hair", "slender body"). Of "long black hair"
        /// it's "long hair" or "black hair", so a member with their own length isn't told another.
        var was: String { (words + [aspect == .build || aspect == .size ? "body" : part]).joined(separator: " ") }
    }

    /// Where the shared look or a must-show item fixes what `varies` leaves open. In reading order, traits by name.
    static func overlaps(look: String, card: KindCard) -> [Overlap] {
        var texts: [(place: Place, text: String)] = [(.look, look)]
        for (n, item) in card.mustShow.enumerated() { texts.append((.mustShow(n), item)) }
        let traits = card.varies.sorted { $0.key < $1.key }
        var out: [Overlap] = []
        for (place, text) in texts {
            for (trait, range) in traits {
                out += hits(in: text, trait: trait, range: range, place: place)
            }
        }
        return out
    }

    /// The phrase without those describing words of that part, which itself stays ("long curled horns" gives "long
    /// horns"). A clause left with only a part everyone has ("skin") goes whole. Nil: nothing is left. A phrase in
    /// which the words don't stand directly before the part comes back unchanged, and so does one that doesn't say it
    /// of every member ("women have no curled horns").
    static func without(_ words: [String], trait: String, in phrase: String) -> String? {
        let t = tokens(phrase), wanted = words.map { $0.lowercased() }
        guard !wanted.isEmpty, let subject = Subject(trait: trait) else { return phrase }
        for c in clauses(t) where !isVague(t, c) {
            for spot in subject.spots(in: t, clause: c) {
                let chain = chainStart(t, before: spot.lowerBound, clause: c)
                if !spot.isEmpty, sharesWords(t, chain: chain, spot: spot, clause: c, in: phrase) { continue }
                guard spot.lowerBound - chain >= wanted.count else { continue }
                for start in chain...(spot.lowerBound - wanted.count) {
                    let gone = start..<(start + wanted.count)
                    if t[gone].map(\.lower) == wanted { return cut(gone, clause: c, subject: subject, tokens: t, from: phrase) }
                }
            }
        }
        return phrase
    }

    /// One plain question for the host, asked in the story.
    static func question(kindName: String, _ o: Overlap) -> String {
        let words = o.words.joined(separator: " ")
        if o.aspect == .build || o.aspect == .size {
            return "Are all \(kindName) \(words), or does it differ from one to the next?"
        }
        let part = o.part.lowercased()
        let plain = part.hasSuffix("s") || uncounted.contains { part == $0 || part.hasSuffix(" " + $0) }
        let vowel = words.lowercased().first.map { "aeiou".contains($0) } ?? false
        let article = plain ? "" : vowel ? "an " : "a "
        return "Do all \(kindName) have \(article)\(words) \(o.part), or does it differ from one to the next?"
    }

    /// Whether a member's line says how theirs is: it is a line about that part, or it says of that part something the
    /// range leaves open ("straight horns" for their shape, but not for their colour). A line about the part that speaks
    /// only of something else is no answer ("hair: black" for its length); one with a word not known here ("hair: black,
    /// shaved at the sides") may well be. `aspect`: only this one of what varies.
    static func says(_ line: LookTrait, trait: String, range: String, of aspect: Aspect? = nil) -> Bool {
        let key = line.key.lowercased(), t = tokens(line.text)
        guard !t.isEmpty else { return false }
        guard let subject = Subject(trait: trait) else { return key == trait.lowercased() }
        if subject.part.isEmpty { return key == trait.lowercased() || (key == "build" || key == "height") && names[key] == subject.named }
        let varying = aspect.map { [$0] } ?? subject.varying(range)
        if key == trait.lowercased() || [singular(key)] == subject.part {
            return varying.isEmpty || !aspects(in: line.text).isDisjoint(with: varying)
                || t.contains { !describes($0.lower) && names[$0.lower] == nil && !subject.part.contains(singular($0.lower)) }
        }
        return clauses(t).contains { c in
            subject.spots(in: t, clause: c).contains { spot in
                (chainStart(t, before: spot.lowerBound, clause: c)..<spot.lowerBound).contains { !aspects(of: t[$0].lower).isDisjoint(with: varying) }
            }
        }
    }

    /// Whether what was moved still fits what the card and look say now: its words are in the range, and nothing
    /// shared speaks of the same thing again.
    static func holds(_ m: KindCard.Moved, look: String, card: KindCard) -> Bool {
        guard m.from != .varies, let range = card.varies[m.trait], isCovered(m.words, aspect: m.aspect, by: range) else { return false }
        let phrase = overlaps(look: "", card: KindCard(mustShow: [m.was], varies: [m.trait: range]))
        return phrase.allSatisfy(\.isCovered) && !overlaps(look: look, card: card).contains { $0.trait == m.trait && $0.aspect == m.aspect }
    }

    /// Everything a text speaks of.
    static func aspects(in text: String) -> Set<Aspect> { tokens(text).reduce(into: []) { $0.formUnion(aspects(of: $1.lower)) } }

    // MARK: Settling one detail

    /// What the DM says of one detail, once it's known: members differ in it, or they all have it.
    struct Settle: Equatable {
        var trait: String
        var differs: Bool
        /// The describing words in the shared text, lowercase, without the part.
        var words: [String]
        /// What it varies between, for a trait that had no range; or, when all have it, the range without it.
        var range: String?
    }

    /// The words of a text, lowercase.
    static func words(of text: String) -> [String] { tokens(text).map(\.lower) }

    /// Whether these words speak of the part itself ("fish tail" for a tail).
    static func namesPart(_ words: [String], trait: String) -> Bool {
        guard let part = Subject(trait: trait)?.part else { return false }
        return words.contains { part.contains(singular($0)) }
    }

    /// Whether two traits are about the same part, under whatever names ("hair", "hair colour").
    static func samePart(_ a: String, _ b: String) -> Bool {
        guard let x = Subject(trait: a), let y = Subject(trait: b) else { return a.lowercased() == b.lowercased() }
        return x.part == y.part && (!x.part.isEmpty || x.named == y.named)
    }

    /// The trait in `varies` that these words are about, whatever name was sent for it. Nil: none leaves that open.
    static func trait(_ sent: String, words: [String], in varies: [String: String]) -> String? {
        let about = aspects(in: words.joined(separator: " "))
        let same = varies.keys.sorted().filter { samePart($0, sent) && !varying(trait: $0, range: varies[$0] ?? "").isDisjoint(with: about) }
        return same.first { $0.lowercased() == sent.lowercased() } ?? same.first ?? varies.keys.first { $0.lowercased() == sent.lowercased() }
    }

    /// Whether the trait's own name says what it is about ("horn shape", "build").
    static func namesAspect(_ trait: String) -> Bool { words(of: trait).last.map { names[$0] != nil } ?? false }

    /// What a varying trait leaves open.
    static func varying(trait: String, range: String) -> Set<Aspect> { Subject(trait: trait)?.varying(range) ?? [] }

    /// The range with these words in it, so members who have them still fit.
    static func range(_ range: String, with words: [String]) -> String {
        let has = Set(tokens(range).map(\.lower)).union(joiners)
        return words.allSatisfy { has.contains($0) } ? range : range + ", " + words.joined(separator: " ")
    }

    /// The range with nothing left of one aspect ("black or silver; short to long" without the colour is "short to
    /// long"). Empty: it spoke of nothing else. Nil: a part of it says something not known here too ("black at the
    /// tips"), so what would stay can't be told.
    static func range(_ range: String, without aspect: Aspect) -> String? {
        func isJoiner(_ w: String) -> Bool { joiners.contains(w.lowercased()) || breaks.contains(w.lowercased()) }
        func isAbout(_ w: String) -> Bool { aspects(of: w.lowercased()).contains(aspect) || names[w.lowercased()] == aspect }
        /// These go with the word they stand before.
        func leans(_ w: String) -> Bool { modifiers.contains(w.lowercased()) || w.lowercased() == "any" }
        func isKnown(_ w: String) -> Bool { describes(w.lowercased()) || isJoiner(w) || names[w.lowercased()] != nil || leans(w) }

        var out = "", gap = ""
        for (n, part) in range.split(omittingEmptySubsequences: false, whereSeparator: { ",;".contains($0) }).enumerated() {
            if n > 0, gap != ";" { gap = String(range[range.index(before: part.startIndex)]) }
            var words = part.split(whereSeparator: \.isWhitespace).map(String.init)
            if words.contains(where: isAbout) {
                guard words.allSatisfy(isKnown) else { return nil }
                var kept: [String] = []
                for (i, w) in words.enumerated() where !isAbout(w) {
                    if leans(w), words[i...].first(where: { !leans($0) }).map(isAbout) ?? true { continue }
                    if isJoiner(w), kept.last.map(isJoiner) ?? true { continue }
                    kept.append(w)
                }
                while let last = kept.last, isJoiner(last) { kept.removeLast() }
                words = kept
            }
            guard !words.isEmpty else { continue }
            out += (out.isEmpty ? "" : gap + " ") + words.joined(separator: " ")
            gap = ""
        }
        return out
    }

    /// Whether the new range is the old one with words taken out, and nothing else.
    static func onlyLoses(_ new: String, from old: String) -> Bool {
        var rest = words(of: old)[...]
        for w in words(of: new) {
            guard let i = rest.firstIndex(of: w) else { return false }
            rest = rest[(i + 1)...]
        }
        return true
    }

    /// Whether the overlap's words stand together among these.
    static func has(_ words: [String], _ o: Overlap) -> Bool {
        let part = o.words.map { $0.lowercased() }
        guard !part.isEmpty, part.count <= words.count else { return false }
        return (0...(words.count - part.count)).contains { Array(words[$0..<($0 + part.count)]) == part }
    }

    /// Whether these overlaps' words together are all of these.
    static func cover(_ words: [String], _ hits: [Overlap]) -> Bool {
        var found: Set<Int> = []
        for o in hits where !o.words.isEmpty && o.words.count <= words.count {
            let part = o.words.map { $0.lowercased() }
            for i in 0...(words.count - part.count) where Array(words[i..<(i + part.count)]) == part { found.formUnion(i..<(i + part.count)) }
        }
        return found.count == words.count
    }

    // MARK: Words

    private static let lists: [Aspect: Set<String>] = [
        .colour: ["black", "white", "grey", "gray", "silver", "gold", "golden", "red", "brown", "blond", "blonde", "blue", "green",
                  "violet", "purple", "amber", "copper", "bronze", "crimson", "scarlet", "olive", "moss", "ochre", "rust", "pink",
                  "orange", "yellow", "auburn", "tan", "pale", "dark", "ivory", "ebony", "pearl", "coral", "jade", "emerald", "teal",
                  "turquoise", "indigo", "ash", "ashen", "obsidian", "verdigris", "slate", "ginger", "chestnut", "hazel", "cream"],
        .length: ["long", "short", "cropped", "length"],
        .shape: ["curled", "curly", "straight", "wavy", "pointed", "round", "rounded", "hooked", "curved", "swept", "branching",
                 "spiral", "forked", "blunt"],
        .pattern: ["striped", "spotted", "banded", "mottled", "plain", "speckled", "dappled", "patterned"],
        .build: ["lean", "massive", "slight", "heavy", "slender", "stocky", "muscled", "muscular", "thin", "broad", "bulky", "wiry",
                 "burly", "lithe", "slim", "stout"],
        .size: ["tall", "short", "small", "tiny", "huge", "large", "big", "little", "towering"],
    ]
    /// The aspects by name, as a trait ("horn shape") or in a range ("any length").
    private static let names: [String: Aspect] = [
        "colour": .colour, "color": .colour, "colours": .colour, "colors": .colour, "coloured": .colour, "colored": .colour,
        "colouring": .colour, "coloring": .colour, "length": .length, "lengths": .length, "shape": .shape, "shapes": .shape,
        "pattern": .pattern, "patterns": .pattern, "build": .build, "size": .size, "sizes": .size, "height": .size]
    private static let joiners: Set<String> = ["to", "or"]
    private static let modifiers: Set<String> = ["very", "deep", "bright", "faintly", "slightly", "mostly", "heavily"]
    /// A clause with one of these doesn't say one thing of every member.
    private static let vague: Set<String> = ["every", "any", "all", "each", "no", "not", "without", "never", "often", "sometimes",
                                             "usually", "some", "many", "most", "may", "can", "various", "different"]
    private static let placeWords: Set<String> = ["from", "on", "at", "below", "above", "along", "around", "down", "across", "behind", "over"]
    private static let people: Set<String> = ["people", "peoples", "person", "persons", "folk", "humanoid", "humanoids", "beings"]
    /// Said alone of a member, these say nothing: everyone has one.
    private static let everyones: Set<String> = ["skin", "hair", "eye", "face", "body"]
    private static let uncounted: Set<String> = ["skin", "hair", "fur", "plumage"]

    private static func aspects(of word: String) -> Set<Aspect> {
        // "grey-green" and "ash-blond" are colours by their last half; "black-tipped" is none.
        let last = word.split(separator: "-").last.map(String.init) ?? word
        var out = Set(lists.filter { $0.value.contains(last) }.map(\.key))
        if word.contains("-"), let named = names[last] { out.insert(named) }
        return out
    }

    private static func describes(_ word: String) -> Bool {
        !aspects(of: word).isEmpty || modifiers.contains(word) || joiners.contains(word)
    }

    private static func singular(_ word: String) -> String {
        word.count > 3 && word.hasSuffix("s") && !word.hasSuffix("ss") ? String(word.dropLast()) : word
    }

    /// What a varying trait is about: a part, or the whole person.
    private struct Subject {
        /// Singular, lowercase. Empty: the whole person.
        var part: [String]
        /// The one aspect its name says ("horn shape").
        var named: Aspect?

        init?(trait: String) {
            var words = trait.lowercased().split { !($0.isLetter || $0.isNumber) }.map(String.init)
            named = words.last.flatMap { KindSplit.names[$0] }
            if named != nil { words.removeLast() }
            part = words.map { KindSplit.singular($0) }
            let person = part.isEmpty || part == ["body"]
            if named == .build || named == .size {
                // The size of a part isn't judged: "huge tusks" may be a matter of length, shape or both.
                guard person else { return nil }
                part = []
            } else if person {
                return nil
            }
        }

        func varying(_ range: String) -> Set<Aspect> {
            if let named, !part.isEmpty { return [named] }
            var out: Set<Aspect> = []
            for t in KindSplit.tokens(range) {
                out.formUnion(KindSplit.aspects(of: t.lower))
                if let a = KindSplit.names[t.lower] { out.insert(a) }
            }
            if part.isEmpty {
                out.formIntersection([.build, .size])
                if let named { out.insert(named) }
            } else {
                out.subtract([.build, .size])
            }
            return out
        }

        /// Where the part stands at the end of what its clause says of it: the clause ends there, or says where it is.
        func spots(in t: [Token], clause c: Range<Int>) -> [Range<Int>] {
            var out: [Range<Int>] = []
            let count = max(part.count, 1)
            if c.count >= count {
                for i in c.lowerBound...(c.upperBound - count) {
                    let end = i + count
                    let match = part.isEmpty ? KindSplit.people.contains(t[i].lower)
                        : t[i..<end].map { KindSplit.singular($0.lower) } == part
                    if match, end == c.upperBound || KindSplit.placeWords.contains(t[end].lower) { out.append(i..<end) }
                }
            }
            // "tall and slender": a clause of nothing but describing words is about the whole person.
            if part.isEmpty, out.isEmpty, c.allSatisfy({ KindSplit.describes(t[$0].lower) }) {
                out.append(c.upperBound..<c.upperBound)
            }
            return out
        }
    }

    // MARK: Reading a phrase

    private struct Token {
        var range: Range<String.Index>
        var lower: String
        /// It starts a clause.
        var starts: Bool
    }

    private static let breaks: Set<String> = ["and", "with", "but", "while"]

    private static func tokens(_ text: String) -> [Token] {
        var out: [Token] = [], starts = true, i = text.startIndex
        while i < text.endIndex {
            let ch = text[i]
            guard ch.isLetter || ch.isNumber else {
                if !ch.isWhitespace, ch != "-", ch != "'", ch != "’" { starts = true }
                i = text.index(after: i)
                continue
            }
            var j = i
            while j < text.endIndex, text[j].isLetter || text[j].isNumber || text[j] == "-" || text[j] == "'" || text[j] == "’" {
                j = text.index(after: j)
            }
            let lower = text[i..<j].lowercased()
            if breaks.contains(lower) {
                starts = true
            } else {
                out.append(Token(range: i..<j, lower: lower, starts: starts))
                starts = false
            }
            i = j
        }
        return out
    }

    private static func clauses(_ t: [Token]) -> [Range<Int>] {
        let heads = t.indices.filter { t[$0].starts }
        return heads.indices.map { heads[$0]..<($0 + 1 < heads.count ? heads[$0 + 1] : t.count) }
    }

    private static func isVague(_ t: [Token], _ c: Range<Int>) -> Bool { c.contains { vague.contains(t[$0].lower) } }

    /// The first of the describing words that run up to the part.
    private static func chainStart(_ t: [Token], before end: Int, clause c: Range<Int>) -> Int {
        var i = end
        while i > c.lowerBound, describes(t[i - 1].lower) { i -= 1 }
        while i < end, joiners.contains(t[i].lower) { i += 1 }
        return i
    }

    private static func hits(in text: String, trait: String, range: String, place: Place) -> [Overlap] {
        guard let subject = Subject(trait: trait) else { return [] }
        let varying = subject.varying(range)
        guard !varying.isEmpty else { return [] }
        let t = tokens(text)
        var out: [Overlap] = []
        for c in clauses(t) where !isVague(t, c) {
            for spot in subject.spots(in: t, clause: c) {
                // Only a must-show item is all about the member; in the look, bare words may belong to anything.
                if spot.isEmpty, place == .look { continue }
                let chain = chainStart(t, before: spot.lowerBound, clause: c)
                guard chain < spot.lowerBound else { continue }
                if !spot.isEmpty, sharesWords(t, chain: chain, spot: spot, clause: c, in: text) { continue }
                for aspect in Aspect.allCases where varying.contains(aspect) {
                    guard let found = stretch(of: aspect, in: t, chain..<spot.lowerBound) else { continue }
                    let last = spot.isEmpty ? spot.lowerBound - 1 : spot.upperBound - 1
                    let words = t[found].map { String(text[$0.range]) }
                    let part = spot.isEmpty ? "" : String(text[t[spot.lowerBound].range.lowerBound..<t[last].range.upperBound])
                    let phrase = String(text[t[chain].range.lowerBound..<t[last].range.upperBound])
                    out.append(Overlap(trait: trait, aspect: aspect, words: words, part: part, phrase: phrase, place: place,
                                       isCovered: isCovered(words, aspect: aspect, by: range)))
                }
            }
        }
        return out
    }

    private static func isCovered(_ words: [String], aspect: Aspect, by range: String) -> Bool {
        let r = tokens(range).map(\.lower)
        // "any length" covers every length.
        if r.indices.contains(where: { r[$0] == "any" && $0 + 1 < r.count && names[r[$0 + 1]] == aspect }) { return true }
        return words.map { $0.lowercased() }.allSatisfy { joiners.contains($0) || r.contains($0) }
    }

    /// "black and white fur", "long, curled horns", "silver hair and eyes": the words may reach over the "and" or
    /// the comma, so what one part has can't be told.
    private static func sharesWords(_ t: [Token], chain: Int, spot: Range<Int>, clause c: Range<Int>, in text: String) -> Bool {
        if chain == c.lowerBound, chain > 0, describes(t[chain - 1].lower) {
            let gap = between(t, chain, in: text)
            if !gap.contains("with"), !endsSentence(gap) { return true }
        }
        let next = c.upperBound
        guard spot.upperBound == next, next < t.count, between(t, next, in: text).contains("and") else { return false }
        return next + 1 == t.count || t[next + 1].starts
    }

    /// The first unbroken stretch of words of one aspect, with the joiners inside it and a "deep" or "very" before it.
    private static func stretch(of aspect: Aspect, in t: [Token], _ chain: Range<Int>) -> Range<Int>? {
        guard var start = chain.first(where: { aspects(of: t[$0].lower).contains(aspect) }) else { return nil }
        var end = start + 1, i = end
        while i < chain.upperBound {
            let word = t[i].lower
            if aspects(of: word).contains(aspect) { end = i + 1 } else if !joiners.contains(word), !modifiers.contains(word) { break }
            i += 1
        }
        while start > chain.lowerBound, modifiers.contains(t[start - 1].lower) { start -= 1 }
        return start..<end
    }

    /// What stands between a word and the one before it, lowercase.
    private static func between(_ t: [Token], _ i: Int, in text: String) -> String {
        text[t[i - 1].range.upperBound..<t[i].range.lowerBound].lowercased()
    }

    private static func endsSentence(_ gap: String) -> Bool { gap.contains { ".;:".contains($0) } }

    // MARK: Taking words out

    private static func cut(_ gone: Range<Int>, clause c: Range<Int>, subject: Subject, tokens t: [Token], from text: String) -> String? {
        let left = c.filter { !gone.contains($0) }.map { singular(t[$0].lower) }
        let nothingSaid = left.isEmpty || (left.count == 1 && left == subject.part && everyones.contains(left[0]))
        let hasBefore = c.lowerBound > 0, hasAfter = c.upperBound < t.count
        let before = hasBefore ? between(t, c.lowerBound, in: text) : ".", after = hasAfter ? between(t, c.upperBound, in: text) : "."
        let dropped: Range<String.Index>
        if nothingSaid, !after.contains("with") {
            // The whole clause goes, with the one joining word that is no longer needed.
            let withNext = hasAfter && (endsSentence(before) || (before.contains("with") && !endsSentence(after)))
            if withNext {
                dropped = t[c.lowerBound].range.lowerBound..<t[c.upperBound].range.lowerBound
            } else if hasBefore {
                dropped = t[c.lowerBound - 1].range.upperBound..<t[c.upperBound - 1].range.upperBound
            } else {
                return nil
            }
        } else if gone.upperBound == c.upperBound, gone.lowerBound > c.lowerBound {
            dropped = t[gone.lowerBound - 1].range.upperBound..<t[gone.upperBound - 1].range.upperBound
        } else if gone.upperBound < t.count {
            dropped = t[gone.lowerBound].range.lowerBound..<t[gone.upperBound].range.lowerBound
        } else {
            dropped = t[gone.lowerBound].range.lowerBound..<t[gone.upperBound - 1].range.upperBound
        }
        var out = text
        out.removeSubrange(dropped)
        out = out.trimmingCharacters(in: .whitespaces)
        guard out.contains(where: { $0.isLetter }) else { return nil }
        // A text that began with a capital still does.
        if text.first(where: { $0.isLetter })?.isUppercase == true, let f = out.first { out = f.uppercased() + out.dropFirst() }
        return out
    }
}
