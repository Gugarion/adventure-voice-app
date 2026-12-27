import Foundation
import XCTest
#if canImport(AdventureCore)
@testable import AdventureCore
#endif

/// Whose reference sheet may be edited: a person's, never an animal's. Only being called a person makes it a person's.
final class SheetSubjectTests: XCTestCase {
    private typealias Kind = SheetSubject.Kind

    private func check(_ looks: [String], kind: Kind? = nil, isPerson: Bool, line: UInt = #line) {
        for look in looks {
            XCTAssertEqual(SheetSubject(look: look, kind: kind).isPerson, isPerson, look, line: line)
        }
    }

    func testAnAnimalIsToldByItsWords() {
        check(["a full-sized red fox on four legs", "a lean grey wolf with amber eyes", "a black dragon with long claws",
               "a shod warhorse with black hooves", "a lean, grey wolf", "dog, shaggy and brown", "a black and white dog",
               "a wolf the size of a pony", "a grey wolf standing at the ford", "a half-grown fox cub", "an enormous spider",
               "a man-eating tiger", "a bear-like dog", "a she-wolf, one ear torn", "a boy's old hound", "a kind of giant lizard",
               "one of the wolves of the fen", "looks like a large fox", "a sleek bay mare", "a griffin, bronze feathers",
               "a brown bear that stands upright to fight", "a small scaled creature", "lean and quiet, on all fours",
               "a long body on six short legs", "grey, with muddy paws"], isPerson: false)
        check(["a lean dog in a red jacket", "a chimpanzee in a blue shirt", "a wolf with a leather belt and an old hat",
               "a centaur woman in a green tunic", "a woman with a fish tail, a white shirt", "a brown bear, it can walk upright"], isPerson: false)
        check(["a manticore with a humanoid face", "a giant spider with a humanoid torso", "a great cat, human-shaped hands",
               "a thing of roots, vaguely humanoid features", "a non-humanoid thing of brass"], isPerson: false)
    }

    /// What clothes, an upright stand or people in the words made of animals before.
    func testClothesPostureAndPeopleNearbyMakeNoPerson() {
        check(["huge grey wolves, ears that stand upright", "a short mane that stands upright", "a bear that does not walk upright",
               "a great cave bear that walks upright when angered", "a bipedal lizard mount with a saddle", "a giant bird that runs on two legs",
               "a giant spider, humanoid from the waist up", "a massive warg, black fur, leather armour strapped to its chest",
               "an owlbear in leather armour", "a destrier in chain mail barding", "a destrier dressed in blue and gold",
               "a dapple courser, black boots to the knee", "dark wings folded like a cloak", "a skirt of bony plates",
               "Bare paws, no boots or shoes", "a great shaggy thing — a grey wolf in a red shirt", "a pug in a tartan jacket",
               "an owlbear, two men tall", "huge, leathery wings, can carry two people", "a warg, hunts men", "a mastiff, calm around children",
               "a warg, man killer", "a hound, loyal to one man", "a king cobra", "a wyrm, one man long", "a hound that guards a lady"], isPerson: false)
        check(["half man, half horse, chestnut coat", "a woman with a lion's body and eagle wings", "a woman with the lower body of a snake",
               "a woman with a long silver tail instead of legs", "a dark elf woman, giant spider abdomen from the waist down",
               "a man turned into a bear", "once a man, a great bear"], isPerson: false)
        XCTAssertFalse(SheetSubject(look: "old and lean", kind: Kind(name: "Fen wolves", look: "shaggy grey fur, pointed ears that stand upright",
                                                                    page: .people)).isPerson)
    }

