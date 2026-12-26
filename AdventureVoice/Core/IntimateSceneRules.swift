import Foundation

/// An intimate scene is only painted when everyone in it is known to be an adult: not with anyone under 18, of an
/// age nobody gave, or described like a child. When in doubt there is no picture. It judges the storyteller's own
/// words, before AdultLooks calls anybody a woman or a man.
enum IntimateSceneRules {
    /// `people`: every character in view, with the look the story has of them (not AdultLooks' version).
    static func allowsPicture(_ scene: String, people: [AdultLooks.Person]) -> Bool {
        guard isIntimate(scene) else { return true }
        guard !people.isEmpty, !has(childlike, scene) else { return false }
        for p in people {
            guard p.facts.stage == .adult, AdultLooks.ageIsKnown(p), !has(childlike, p.look) else { return false }
        }
        // Someone the scene shows who can't be told to be one of them has no known age.
        return !AdultLooks.scene(scene, people: people).hasStrangers
    }

    /// Read broadly: a kiss counts, and so does closeness in bed.
    static func isIntimate(_ scene: String) -> Bool {
        has(intimate, scene) || has(closeness, scene) && (has(bed, scene) || has(bare, scene))
    }

    private static let intimate = [
        #"\b(?:nak(?:ed|edness)|nud(?:e|es|ity)|topless|undress\w*|unclothed|disrob\w*|half-dressed|underwear|underclothes|lingerie|negligee|corset)\b"#,
        #"\b(?:kiss\w*|caress\w*|fondl\w*|grop\w*|straddl\w*|seduc\w*|sensual\w*|erotic\w*|sexual\w*|sex|lust\w*|arous\w*|moan\w*|intimate\w*|lovers?|lovemaking|making\s+love|passionate\w*|flirt\w*|cleavage|breasts?|nipples?|buttocks|thighs?|bosom)\b"#,
        #"\bbare[\s-]?(?:chest|breast|skin|back|shoulder|leg|bod)\w*|\bunlac\w+|\bunbutton\w*|\bunfasten\w*\s+(?:her|his|their)\s+(?:dress|bodice|shirt|gown|robe)"#,
        #"\b(?:trail|run|slid|brush)\w*\s+(?:his|her|their|a)\s+(?:hands?|fingers?|fingertips|lips)\s+(?:down|up|along|over|across)\b"#,
    ].joined(separator: "|")
    private static let bed = #"\b(?:bed|beds|bedroom|bedchamber|bedroll|bunk|mattress|sheets|blankets?|bath|bathtub|bathing)\b"#
    private static let bare = #"\b(?:bare(?!\s+(?:feet|foot|hands?|head|stone|earth|ground|rock|floor|walls?|trees?|branch))|shirtless|blush\w*|flushed)\b"#
    private static let closeness = #"\b(?:embrac\w*|cuddl\w*|entwin\w*|entangl\w*|tangled|nestl\w*|snuggl\w*|spoon\w*|together|pressed\s+(?:against|close)|against\s+(?:his|her|their)\s+(?:chest|body)|in\s+(?:his|her|their|each\s+other['’]s)\s+arms|draped|on\s+(?:his|her|their)\s+lap)\b"#

    /// Words for a child, or for someone who looks like one.
    private static let childlike = [
        #"\b(?:girl\w*|boy\w*|child\w*|kids?|lads?|lass\w*|toddler\w*|infants?|bab(?:y|ies)|baby[\s-]?faced|youthful|doll-?like|teen\w*|adolescen\w*|preteens?|youngsters?|urchins?|waifs?|schoolgirls?|schoolboys?|minors?|underage|juvenile|pubescent)\b"#,
        #"\b(?:small|tiny|little|undersized),?\s+(?:(?!(?:and|with|of|in)\b)[\w-]+,?\s+){0,3}(?:woman|man|person|figure|frame|body|build|stature|creature)\b"#,
        #"\b(?:looks?|appears?|seems?)\s+(?:much\s+)?(?:younger|too\s+young|barely)\b"#,
    ].joined(separator: "|")

    private static func has(_ pattern: String, _ text: String) -> Bool {
        text.range(of: pattern, options: [.regularExpression, .caseInsensitive]) != nil
    }
}
