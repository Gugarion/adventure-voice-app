import Foundation

/// An intimate scene is only painted when everyone in it is known to be an adult: not with anyone under 18, of an
/// age nobody gave, or described like a child. When in doubt there is no picture. It judges the storyteller's own
/// words, before AdultLooks calls anybody a woman or a man.
enum IntimateSceneRules {
    /// `people`: every character in view, with the look the story has of them (not AdultLooks' version). `named`:
    /// every key the storyteller listed as being there; `place`: the place's key.
    static func allowsPicture(_ scene: String, people: [AdultLooks.Person], named: [String] = [], place: String? = nil) -> Bool {
        guard isIntimate(scene) else { return true }
        guard !people.isEmpty, !has(childlike, scene), !has(unknown, scene) else { return false }
        // Someone listed or marked whom the story keeps no page for has no known age.
        let known = Set(people.map { $0.key.lowercased() } + [place?.lowercased()].compactMap { $0 })
        guard (named + marks(scene)).allSatisfy({ known.contains($0.lowercased()) }) else { return false }
        for p in people {
            guard AdultLooks.isKnownAdult(p) else { return false }
        }
        if people.count == 1, takesTwo(scene, only: people[0].facts.sex) { return false }
        // Someone the scene shows who can't be told to be one of them has no known age.
        return !AdultLooks.scene(scene, people: people).hasStrangers
    }

