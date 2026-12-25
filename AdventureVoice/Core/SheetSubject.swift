import Foundation

/// Whose reference sheet it is, in the words the story has for them, to tell a person from an animal. An uneven
/// background is edited away on a person's sheet, where that kept every body whole; the same edit cost wolves their
/// hind legs (PC tests, 2026-12-24). So only one sign makes it a person's: someone calls them one, or their kind, or
/// names their trade.
/// Clothes and an upright stand don't, since a warhorse wears armour and a wolf's ears stand upright. In doubt it's an
/// animal, whose sheet is painted anew.
struct SheetSubject {
    /// What's known of the people or creature kind they belong to.
    struct Kind {
        var name: String
        var look: String = ""
        /// Traits every member shows. The storyteller puts marking ones here rather than in the look.
        var mustShow: [String] = []
        /// What the world's page about the kind is filed as; nil without a page.
        var page: WorldEntry.Kind? = nil
    }

    /// The words the sheet is painted from.
    var look: String
    /// What the world's page about them is filed as; nil without a page.
    var page: WorldEntry.Kind? = nil
    /// Nil for someone the story names no kind for. A kind it only names has nothing but its name.
    var kind: Kind? = nil

    /// A page is believed only when it says creature: an older story filed everyone as people, its animals too.
    var isPerson: Bool {
        guard page != .creature, kind?.page != .creature else { return false }
        let shared = kind.map { ([$0.look] + $0.mustShow).joined(separator: ". ") } ?? ""
        guard !Self.hasAnimalBody(look), !Self.hasAnimalBody(shared) else { return false }
        let own = Self.firstSign(look)
        if own == .animal { return false }        // whatever their kind does
        if let kind, KindRules.isHuman(kind.name) { return true }        // "a necklace of talons" says nothing about their feet
        guard !CharacterPhotoRules.hasAnimalFeet(look), !CharacterPhotoRules.hasAnimalFeet(shared) else { return false }
        let ofTheKind = [Self.firstSign(kind?.name ?? "", isName: true), Self.firstSign(shared)]
        return !ofTheKind.contains(Sign.animal) && (own == .person || ofTheKind.contains(Sign.person))
    }

    // MARK: The words

    enum Sign { case person, animal }

    /// What the first words that tell say: a wolf beside a woman is a wolf, a woman with a tame hawk a woman.
    /// Taken part by part, since a look can be a row of short traits ("Adult. A lean grey wolf. Eyes: amber.").
    static func firstSign(_ text: String, isName: Bool = false) -> Sign? {
        let own = text.replacingOccurrences(of: someoneElse, with: "", options: [.regularExpression, .caseInsensitive])
        for part in own.split(whereSeparator: { ".,;:()–—".contains($0) || $0.isNewline }).map(String.init) {
            if has(animalFirst, part) { return .animal }
            if has(personFirst, part) || has(aPeople, part) || isName && has(peopleLast, part) { return .person }
        }
        return nil
    }

    private static func has(_ pattern: String, _ text: String) -> Bool {
        text.range(of: pattern, options: [.regularExpression, .caseInsensitive]) != nil
    }

    /// A trait that names another: "Rider: a goblin boy".
    private static let someoneElse = #"\b(?:rider|owner|master|mistress|handler|keeper)\s*:[^.;\n]*"#

    /// More legs than two, or none, or a body that is partly or no longer a person's.
    static func hasAnimalBody(_ text: String) -> Bool { has(animalBody, text) }