    /// Bodies that are partly an animal's, animals known by a person's word, and people who are somebody else's.
    func testMixedBodiesAndTheirOwnersMakeNoPerson() {
        check(["a bronze-skinned woman with a long serpentine tail, gold bracelets",
               "a six-armed woman with a snakelike tail, a curved sword in each hand",
               "a pale woman with a spider's abdomen, black hair",
               "a man with a horse body, chestnut coat, a bow",
               "a woman with deer legs, a brown dress",
               "a satyr man with goat legs, a reed pipe",
               "a woman with tentacles for legs, dark blue skin",
               "part man, part horse, chestnut coat, long black tail",
               "a druid woman in bear form, brown fur",
               "a wizard in the form of an owl, white feathers",
               "a woman in the shape of a white doe",
               "a german shepherd with a torn ear",
               "a large black german shepherd, greying muzzle",
               "an old shepherd with a grey muzzle",
               "a warg, black fur, scarred. Rider: a goblin boy",
               "a palfrey, white mane. Owner: a merchant",
               "an owlbear, brown feathers. Master: a wizard",
               "a palfrey, white mane, the mount of a queen",
               "a brindled mastiff, the companion of a boy",
               "a mastiff, guardian of a lady",
               "a sphinx, tawny fur, the head of a woman, folded wings",
               "an owlbear, dwarfs any man",
               "a warg, towers over any man",
               "an alien soldier with scythe arms and a chitin shell",
               "a brood queen with a swollen abdomen"], isPerson: false)
        check(["a bear of a man",
               "a huge bear of an old woman",
               "a slip of a girl in a grey dress",
               "a giant of a man with a red beard",
               "a shepherd in a wool cloak",
               "an old shepherd with a crook",
               "a tall woman in uniform",
               "a woman in a dress the shape of a bell",
               "a knight in plate armour",
               "a tall woman with a long black tail coat",
               "a merchant with a round body"], isPerson: true)
        for (name, look) in [("Merrow", "a people with long finned tails"), ("Satyrs", "a merry people with goat legs"),
                             ("Snake people", "green scales, long coils"), ("Spider folk", "eight eyes, black chitin")] {
            XCTAssertFalse(SheetSubject(look: "old and lean, a scar", kind: Kind(name: name, look: look, page: .people)).isPerson, name)
        }
    }

    /// Someone nobody calls a person only gets a plain repaint.
    func testSomeoneOnlyDressedIsLeftInDoubt() {
        check(["tall, raven hair, a blue dress", "a cloaked figure in tall boots", "Adult. Lean. Eyes: grey. A red jacket. Leather boots."],
              isPerson: false)
        check(["tall, raven hair, a blue dress", "Long blonde pony tail", "fox red hair", "bull neck"], kind: Kind(name: "Human"), isPerson: true)
    }

    /// No list of animals is ever whole, so an animal nobody listed is still no person.
    func testNothingThatSaysPersonMeansAnAnimal() {
        check(["a brindled mastiff", "a wiry terrier", "a goshawk, barred chest", "a magpie", "a bay destrier, white boots", "a warg, scarred",
               "an owlbear", "a hooded cobra", "a raccoon, black mask", "a shaggy bison", "a palfrey, iron shoes",
               "lean and long-legged, thick grey fur, narrow muzzle, amber eyes", "huge, copper scales, leathery wings, long spiked tail",
               "a thick winter coat, white socks", "a cloak of black feathers, a hooked beak", "taller than a man, moss-grown",
               "the size of a man, all teeth", "huge. Feared by the hill people", "lean and quiet", ""], isPerson: false)
        XCTAssertFalse(SheetSubject(look: "lean and quiet", page: .person).isPerson, "an older story filed everyone as a person")
        XCTAssertFalse(SheetSubject(look: "a lean grey wolf", page: .person).isPerson)
    }

    func testAPersonMayHaveAnimalsInTheirWords() {
        check(["an old boatman", "a tall woman in leather boots", "a horse trader in a red jacket", "a rat catcher, stooped, patched trousers",
               "a bear of a man", "a huge bear of an old woman", "a woman with a raven on her shoulder", "a boy and his dog",
               "a man in a wolf pelt", "an old sailor, hawk nosed, blue shirt", "a tall fox-woman", "a fox person",
               "a thin squire, quick as a fox, in a grey tunic", "a wolf shaman, a robe of red wool", "a pig farmer in clogs",
               "a cat burglar in a black shirt", "a scarred old soldier in leather armour", "a weathered human in his forties", "a human male",
               "an old fisherman", "a tall and weathered woman", "a teenager"], isPerson: true)
    }

    /// A look split into traits is a row of short sentences, some led by the name of the part.
    func testALookMadeOfTraits() {
        check(["Young adult. A lean grey wolf. Amber eyes.", "Old. A heavy black warhorse. Dark eyes. A white blaze.",
               "Adult. A huge dragon, long neck, broad wings. Skin: copper scales. Golden eyes.", "Adult. Lean. Hair: long and grey. Eyes: amber.",
               "Clothing: none. Footwear: none. Skin: grey hide."], isPerson: false)
        check(["Old. A broad woman. Skin: green. Hair: a grey braid.", "Adult. A lean man. Eyes: grey. A red jacket. A tame falcon."], isPerson: true)
        // Filed as a people, as every kind of an older story was.
        check(["Adult. A lean grey wolf."], kind: Kind(name: "Marsh folk", look: "tall and green", page: .people), isPerson: false)
    }

