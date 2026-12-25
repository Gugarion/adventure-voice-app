import Foundation

/// Whose reference sheet it is, in the words the story has for them, to tell a person from an animal. An uneven
/// background is edited away on a person's sheet, where that kept every body whole; the same edit cost wolves their
/// hind legs (PC tests, 2026-12-24). So only a clear sign makes it a person's: called a person, dressed as one, or
/// said to walk upright. In doubt it's an animal, whose sheet is painted anew.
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
        let own: Sign? = Self.walksUpright(look) ? .person : Self.firstSign(look)
        if own == .animal { return false }        // whatever their kind does
        if let kind, KindRules.isHuman(kind.name) { return true }        // "a necklace of talons" says nothing about their feet
        guard !CharacterPhotoRules.hasAnimalFeet(look),
              !CharacterPhotoRules.hasAnimalFeet(shared) || CharacterPhotoRules.wearsFootwear(look) else { return false }
        if Self.walksUpright(look) || Self.walksUpright(shared) || Self.standsUpright(shared) { return true }
        let ofTheKind = [kind?.name ?? "", shared].map(Self.firstSign)
        return !ofTheKind.contains(Sign.animal) && (own == .person || ofTheKind.contains(Sign.person))
    }

    // MARK: The words

    enum Sign { case person, animal }

    /// What the first words that tell say: a wolf in a red shirt is a wolf, a woman in boots with a tame hawk a woman.
    /// Taken part by part, since a look can be a row of short traits ("Adult. A lean grey wolf. Eyes: amber.").
    static func firstSign(_ text: String) -> Sign? {
        for part in text.split(whereSeparator: { ".,;:".contains($0) || $0.isNewline }).map(String.init) {
            if has(animalFirst, part) { return .animal }
            if has(personFirst, part) || has(dressed, part) { return .person }
        }
        return nil
    }

    private static func has(_ pattern: String, _ text: String) -> Bool {
        text.range(of: pattern, options: [.regularExpression, .caseInsensitive]) != nil
    }

    /// More legs than two, or none.
    static func hasAnimalBody(_ text: String) -> Bool {
        has(#"\b(?:all\s+fours|(?:four|six|eight)\s+(?:[\w-]+\s+){0,2}legs|(?:four|six|eight)[\s-]legged|quadruped\w*|legless|no\s+legs|slither\w*|forelegs?|hindquarters"#
            + #"|centaur\w*|nagas?|lamias?|mermaids?|merm[ae]n|merfolk|(?:fish|snake|serpent)(?:['’]s)?[\s-]+(?:tail\w*|bod(?:y|ied)))\b"#, text)
    }

    /// Only words that mean always: a bear "stands upright" to fight, too. And of the whole body, not a humanoid face.
    static func walksUpright(_ text: String) -> Bool {
        has(#"(?<!can )(?<!may )(?<!sometimes )(?<!never )(?<!able to )\b(?:(?:walk|go|goes|move|run)\w*\s+(?:upright|on\s+two\s+legs)|upright\s+like\s+(?:a\s+)?(?:people|person|humans?|m[ae]n))\b"#, text)
            || has(#"(?<!non-)(?<!not )(?<!nor )\b(?:bipedal|humanoids?|(?:human|person|man)-shaped)\b(?!\s+(?:[\w-]+\s+){0,2}(?:faces?|heads?|skulls?|torsos?|upper|top|half|hands?|fingers?|arms?|eyes?|features?|mouths?|teeth|voices?)\b)"#, text)
    }

    /// The storyteller is asked how a people stands, so in a kind's own words standing upright is always.
    static func standsUpright(_ text: String) -> Bool {
        has(#"\bstand\w*\s+upright\b(?!\s+(?:to|when|if|only|while|for|on\s+(?:its|their)\s+hind)\b)"#, text)
    }

    /// How a part begins that names what it's about.
    private static let start = #"^\W*(?:(?:an?|the|one|two|this)\s+)?"#
        + #"(?:(?:kind|sort|type|breed|race|species|pack|swarm|flock|herd|pair)s?\s+of\s+(?:an?\s+)?|one\s+of\s+the\s+|(?:looks?\s+like|resembl\w+|shaped\s+like)\s+(?:an?\s+)?)?"#

    /// A word that may stand before the noun: none that begins something else about them.
    private static let word = #"(?:(?!(?:an?|the|his|her|their|its|with|without|in|on|of|like|as|from|by|to|than|for|at|near|among|who|whose|that|which|wearing|carrying|holding|riding)(?![\w'’-]))[\w'’-]+\s+)"#

    /// "a broad orc woman", "a bear of a man", and not "taller than a man", "a man-eating tiger" or "a boy's old hound".
    private static let personFirst = start + word + "{0,10}?"
        + #"(?:(?!(?:size|height|length|weight|bulk|build|shape|strength)\b)[\w'’-]+\s+of\s+an?\s+(?:[\w'’-]+\s+)?)?(?:[\w'’]+-)*"#
        + people

    private static let people = #"(?:man|woman|men|women|boys?|girls?|lads?|lass(?:es)?|child|children|lady|ladies|gentle(?:man|men|woman|women)|persons?|people|folk)(?![\w'’-])"#

    /// What only people wear. No coats, socks, collars, masks or hoods: animals have those by nature, horses their
    /// white boots and iron shoes.
    private static let dressed = #"(?<!no )(?<!without )\b(?:(?<!white )(?<!iron )(?:boots|shoes)|barefoot|sandals|slippers|moccasins|clogs|sneakers|tunics?|shirts?|blouses?|trousers|breeches|jeans|overalls"#
        + #"|skirts?|kilts?|dress(?:es)?|gowns?|robes?|surcoats?|overcoats?|greatcoats?|waistcoats?|leather\s+coats?|jackets?|jerkins?|doublets?|tabards?|cloaks?|aprons?|hats?"#
        + #"|leathers|chain\s?mail|gambesons?|hauberks?|leather\s+armou?r|uniforms?(?=\s*$)|dressed\s+(?:in|as|like))\b"#
        + #"(?!\s+of\s+(?:[\w-]+\s+){0,2}(?:feathers?|fur|hair|scales?|skin|shadows?|smoke|flames?|fire|moss|leaves|spines?|quills?|mist|darkness)\b)"#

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
        #"heads?|headed|hair|haired|black|brown|faces?|faced|nosed?|eyes?|eyed|ears?|eared)"#,
    ].joined(separator: "|")
}
