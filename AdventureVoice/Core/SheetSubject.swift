import Foundation

/// Whose reference sheet it is, in the words the story has for them, to tell a person from an animal. An uneven
/// background is edited away on a person's sheet, where that kept every body whole; the same edit cost wolves their
/// hind legs (PC tests, 2026-12-24). So when in doubt it's an animal: its sheet is painted anew.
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

    var isPerson: Bool {
        guard page != .creature, kind?.page != .creature else { return false }
        let shared = kind.map { ([$0.look] + $0.mustShow).joined(separator: ". ") } ?? ""
        guard !Self.goesOnFours(look), !Self.goesOnFours(shared) else { return false }
        let upright = Self.walksUpright(look) || Self.walksUpright(shared)
        guard upright || !([look, kind?.look ?? "", kind?.name ?? ""].contains(where: Self.namesAnAnimal)) else { return false }
        guard let kind else { return !CharacterPhotoRules.hasAnimalFeet(look) }
        if KindRules.isHuman(kind.name) { return true }        // "a necklace of talons" says nothing about their feet
        guard !CharacterPhotoRules.hasAnimalFeet(look),
              !CharacterPhotoRules.hasAnimalFeet(shared) || CharacterPhotoRules.feet(look) == .worn else { return false }
        // Nothing says animal, but a kind without a page of its own may still be one: something has to say person.
        return kind.page == .people || upright || Self.namesAPerson(look)
    }

    // MARK: The words

    private static func has(_ pattern: String, _ text: String) -> Bool {
        text.range(of: pattern, options: [.regularExpression, .caseInsensitive]) != nil
    }

    static func goesOnFours(_ text: String) -> Bool {
        has(#"\b(?:all\s+fours|(?:four|six|eight)\s+(?:[\w-]+\s+){0,2}legs|(?:four|six|eight)[\s-]legged|quadruped\w*|legless|no\s+legs|slither\w*|forelegs?|hindquarters)\b"#, text)
    }

    /// Only words that mean always: a bear "stands upright" to fight, too.
    static func walksUpright(_ text: String) -> Bool {
        has(#"\b(?:(?:walk|go|goes|move|run)\w*\s+(?:upright|on\s+two\s+legs)|upright\s+like\s+(?:a\s+)?(?:people|person|humans?|m[ae]n)|bipedal|humanoids?|(?:human|person|man)-shaped)\b"#, text)
    }

    private static let people = #"(?:man|woman|men|women|boys?|girls?|lads?|lass(?:es)?|persons?|people|folk)(?![\w'’-])"#

    /// "a broad orc woman, green tunic": the first few words call them a person.
    static func namesAPerson(_ text: String) -> Bool { has(#"^[^,.;:]*?\b"# + people, text) }

    /// Whether the text is about an animal: its first noun is one. "a lean, grey wolf with amber eyes", and not
    /// "a man in a wolf pelt", "a horse trader", "a fox-woman" or "a bear of a man".
    static func namesAnAnimal(_ text: String) -> Bool { has(animalFirst, text) }

    private static let animalFirst: String = {
        let start = #"^\W*(?:(?:an?|the|one|two|this)\s+)?"#
            + #"(?:(?:kind|sort|type|breed|race|species|pack|swarm|flock|herd|pair)s?\s+of\s+(?:an?\s+)?|one\s+of\s+the\s+|(?:looks?\s+like|resembl\w+|shaped\s+like)\s+(?:an?\s+)?)?"#
        // Words that may stand before the noun: none that begin something else about them, and nobody human.
        let other = #"(?:(?:an?|the|his|her|their|its|with|without|in|on|of|like|as|from|who|whose|that|which|wearing|carrying|holding|riding)(?![\w'’-])|"# + people + ")"
        let before = "(?:(?!" + other + #")[\w'’-]+,?\s+){0,10}?"#
        let animal = #"(?:[\w'’]+-)*(?:"# + DescriptionCheck.animals + "|" + compounds + "|" + moreAnimals + #")(?![\w'’-])"#
        return start + before + animal + #"(?!\s+(?:of\s+an?\b|"# + notTheAnimal + #"\b))"#
    }()

    private static let compounds = #"\w*(?:horses?|wolf|wolves|hounds?|dogs?|birds?)"#

    /// The animals the wording tips have no use for.
    private static let moreAnimals = [
        #"mares?|stallions?|geldings?|colts?|foals?|steeds?|mounts?|donkeys?|camels?|cattle|cows?|bulls?|ox(?:en)?|cal(?:f|ves)|sheep|rams?|ewes?|lambs?|pigs?|hogs?|sows?"#,
        #"pups?|pupp(?:y|ies)|cubs?|kittens?|vixens?|tomcats?|wildcats?|harts?|doe|elks?|moose|antelopes?|panthers?|leopards?|lynx(?:es)?|jaguars?|cheetahs?|jackals?|hyenas?"#,
        #"wolverines?|gorillas?|baboons?|elephants?|mammoths?|rhinoceros(?:es)?|eagles?|vultures?|herons?|swans?|goose|geese|ducks?|hens?|roosters?|cranes?|storks?|gulls?"#,
        #"crocodiles?|alligators?|turtles?|tortoises?|newts?|salamanders?|eels?|octopus(?:es)?|squids?|whales?|dolphins?|seals?|walrus(?:es)?|worms?|scorpions?|centipedes?"#,
        #"wasps?|bees?|ants?|mantis(?:es)?|hedgehogs?|stoats?|wyrms?|wyverns?|drakes?|gr[iy](?:ff[io]|ph[io]|fi)ns?|hippogriffs?|unicorns?|krakens?|hydras?|basilisks?|manticores?|chimeras?"#,
        #"centaurs?|beasts?|creatures?|animals?|monsters?|critters?|insects?|reptiles?"#,
    ].joined(separator: "|")

    /// Words after an animal's name that make it something else.
    private static let notTheAnimal = [
        #"(?:man|woman|men|women|boy|girl|persons?|people|folk|clan|tribe|kin|traders?|catchers?|hunters?|handlers?|tamers?|breeders?|riders?|keepers?|herders?|sellers?|dealers?|trainers?"#,
        #"masters?|archers?|warriors?|knights?|drivers?|fighters?|slayers?|charmers?|doctors?|skins?|hides?|pelts?|furs?|cloaks?|masks?|helms?|helmets?|hats?|hoods?|feathers?|leather|crests?"#,
        #"tattoos?|brooch(?:es)?|pendants?|charms?|heads?|headed|faces?|faced|nosed?|eyes?|eyed|ears?|eared)"#,
    ].joined(separator: "|")
}
