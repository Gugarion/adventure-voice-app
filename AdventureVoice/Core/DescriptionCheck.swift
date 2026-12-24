import Foundation

/// Guidance on descriptions, so the pictures and the story don't go wrong in ways nobody could see coming.
/// The picture models take every word literally: an art style of "each house represented in its own colours"
/// painted houses into every picture, an "antlered crown" grew real antlers, a companion fox merged with the
/// gnome beside it, and "the crew scramble" with no crew described brought a crowd of strangers. These checks
/// spot the common traps in plain text, instantly and offline; on the host's phone an AI reviewer
/// (DescriptionReview) then reads them with the story around them. It's advice: nothing here ever stops a save
/// or a turn. Plain rules, so they're under test.
enum DescriptionCheck {
    /// What a piece of writing is for.
    enum Field: String {
        case character, species, design, place, vehicle, object, style, lookChange, storyChange

        /// The field for a visual guide entry's kind.
        static func look(kind: String) -> Field {
            switch kind {
            case "character": .character
            case KindRules.kind: .species
            case SharedDesignRules.kind: .design
            case "place": .place
            case "vehicle": .vehicle
            default: .object
            }
        }

        var isLook: Bool { self != .style && self != .storyChange }
        var isBeing: Bool { self == .character || self == .species || self == .lookChange }
    }

    /// One piece of advice: what could go wrong, and what to do about it. Each is one short sentence.
    struct Tip: Hashable, Identifiable {
        var problem: String
        var fix: String
        var id: String { problem }
    }

    /// The reviewer's answer: tips, and the writing with all of them applied, when that makes sense.
    struct Review: Hashable {
        var tips: [Tip] = []
        var rewrite: String? = nil
        var isEmpty: Bool { tips.isEmpty }
    }

    /// A review of writing as it was when checked, so tips are only shown while it still reads that way.
    struct Checked: Hashable {
        var text: String
        var review: Review
        func applies(to current: String) -> Bool { DescriptionCheck.same(text, current) && !review.isEmpty }
    }

    /// The key "Review everything" files the art style's tips under (no visual guide key starts with #).
    static let styleKey = "#style"

    // MARK: Quick checks

    /// The tips plain text can find, most important first.
    static func quick(_ text: String, field: Field) -> [Tip] {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { return [] }
        var tips: [Tip] = []
        switch field {
        case .style:
            tips += styleSubjects(t)
            tips += styleColours(t)
            tips += length(t, field: field)
        case .storyChange:
            break
        default:
            tips += headwear(t)
            if field.isBeing { tips += companion(t) }
            if field == .species { tips += kindShape(t) }
            if field == .design { tips += designTips(t) }
            if field == .place || field == .vehicle { tips += crowd(t) }
            tips += comparison(t)
            if field.isBeing { tips += unseen(t) }
            if field != .lookChange { tips += length(t, field: field) }
        }
        return tips
    }

    /// Nouns that, named in the art style, get painted into every picture.
    private static let styleNouns = #"\b(house(?!\s+style)s?|buildings?|castles?|banners?|flags?|crests?|coats?\s+of\s+arms|heraldry|heraldic|sigils?|emblems?|symbols?|logos?|maps?|lettering|letters|text|runes?|signs?|portraits?)\b"#
    /// Phrases that ask for something to be shown in every picture ("each house in its own colours").
    private static let styleShows = #"\b(each\s+[a-z]+\s+(?:represented|shown|drawn|painted|in\s+its\s+own|with\s+its\s+own)|represented|featuring|depicting|showing)\b"#

    static func styleColours(_ t: String) -> [Tip] {
        guard ArtStyleRules.namesColours(t) else { return [] }
        return [Tip(problem: "Colours named in the art style get painted into everyone's clothes, such as gold flecks on a green cloak.",
                    fix: "Describe the light and mood instead (stormy dusk, warm candlelight), and give each character their colours in their own look.")]
    }

    static func styleSubjects(_ t: String) -> [Tip] {
        let nouns = matches(styleNouns, t)
        let shows = matches(styleShows, t)
        guard !nouns.isEmpty || !shows.isEmpty else { return [] }
        let named = (nouns.isEmpty ? shows : nouns).prefix(2).map { "\"\($0)\"" }.joined(separator: " and ")
        return [Tip(problem: "The painter paints whatever the art style names, so \(named) may show up in every picture.",
                    fix: "Keep the style to how pictures are painted (medium, light, mood), and put a group's colours or sigil in a design on that group's own page.")]
    }