    private static let animalBody = [
        #"\b(?:all\s+fours|(?:four|six|eight)\s+(?:[\w-]+\s+){0,2}legs|(?:four|six|eight)[\s-]legged|quadruped\w*|legless|no\s+legs|slither\w*|forelegs?|hindquarters"#,
        #"centaur\w*|nagas?|lamias?|mermaids?|merm[ae]n|merfolk|(?:fish|snake|serpent)(?:['’]s)?[\s-]+(?:tail\w*|bod(?:y|ied))"#,
        #"half[\s-](?:an?\s+)?(?:man|woman|human|person|girl|boy|beast|animal)|(?:instead|in\s+place)\s+of\s+(?:[\w-]+\s+)?(?:legs|feet)"#,
        #"(?:from|above|below|beneath)\s+the\s+(?:waist|hips?)|waist\s+(?:up|down)|lower\s+(?:body|half)|(?:body|bodies|half|legs|hindlegs)\s+of\s+(?:an?|the)"#,
        #"(?:horse|goat|deer|stag|bird|spider|insect|lion|wolf|snake|serpent|fish|scorpion)\s+(?:body|bodies|legs|abdomens?|tails?)|for\s+legs|part\s+(?:man|woman|human)"#,
        #"(?:serpentine|snake-?like|fish-?like|finned|coil(?:ed|ing))\s+(?:[\w-]+\s+)?(?:tails?|body|bodies)|abdomens?|mandibles?|chitin\w*|coils|muzzles?"#,
        #"(?:german|belgian|australian)\s+shepherds?|in\s+(?:the\s+)?(?:[\w-]+\s+)?(?:form|shape)|(?:dwarfs|towers?\s+over)\s+(?:an?|any)"#,
        #"[\w-]+['’]s\s+(?:body|legs)|(?:turned|changed|transformed)\s+into|now\s+an?|once\s+an?|shape[\s-]?shift\w*)\b"#,
    ].joined(separator: "|")

    /// How a part begins that names what it's about.
    private static let start = #"^\W*(?:(?:an?|the|one|two|this)\s+)?"#
        + #"(?:(?:kind|sort|type|breed|race|species|pack|swarm|flock|herd|pair)s?\s+of\s+(?:an?\s+)?|one\s+of\s+the\s+|(?:looks?\s+like|resembl\w+|shaped\s+like)\s+(?:an?\s+)?)?"#

    /// A word that may stand before the noun: none that begins something else about them.
    private static let word = #"(?:(?!(?:an?|the|his|her|their|its|with|without|in|on|of|like|as|from|by|to|than|for|at|near|among|around|about|against|no|not|never|nor|or|can|may|who|whose|that|which|wearing|carr(?:y|ies|ying)|hold(?:s|ing)|rid(?:es|ing)|hunts?|hunting|kills?|eats?|serves?|guards|obeys|trusts|hates|fears|loves|one|two|three|four|five|six)(?![\w'’-]))[\w'’-]+\s+)"#

    /// "a broad orc woman", "a bear of a man", and not "taller than a man", "a man-eating tiger", "two men tall" or "a
    /// boy's old hound". One person: "men" and "folk" in a look are whom a beast hunts or carries.
    private static let personFirst = start + word + "{0,10}?"
        + #"(?:(?:bear|bull|ox|giant|mountain|brute|slip|wisp|reed|wolf|hulk|scarecrow|rake)\s+of\s+an?\s+(?:[\w'’-]+\s+)?)?(?:[\w'’]+-)*"#
        + "(?:" + person + notAPerson + "|" + trade + ")"

    /// "a tall people with green skin", as a kind's look may begin.
    private static let aPeople = #"^\W*an?\s+"# + word + #"{0,6}?(?:people|folk)(?![\w'’-])"#

    private static let person = #"(?:(?:fisher|noble|boat|hunts|swords|boats|crafts|trades|clans|watch|guards|horse)?(?:man|woman)|boy|girl|lad|lass|child|lady|gentle(?:man|woman)|person|teenager|human(?=\s*$|\s+(?:in|of|with|who|male|female)\b))(?![\w'’-])"#

    /// Only with nothing else named after it: "a king in furs", and no "king cobra" or "soldier beetle".
    private static let trade = #"(?:soldier|knight|squire|archer|warrior|merchant|trader|innkeeper|barkeep|smith|blacksmith|sailor|farmer|miller|baker|butcher|tailor|carpenter|mason|shepherd|catcher|burglar|thief|beggar|servant|maid|nurse|doctor|healer|scholar|teacher|student|scribe|clerk|priest|priestess|monk|nun|shaman|wizard|witch|sorcerer|sorceress|mage|bard|king|queen|prince|princess|lord|duke|duchess|baron|baroness|captain|sergeant|general|pilot|engineer|mechanic|scientist|detective|policeman|policewoman)(?=\s*$|\s+(?:in|with|who|from|wearing)\b)"#