    /// Whether a second person is there, with only one known.
    private static func takesTwo(_ scene: String, only sex: AdultLooks.Sex?) -> Bool {
        if has(mutual, scene) || has(closeness, scene) || has(together, scene) { return true }
        switch sex {
        case .female: return has(#"\b(?:he|him|his)\b"#, scene)
        case .male: return has(#"\b(?:she|her|hers)\b"#, scene)
        case nil: return has(#"\b(?:he|him|his|she|her|hers)\b"#, scene)
        }
    }

    private static func marks(_ scene: String) -> [String] {
        scene.split(separator: "@", omittingEmptySubsequences: false).dropFirst()
            .map { String($0.prefix { $0.isLetter || $0.isNumber || $0 == "-" || $0 == "_" }) }.filter { !$0.isEmpty }
    }

    /// Read broadly: a kiss counts, and so does closeness in bed.
    static func isIntimate(_ scene: String) -> Bool {
        has(intimate, scene) || has(closeness, scene) && (has(bed, scene) || has(blanket, scene) || has(bare, scene))
            || has(together, scene) && (has(bed, scene) || has(bare, scene))
    }

    /// People nobody has told us about.
    private static let unknown = #"\b(?:strangers?|someone|somebody|anyone|companions?|figures?|silhouettes?|onlookers?|crowds?|people|others|everyone)\b"#
    /// What one person doesn't do alone, and the words for another one.
    private static let mutual = #"\b(?:kiss\w*|caress\w*|fondl\w*|grop\w*|straddl\w*|seduc\w*|lovers?|love|flirt\w*|sex|couples?|pair|partners?|husband|wife|bride|groom|spouse|two|both|another|each\s+other|one\s+another|they|them|lips)\b"#

    private static let garment = #"(?:dress|gown|shirt|bodice|robes?|blouse|chemise|shift|nightgown|nightdress|nightshirt|tunic|corset|trousers|breeches|skirt|clothes|clothing)"#
    private static let intimate = [
        #"\b(?:nak(?:ed|edness)|nud(?:e|es|ity)|topless|undress\w*|unclothed|disrob\w*|half-dressed|underwear|underclothes|lingerie|negligee|corset)\b"#,
        #"\b(?:kiss\w*|caress\w*|fondl\w*|grop\w*|straddl\w*|seduc\w*|sensual\w*|erotic\w*|sexual\w*|sex|lust(?:s|ed|ing|ful|fully)?|intimate\w*|lovers?|lovemaking|ma(?:ke|kes|de|king)\s+love|passionate\w*|flirt\w*|cleavage|breasts?|nipples?|buttocks|bosom)\b"#,
        #"\barous(?:al|ed|ing)\b(?!\s+(?:[\w'’-]+\s+)?(?:suspicions?|anger|curiosity|interest|attention|fears?|from))|\bbare[\s-]?(?:chest|breast|skin|leg|bod)\w*"#,
        #"\bstrip(?:s|ped|ping)?\s+(?:off|naked|down|bare|out\s+of|her|him|his|them|their|each)\b|\bstripped\b(?!\s+(?:of|bark|branch\w*|trees?|wood|walls?|paint))"#,
        #"\blips\s+(?:[\w'’-]+\s+)?(?:meet|met|touch\w*|brush\w*|press\w*|lock\w*)\b"#,
        #"\b(?:unlac|unbutton|unfasten|untie|unty|undo)\w*\s+(?:her|his|their|the|an?|[\w-]+['’]s)\s+(?:[\w'’-]+\s+){0,2}"# + garment + #"\b"#,
        #"\b(?:slip|slid|pull|push|eas|tug|peel|tak|drop|shrug)\w*\s+(?:[\w'’-]+\s+){0,3}"# + garment + #"\s+(?:[\w'’-]+\s+){0,2}(?:off|open|down)\b(?!\s+from)|\b(?:slip|step|shrug|climb)\w*\s+out\s+of\s+(?:her|his|their|the|an?)\s+(?:[\w'’-]+\s+){0,2}"# + garment + #"\b"#,
        #"\b(?:trail|run|slid|brush)\w*\s+(?:his|her|their|a)\s+(?:hands?|fingers?|fingertips|lips)\s+(?:down|up|along|over|across)\s+(?:her|his|their|each\s+other['’]s|bare|[\w-]+['’]s)\s+(?:[\w'’-]+\s+){0,2}(?:back|spine|neck|throat|chest|waist|hips?|thighs?|legs?|skin|body|sides?|shoulders?|belly|stomach|collarbone|lips|"# + garment + #")\b"#,
        #"(?:\b(?:lie|lies|lying|lay|limbs|bodies|legs|arms|they|couple|sit|sits|sitting|asleep|sleep\w*)|@[\w-]+)\s+(?:[\w'’-]+\s+){0,2}entwin\w*|\bentwined\s+(?:limbs|bodies|legs|in|on|under|together|with\s+(?:him|her|them|each))\b"#,
    ].joined(separator: "|")
    private static let bed = #"\b(?:bed|beds|bedroom|bedchamber|mattress|bath|bathtub|bath(?:e|es|ed|ing))\b"#
    /// Two children under one are only cold.
    private static let blanket = #"\b(?:bedroll|bunk|sheets|blankets?)\b"#
    private static let bare = #"\b(?:bare(?!\s+(?:feet|foot|hands?|head|stone|earth|ground|rock|floor|walls?|trees?|branch))|shirtless|blush\w*|flushed|thighs?|moan\w*|unlac\w+(?!\s+(?:his|her|their|the)\s+(?:boots?|shoes?))|unbutton\w*|nightgown|nightdress|nightshirt)\b"#
    private static let closeness = #"\b(?:embrac\w*|cuddl\w*|entwin\w*|entangl\w*|tangled|nestl\w*|snuggl\w*|spoon\w*|pressed\s+(?:against|close)|against\s+(?:his|her|their)\s+(?:chest|body)|in\s+(?:his|her|their|each\s+other['’]s)\s+arms|draped|on\s+(?:his|her|their)\s+lap)\b"#

    private static let together = #"\b(?:together|side\s+by\s+side)\b"#

    /// Words for a child, or for someone who looks like one.
    static func isChildlike(_ look: String) -> Bool { has(childlike, look) }

    private static let childlike = [
        #"\b(?:girl\w*|boy\w*|child\w*|kids?|lads?|lass\w*|toddler\w*|infants?|bab(?:y|ies)|baby[\s-]?faced|youthful|doll-?like|teen\w*|adolescen\w*|preteens?|youngsters?|urchins?|waifs?|schoolgirls?|schoolboys?|minors?|underage|juvenile|pubescent)\b"#,
        #"\b(?:small|tiny|little|undersized),?\s+(?:(?!(?:and|with|of|in)\b)[\w-]+,?\s+){0,3}(?:woman|man|person|figure|frame|body|build|stature|creature)\b"#,
        #"\b(?:looks?|appears?|seems?)\s+(?:much\s+)?(?:younger|too\s+young|barely)\b"#,
    ].joined(separator: "|")

    private static func has(_ pattern: String, _ text: String) -> Bool {
        text.range(of: pattern, options: [.regularExpression, .caseInsensitive]) != nil
    }
}