    private static let headwearItems = #"(?:crowns?|circlets?|diadems?|coronets?|tiaras?|helms?|helmets?|headdress(?:es)?|hats?|hoods?|masks?|caps?|headbands?)"#
    private static let animalParts = #"(?:antler(?:ed|s)?|horn(?:ed|s)?|wing(?:ed|s)?|feather(?:ed|s)?|tusk(?:ed|s)?|fang(?:ed|s)?|claw(?:ed|s)?|ears?)"#

    /// An ornament named after a body part ("antlered crown", "helm with horns") grows the real thing.
    static func headwear(_ t: String) -> [Tip] {
        let gap = #"(?:\s+[\w-]+){0,2}?\s+"#
        let found = matches(#"\b"# + animalParts + gap + headwearItems + #"\b"#, t)
            + matches(#"\b"# + headwearItems + #"\s+(?:of|with|made\s+of|shaped\s+like|crowned\s+with)"# + gap + animalParts + #"\b"#, t)
        guard let phrase = found.first else { return [] }
        let part = matches(animalParts, phrase).first?.lowercased() ?? "antler"
        let real = ["antler", "horn", "wing", "feather", "tusk", "fang", "claw"].first { part.hasPrefix($0) }.map { $0 + "s" } ?? "ears"
        return [Tip(problem: "\"\(phrase)\" may be painted as real \(real) growing from the head.",
                    fix: "Describe it by shape and material, such as \"a crown of branching gold spikes\", unless they really have \(real).")]
    }

    private static let animals = #"(?:foxe?s?|wolf|wolves|dogs?|hounds?|cats?|hawks?|falcons?|ravens?|crows?|owls?|horses?|ponies|pony|mules?|monkeys?|parrots?|ferrets?|rats?|mice|mouse|dragons?|snakes?|serpents?|lizards?|birds?|bears?|boars?|goats?|stags?|deer|rabbits?|hares?|frogs?|toads?|beetles?|moths?|bats?|fish|sharks?|crabs?|spiders?|apes?|lions?|tigers?|badgers?|otters?|weasels?|squirrels?)"#

    /// An animal written into someone's look: painted merged with them, or into every picture of them.
    static func companion(_ t: String) -> [Tip] {
        let pattern = #"\b(?:with|and|beside|accompanied\s+by|followed\s+by|riding|rides|astride|carrying|carries|holding)\s+(?:a|an|his|her|their|its)\s+(?:[\w-]+\s+){0,2}?(?:companion|familiar|pet|mount|steed|"# + animals + #")\b"#
        guard let phrase = matches(pattern, t).first else { return [] }
        return [Tip(problem: "An animal in someone's look (\"\(phrase)\") can be painted merged into them, or into every picture of them.",
                    fix: "Give the animal its own entry in Looks and leave it out of this one.")]
    }

    private static let posture = #"\b(upright|two\s+legs|bipedal|humanoid|human-shaped|person-shaped|on\s+all\s+fours|four\s+legs|four-legged|quadruped|six\s+legs|eight\s+legs|walks?\s+like|stands?\s+like|slithers?|swims?|flies|flying|hovers?|legless|no\s+legs|winged)\b"#
    private static let size = #"\b(tall|short|small|tiny|little|huge|giant|gigantic|large|big|towering|height|high|feet|foot|ft|metres?|meters?|inches|knee|waist|chest|shoulder|human-sized|man-sized|child-sized|child-height|stature|stocky|squat|lanky|diminutive|massive|hulking)\b"#

    /// A made-up people needs a shape: without how they stand and how big they are, it drifts to human or to
    /// a plain animal.
    static func kindShape(_ t: String) -> [Tip] {
        var tips: [Tip] = []
        if let animal = matches(#"\b"# + animals + #"(?:-like|-headed|-faced)?\b"#, t).first, matches(posture, t).isEmpty {
            tips.append(Tip(problem: "They're described with an animal (\"\(animal)\") but not how they stand, so they may come out as a plain animal.",
                            fix: "Say whether they walk upright like people or go on four legs."))
        }
        if matches(size, t).isEmpty {
            tips.append(Tip(problem: "Nothing says how big they are, so their size may change from picture to picture.",
                            fix: "Give a size next to a person, such as \"waist-high to a human\" or \"twice a man's height\"."))
        }
        return tips
    }

    private static let writing = #"\b(letters?|lettering|initials?|monograms?|mottos?|words?|text|writing|written|inscriptions?|inscribed|runes?|numbers?|numerals?|digits?|names?)\b"#
    private static let bigCount = #"\b(four|five|six|seven|eight|nine|ten|eleven|twelve|dozens?|scores?|many|countless|numerous|[4-9]|[1-9][0-9]+)\b"#
    private static let carriers = #"\b(banners?|flags?|pennants?|standards?|sails?|signs?|signboards?)\b"#

    /// A shared design is a painted picture: writing in it is removed or garbled, big counts drift between
    /// pictures, and the thing it's on belongs with each entry that shows it ("on": banners, a shield).
    static func designTips(_ t: String) -> [Tip] {
        var tips: [Tip] = []
        if let word = matches(writing, t).first {
            tips.append(Tip(problem: "Pictures never show writing, so \"\(word)\" in a design comes out blank or garbled.",
                            fix: "Describe it only by shapes and colours, such as \"a silver crescent above three black waves\"."))
        }
        if let word = matches(bigCount, t).first {
            tips.append(Tip(problem: "Counts like \"\(word)\" drift from picture to picture.",
                            fix: "Keep to one, two or three of anything, in a few bold shapes."))
        }
        if let word = matches(carriers, t).first {
            tips.append(Tip(problem: "Naming what it's on (\"\(word)\") paints that thing everywhere the design shows.",
                            fix: "Describe the design itself here; it shows in its usual place on each character, place or ship that has it."))
        }
        return tips
    }

    private static let people = #"\b(crowded|crowds?|bustling|thronged|throngs?|packed\s+with|full\s+of|teeming|busy\s+with|crew\s+of|crewed\s+by|manned\s+by|guards?|soldiers|sailors|merchants|workers|villagers|townsfolk|people|patrons|pilgrims|passengers|monks|priests)\b"#

    /// People in a place's look appear in every picture set there.
    static func crowd(_ t: String) -> [Tip] {
        guard let word = matches(people, t).first else { return [] }
        return [Tip(problem: "People in a place's look (\"\(word)\") show up in every picture set there.",
                    fix: "Describe the place itself; the DM adds the people each scene needs.")]
    }

    private static let literal = #"(?:fire|flames?|gold|silver|night|midnight|shadows?|starlight|stars|storms?|ice|snow|smoke|blood|ash|embers?|steel|iron|stone|the\s+sea|the\s+sky)"#

    /// "Hair of flame", "eyes like storms": comparisons get painted as the thing compared.
    static func comparison(_ t: String) -> [Tip] {
        let found = matches(#"\b(?:hair|eyes|skin|face|gaze|beard|mane|wings|scales)\s+(?:like\s+(?:a\s+|an\s+|the\s+)?[\w-]+|of\s+(?:living\s+|pure\s+|molten\s+)?"# + literal + #")\b"#, t)
        guard let phrase = found.first else { return [] }
        return [Tip(problem: "Comparisons like \"\(phrase)\" can be painted literally.",
                    fix: "Say the colour or texture plainly, such as \"bright copper-red hair\".")]
    }

    private static let traits = #"\b(kind(?!\s+of)|kindly|cruel|wise|brave|cunning|honest|loyal|mysterious|legendary|famous|infamous|feared|beloved|former|formerly|once\s+a|used\s+to|haunted|tragic|evil|good-hearted|gentle\s+soul|intelligent|clever|smart|charming|ambitious|lonely|secretive)\b"#

    /// Personality and history don't show in a picture.
    static func unseen(_ t: String) -> [Tip] {
        guard let word = matches(traits, t).first else { return [] }
        return [Tip(problem: "Words about personality or the past, like \"\(word)\", don't show in a picture.",
                    fix: "Say what shows instead, such as \"deep laugh lines\" or \"a soldier's scarred hands\".")]
    }

    /// Too little and every picture guesses differently; too much and the scene is crowded out.
    static func length(_ t: String, field: Field) -> [Tip] {
        let words = t.split(whereSeparator: \.isWhitespace).count
        let (low, high) = field == .style ? (5, 45) : (6, 70)
        if words < low {
            return [Tip(problem: "A very short description lets every picture guess differently.",
                        fix: field == .style ? "Name a medium, the light and a mood, in 10 to 25 words."
                            : "Add a few things that always stay the same: age, build, hair, clothing and its colours.")]
        }
        if words > high {
            return [Tip(problem: "A long description crowds the scene out of the picture.",
                        fix: field == .style ? "Keep the 10 to 25 words about medium, light and mood."
                            : "Keep the 20 to 50 words that matter most.")]
        }
        return []
    }

    // MARK: Notes for the DM

    /// After the DM saves the visual guide: what the quick checks found in the looks it wrote or changed this
    /// time, and the style if it set one. It can save again in the same turn. Nil when there's nothing to say.
    static func dmNote(changed: [(name: String, kind: String, look: String)], style: String?) -> String? {
        var lines: [String] = []
        if let style { lines += quick(style, field: .style).map { "- Art style: \($0.problem) \($0.fix)" } }
        for e in changed where e.kind != KindRules.kind {
            lines += quick(e.look, field: .look(kind: e.kind)).filter { !$0.problem.hasPrefix("A long") && !$0.problem.hasPrefix("A very short") }
                .map { "- \(e.name): \($0.problem) \($0.fix)" }
        }
        guard !lines.isEmpty else { return nil }
        return "Picture check, for you only: these may paint badly.\n" + lines.joined(separator: "\n")
            + "\nIf you agree, save those entries again with save_looks with better wording in this same turn. Keep any wording the player chose, and keep anything that's really meant (a character who truly has horns)."
    }

    private static let groups = #"\b(?:the|a|an)\s+(crew|crowd|mob|guards|soldiers|sailors|townsfolk|villagers|onlookers|workers|army|troops|rest|others|people|gang|bandits|pirates|raiders|men|women|children|locals|patrons|passengers)\b|\b(everyone|everybody)\b"#

    /// A hidden note with the next message when the last scene line named a group without describing it.
    static func sceneNote(_ scene: String) -> String? {
        guard let word = matches(groups, SceneShotRules.plain(scene)).first else { return nil }
        return "[[app]] Picture check on your last scene line: it says \"\(word)\" without how many or what they look like, so the painter fills the picture with strangers. In scene lines, count and describe people in a few words (two sailors in tarred coats), or leave them out."
    }

    // MARK: The reviewer

    /// The reviewer's instructions (DescriptionReview sends them with the asking model).
    static let reviewerRules = """
    You check one piece of writing a player made in the Adventure Together app, where an AI DM tells the story and an AI painter draws its pictures from the visual guide. Give brief, friendly guidance that heads off real problems. It's advice, not a rulebook: the player decides, and most writing is fine as it is.

    How the painter goes wrong (it takes every word literally):
    - It paints every thing it's named. Things named in the art style ("each house represented in its own colours", banners, maps) appear in every picture. A style should only say how pictures are painted: medium, light, mood. Colours listed in a style ("a palette of rust, ivory and teal", "deep blues, nebula reds") get painted into every garment and background (gold flecks on a green cloak, black smudges at a red hem, nebula patches on overalls); each character's colours belong in their own look.
    - Words that name a body part for an object grow the body part: an "antlered crown" becomes antlers growing from the head. Comparisons ("hair of flame") are painted as the thing compared. Ornaments need shape and material.
    - It can't see personality or history ("wise", "a former soldier"), only what shows.
    - An animal or companion written into someone's look gets merged into them or added to every picture of them; it needs its own entry.
    - A made-up people needs how they stand (upright or on four legs), their size next to a human, and what sets them apart from humans, or members drift to human or to a plain animal.
    - A shared design (a sigil, uniform or building style) is added to the look of everything that shows it. It should describe only the design by shape, colour and material: writing in it (letters, mottos) can't be painted, counts above three drift, and naming the thing it's on (a banner) paints that thing everywhere.
    - People written into a place's look ("bustling with merchants") show up in every picture set there.
    - Vague looks change from picture to picture; very long ones crowd out the scene. About 15 to 50 concrete words is best.
    - Writing (names, quotes, what a sign says) is never painted; the app removes it, so that's fine.

    How the story goes wrong (for a change the host asks of the story): it contradicts what's already happened in the notes, crosses the table's content settings or hard lines, decides what a player's character does or feels, or skips past the story instead of steering it.

    Also check the writing against the context: a member's look contradicting its kind, a look nearly the same as another character's, a look or style that doesn't fit the story's world.

    Reply with only this JSON and nothing else: {"tips":[{"problem":"...","fix":"..."}],"rewrite":"..."}
    - 0 to 3 tips, most important first. Each problem and fix is one short plain sentence to the player. No tips when it's fine. Never comment on grammar, spelling, wording or taste.
    - rewrite: the player's writing with every tip applied, keeping their meaning, details and as much of their wording as possible, at a similar length. An empty string when there are no tips, and always for a story change.
    - Quick checks may be listed: automatic hints that can be wrong. Keep the ones that matter, in your own words, and drop the rest.
    """

    /// What the reviewer is told the writing is.
    static func what(_ field: Field, name: String?) -> String {
        let n = name ?? ""
        switch field {
        case .character: return "The fixed look of \(n.isEmpty ? "a character" : n), a character. Every picture of them is painted from it."
        case .design: return "\(n.isEmpty ? "A shared design" : n), a shared design (a sigil, emblem, uniform, pattern or building style). It's added to every picture of each character, people, place or vehicle that shows it."
        case .species: return "What every one of the \(n.isEmpty ? "made-up people" : n) looks like: a made-up people or species. It goes ahead of each member's own look in every picture."
        case .place: return "The fixed look of \(n.isEmpty ? "a place" : n), a place. Every picture set there is painted from it."
        case .vehicle: return "The fixed look of \(n.isEmpty ? "a vehicle" : n), a vehicle."
        case .object: return "The fixed look of \(n.isEmpty ? "an object" : n), an object."
        case .style: return "The art style for every picture in the story."
        case .lookChange: return "How a player's character looks now, sent to the DM to write into their look."
        case .storyChange: return "A change the host asks the DM to make to the story, out of game."
        }
    }

    /// The request for one piece of writing.
    static func request(_ text: String, field: Field, name: String?, quick: [Tip], context: String) -> String {
        var parts = ["What it is: " + what(field, name: name), "The writing:\n<<<\n\(text)\n>>>"]
        if !quick.isEmpty { parts.append("Quick checks:\n" + quick.map { "- \($0.problem) \($0.fix)" }.joined(separator: "\n")) }
        if !context.isEmpty { parts.append("Context:\n" + context) }
        return parts.joined(separator: "\n\n")
    }

    /// The reviewer's reply, read leniently. Anything unreadable gives back the quick tips, so the player
    /// still gets those.
    static func parse(_ reply: String, original: String, field: Field, quick: [Tip]) -> Review {
        guard let start = reply.firstIndex(of: "{"), let end = reply.lastIndex(of: "}"), start < end,
              let json = JSON.parse(String(reply[start...end])) else { return Review(tips: quick) }
        let tips = (json["tips"]?.arrayValue ?? []).compactMap { t -> Tip? in
            let p = (t["problem"]?.stringValue ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            let f = (t["fix"]?.stringValue ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            return p.isEmpty ? nil : Tip(problem: p, fix: f)
        }
        var rewrite = (json["rewrite"]?.stringValue ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        if tips.isEmpty || field == .storyChange || same(rewrite, original) { rewrite = "" }
        return Review(tips: Array(tips.prefix(3)), rewrite: rewrite.isEmpty ? nil : rewrite)
    }

    /// Equal but for spaces, case and a final full stop.
    static func same(_ a: String, _ b: String) -> Bool {
        func n(_ s: String) -> String {
            var t = s.lowercased().split(whereSeparator: \.isWhitespace).joined(separator: " ")
            while t.hasSuffix(".") { t.removeLast() }
            return t
        }
        return n(a) == n(b)
    }

    // MARK: Helpers

    /// Every match of a pattern, case ignored, in order.
    static func matches(_ pattern: String, _ text: String) -> [String] {
        guard let re = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else { return [] }
        return re.matches(in: text, range: NSRange(text.startIndex..., in: text)).compactMap {
            Range($0.range, in: text).map { String(text[$0]) }
        }
    }
}