    /// Words after it that make it something else: a measure, or what a beast does to them.
    private static let notAPerson = #"(?!\s+(?:tall|high|long|wide|deep|sized?|shaped|killers?|eaters?|hunters?|eyes?|faces?|hands?)\b)"#

    /// Only for a kind's name: "Marsh folk", "the River People".
    private static let peopleLast = #"\b(?:people|folk|men|women|persons?)\s*$"#

    private static let people = #"(?:man|woman|men|women|boys?|girls?|lads?|lass(?:es)?|child|children|lady|ladies|gentle(?:man|men|woman|women)|persons?|people|folk)(?![\w'’-])"#

    /// The part's first noun is an animal: "a lean grey wolf with amber eyes", and not "a man in a wolf pelt",
    /// "a horse trader", "a fox-woman" or "a bear of a man".
    private static let animalFirst = [
        start, "(?:(?!", people, ")", word, "){0,10}?",
        #"(?:[\w'’]+-)*(?:"#, DescriptionCheck.animals, #"|\w*(?:horses?|wolf|wolves|hounds?|dogs?|birds?)|"#, moreAnimals, #")(?![\w'’-])"#,
        #"(?!\s+(?:of\s+an?\b|"#, notTheAnimal, #"\b))"#,
    ].joined()

    /// The animals the wording tips have no use for.
    private static let moreAnimals = [
        #"mares?|stallions?|geldings?|colts?|foals?|steeds?|mounts?|donkeys?|camels?|cattle|cows?|bulls?|ox(?:en)?|cal(?:f|ves)|sheep|rams?|ewes?|lambs?|pigs?|hogs?|sows?"#,
        #"pups?|pupp(?:y|ies)|cubs?|kittens?|vixens?|tomcats?|wildcats?|harts?|doe|elks?|moose|antelopes?|panthers?|leopards?|lynx(?:es)?|jaguars?|cheetahs?|jackals?|hyenas?"#,
        #"wolverines?|gorillas?|baboons?|chimpanzees?|orangutans?|elephants?|mammoths?|rhinoceros(?:es)?|eagles?|vultures?|herons?|swans?|goose|geese|ducks?|hens?|roosters?|cranes?|storks?|gulls?"#,
        #"crocodiles?|alligators?|turtles?|tortoises?|newts?|salamanders?|eels?|octopus(?:es)?|squids?|whales?|dolphins?|seals?|walrus(?:es)?|worms?|scorpions?|centipedes?"#,
        #"wasps?|bees?|ants?|mantis(?:es)?|hedgehogs?|stoats?|wyrms?|wyverns?|drakes?|gr[iy](?:ff[io]|ph[io]|fi)ns?|hippogriffs?|unicorns?|krakens?|hydras?|basilisks?|manticores?|chimeras?"#,
        #"beasts?|creatures?|animals?|monsters?|critters?|insects?|reptiles?"#,
    ].joined(separator: "|")

    /// Words after an animal's name that make it something else.
    private static let notTheAnimal = [
        #"(?:man|woman|men|women|boy|girl|lady|persons?|people|folk|clan|tribe|kin|traders?|catchers?|hunters?|handlers?|tamers?|breeders?|riders?|keepers?|herders?|sellers?|dealers?|trainers?"#,
        #"masters?|archers?|warriors?|knights?|drivers?|fighters?|slayers?|charmers?|doctors?|farmers?|burglars?|shamans?|priests?|priestess|skins?|hides?|pelts?|furs?|cloaks?|masks?|helms?|helmets?|hats?|hoods?"#,
        #"feathers?|leather|crests?|claws?|fangs?|teeth|tooth|scales?|bones?|horns?|horned|tattoos?|brooch(?:es)?|pendants?|charms?|necklaces?|rings?|emblems?|badges?"#,
        #"heads?|headed|hair|haired|black|brown|red|tails?|bites?|necks?|feet|faces?|faced|nosed?|eyes?|eyed|ears?|eared|lords?|guards?)"#,
    ].joined(separator: "|")
}
