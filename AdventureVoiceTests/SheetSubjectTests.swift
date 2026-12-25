import Foundation
import XCTest
#if canImport(AdventureCore)
@testable import AdventureCore
#endif

/// Whose reference sheet may be edited: a person's, never an animal's. Only a clear sign makes it a person's.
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

    /// No list of animals is ever whole, so an animal nobody listed is still no person.
    func testNothingThatSaysPersonMeansAnAnimal() {
        check(["a brindled mastiff", "a wiry terrier", "a goshawk, barred chest", "a magpie", "a bay destrier, white boots", "a warg, scarred",
               "an owlbear", "a hooded cobra", "a raccoon, black mask", "a shaggy bison", "a palfrey, iron shoes",
               "lean and long-legged, thick grey fur, narrow muzzle, amber eyes", "huge, copper scales, leathery wings, long spiked tail",
               "a thick winter coat, white socks", "a cloak of black feathers, a hooked beak", "taller than a man, moss-grown",
               "the size of a man, all teeth", "huge. Feared by the hill people", "lean and quiet", "a thin squire", ""], isPerson: false)
        XCTAssertFalse(SheetSubject(look: "lean and quiet", page: .person).isPerson, "an older story filed everyone as a person")
        XCTAssertFalse(SheetSubject(look: "a lean grey wolf", page: .person).isPerson)
    }

    func testAPersonMayHaveAnimalsInTheirWords() {
        check(["a tall boatman in leather boots", "a horse trader in a red jacket", "a rat catcher, stooped, patched trousers",
               "a bear of a man", "a huge bear of an old woman", "a woman with a raven on her shoulder", "a boy and his dog",
               "a man in a wolf pelt", "an old sailor, hawk nosed, blue shirt", "a ranger in a wolf-grey cloak", "a tall fox-woman",
               "a fox person", "a thin squire, quick as a fox, in a grey tunic", "a scout in a green cloak riding a grey horse",
               "a guard in a bird mask and a surcoat", "two foxes who walk upright like people, in waistcoats",
               "tall, raven hair, a blue dress", "stooped, bear claw necklace, brown robe", "a wolf shaman, a robe of red wool",
               "a pig farmer in clogs", "a cat burglar in a black shirt", "old, a goat horned mask, grey gown"], isPerson: true)
    }

    /// A look split into traits is a row of short sentences, some led by the name of the part.
    func testALookMadeOfTraits() {
        check(["Young adult. A lean grey wolf. Amber eyes.", "Old. A heavy black warhorse. Dark eyes. A white blaze.",
               "Adult. A huge dragon, long neck, broad wings. Skin: copper scales. Golden eyes.", "Adult. Lean. Hair: long and grey. Eyes: amber.",
               "Clothing: none. Footwear: none. Skin: grey hide."], isPerson: false)
        check(["Adult. Tall and thin. Pale skin. Eyes: dark blue. Hair: short and red. A white shirt, brown trousers. Black boots.",
               "Old. A broad woman. Skin: green. Hair: a grey braid.", "Adult. Lean. Eyes: grey. A red jacket. Leather boots. A tame falcon."], isPerson: true)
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
        XCTAssertTrue(isPerson(Kind(name: "Tuskers", look: "tall and green, in grey robes", page: .people)))
        XCTAssertFalse(isPerson(Kind(name: "Wargs", look: "huge, shaggy black, red eyes", page: .people)))
        XCTAssertFalse(isPerson(Kind(name: "Fen runners", look: "a grey wolf", page: .people)))
        XCTAssertFalse(isPerson(Kind(name: "Fen wolves", look: "grey, shaggy", page: .people)))
        XCTAssertFalse(isPerson(Kind(name: "Fen runners", look: "grey, shaggy", mustShow: ["walks on four legs"], page: .people)))
        XCTAssertFalse(isPerson(Kind(name: "Hill folk", look: "brown, shaggy", mustShow: ["cloven hooves"], page: .people)))
        XCTAssertFalse(isPerson(Kind(name: "Hill folk", look: "brown, shaggy", mustShow: ["cloven hooves"], page: .people), "old and lean, iron shod"))
        XCTAssertFalse(isPerson(Kind(name: "Marsh folk", look: "tall and green", page: .people), "an old wolf"))
        // Boots of their own over the paws they all have, and a kind of foxes on two legs.
        XCTAssertTrue(isPerson(Kind(name: "Vulpin", look: "red-furred, bare paws", page: .people), "lean, in tall boots"))
        XCTAssertTrue(isPerson(Kind(name: "Vulpin", look: "foxes who walk upright", page: .people)))
        // Their posture says nothing about an animal among them.
        XCTAssertFalse(isPerson(Kind(name: "Vulpin", look: "humanoid, silver hair", page: .people), "a great white owl"))
    }

    func testAKindWithoutAPageNeedsAWordThatSaysPerson() {
        func isPerson(_ kind: String, _ look: String, mustShow: [String] = []) -> Bool {
            SheetSubject(look: look, kind: Kind(name: "Tuskers", look: kind, mustShow: mustShow)).isPerson
        }
        XCTAssertTrue(isPerson("green skin, tusks, walks upright", "a broad smith"))
        XCTAssertTrue(isPerson("mice that stand upright, knee-high to a human", "a broad smith"))
        XCTAssertFalse(isPerson("shaggy, stands upright to fight", "broad and old"))
        XCTAssertTrue(isPerson("green skin, tusks", "a broad smith", mustShow: ["humanoid"]))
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
        XCTAssertTrue(CharacterPhotoRules.wearsFootwear("a squire in boots"))
        XCTAssertFalse(CharacterPhotoRules.wearsFootwear("old and lean, iron shod"))
    }
}