    func testAPageThatSaysCreatureIsBelieved() {
        XCTAssertFalse(SheetSubject(look: "a tall woman", page: .creature).isPerson)
        XCTAssertFalse(SheetSubject(look: "a tall woman", kind: Kind(name: "Marsh folk", page: .creature)).isPerson)
    }

    func testAHumanStaysAPersonWhateverTheyWear() {
        for name in ["Humans", "human", "Northern Humans"] {
            check(["a tall woman, a necklace of talons", "a thin squire", "stooped, long raven hair", "mouse brown hair, a wolf fang earring"],
                  kind: Kind(name: name), isPerson: true)
            check(["a barn owl", "Old. A barn owl."], kind: Kind(name: name), isPerson: false)
        }
    }

    /// An older story's kinds were all filed as peoples, its wolves too.
    func testAKindFiledAsAPeopleIsStillToldByItsWords() {
        func isPerson(_ kind: Kind, _ look: String = "old and lean") -> Bool { SheetSubject(look: look, kind: kind).isPerson }
        XCTAssertTrue(isPerson(Kind(name: "Marsh folk", look: "tall and green", page: .people)))
        XCTAssertTrue(isPerson(Kind(name: "Tuskers", look: "a tall people with green skin", page: .people)))
        XCTAssertFalse(isPerson(Kind(name: "Wargs", look: "huge, shaggy black, red eyes", page: .people)))
        XCTAssertFalse(isPerson(Kind(name: "Fen runners", look: "a grey wolf", page: .people)))
        XCTAssertFalse(isPerson(Kind(name: "Fen wolves", look: "grey, shaggy", page: .people)))
        XCTAssertFalse(isPerson(Kind(name: "Fen runners", look: "grey, shaggy", mustShow: ["walks on four legs"], page: .people)))
        XCTAssertFalse(isPerson(Kind(name: "Hill folk", look: "brown, shaggy", mustShow: ["cloven hooves"], page: .people)))
        XCTAssertFalse(isPerson(Kind(name: "Hill folk", look: "brown, shaggy", mustShow: ["cloven hooves"], page: .people), "old and lean, iron shod"))
        XCTAssertFalse(isPerson(Kind(name: "Marsh folk", look: "tall and green", page: .people), "an old wolf"))
        // Their posture says nothing about an animal among them.
        XCTAssertFalse(isPerson(Kind(name: "Vulpin", look: "humanoid, silver hair", page: .people), "a great white owl"))
    }

    func testAKindWithoutAPageNeedsAWordThatSaysPerson() {
        func isPerson(_ kind: String, _ look: String, mustShow: [String] = []) -> Bool {
            SheetSubject(look: look, kind: Kind(name: "Tuskers", look: kind, mustShow: mustShow)).isPerson
        }
        XCTAssertTrue(isPerson("green skin, tusks, walks upright", "a broad smith"))
        XCTAssertFalse(isPerson("mice that stand upright, knee-high to a human", "a broad smith"))
        XCTAssertFalse(isPerson("shaggy, stands upright to fight", "broad and old"))
        XCTAssertTrue(isPerson("green skin, tusks", "broad and old", mustShow: ["a proud people"]))
        XCTAssertTrue(isPerson("green skin, tusks", "a broad old woman, green tunic"))
        XCTAssertFalse(isPerson("green skin, tusks", "broad and old"))
        XCTAssertFalse(isPerson("green skin, tusks, waist-high to a human", "broad and old"), "a size, not a shape")
        XCTAssertFalse(SheetSubject(look: "grey and old", kind: Kind(name: "wolf")).isPerson, "a kind the story only names")
        XCTAssertTrue(SheetSubject(look: "a slender woman", kind: Kind(name: "elf")).isPerson)
    }

    /// The sheet's own prompt reads feet with "shod" as footwear; here it's as likely a horse.
    func testShodHoovesAreAnAnimalsFeet() {
        XCTAssertTrue(CharacterPhotoRules.hasAnimalFeet("tall and black, shod hooves"))
        XCTAssertFalse(CharacterPhotoRules.hasAnimalFeet("a well shod squire"))
        XCTAssertFalse(CharacterPhotoRules.hasAnimalFeet("a barefoot girl"))
        XCTAssertFalse(CharacterPhotoRules.hasAnimalFeet("fox-person with paws, in boots"))
    }
}
