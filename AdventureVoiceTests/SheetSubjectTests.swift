import Foundation
import XCTest
#if canImport(AdventureCore)
@testable import AdventureCore
#endif

/// Whose reference sheet may be edited: a person's, never an animal's.
final class SheetSubjectTests: XCTestCase {
    private typealias Kind = SheetSubject.Kind

    func testAnAnimalWithoutAKindIsToldByItsWords() {
        for look in ["a full-sized red fox on four legs", "a lean grey wolf with amber eyes", "a black dragon with long claws",
                     "a shod warhorse with black hooves", "a lean dog", "a lean, grey wolf", "dog, shaggy and brown", "a black and white dog",
                     "a wolf the size of a pony", "a grey wolf standing at the ford", "a half-grown fox cub", "an enormous spider",
                     "a man-eating tiger", "a bear-like dog", "a she-wolf, one ear torn", "a boy's old hound", "a kind of giant lizard",
                     "one of the wolves of the fen", "looks like a large fox", "a sleek bay mare", "a griffin, bronze feathers",
                     "a brown bear that stands upright to fight", "a small scaled creature", "lean and quiet, on all fours",
                     "a long body on six short legs", "grey, with muddy paws"] {
            XCTAssertFalse(SheetSubject(look: look).isPerson, look)
        }
    }

    func testAPersonWithoutAKindMayHaveAnimalsInTheirWords() {
        for look in ["a thin squire", "a tall boatman in a long coat", "a horse trader with a red scarf", "a rat catcher, stooped",
                     "a bear of a man", "a woman with a raven on her shoulder", "a boy and his dog", "a man in a wolf pelt",
                     "an old sailor, hawk nosed", "a ranger in a wolf-grey cloak", "a tall fox-woman in boots", "a lion-hearted knight",
                     "a fox person in boots", "a thin squire, quick as a fox", "a scout riding a grey horse", "a guard in a bird mask",
                     "two foxes who walk upright like people, in waistcoats", ""] {
            XCTAssertTrue(SheetSubject(look: look).isPerson, look)
        }
    }

    func testAPageThatSaysCreatureIsBelieved() {
        XCTAssertFalse(SheetSubject(look: "lean and quiet", page: .creature).isPerson)
        XCTAssertTrue(SheetSubject(look: "lean and quiet", page: .person).isPerson)
        XCTAssertFalse(SheetSubject(look: "a tall woman", kind: Kind(name: "Marsh folk", page: .creature)).isPerson)
        // An older story filed everyone as a person, its animals too.
        XCTAssertFalse(SheetSubject(look: "a lean grey wolf", page: .person).isPerson)
    }

    func testAHumanStaysAPersonWhateverTheyWear() {
        for name in ["Humans", "human", "Northern Humans"] {
            XCTAssertTrue(SheetSubject(look: "a tall woman, a necklace of talons", kind: Kind(name: name)).isPerson, name)
            XCTAssertFalse(SheetSubject(look: "a barn owl", kind: Kind(name: name)).isPerson, "turned into an animal: " + name)
        }
    }

    /// An older story's kinds were all filed as peoples, its wolves too.
    func testAKindFiledAsAPeopleIsStillToldByItsWords() {
        func isPerson(_ kind: Kind, _ look: String = "old and lean") -> Bool { SheetSubject(look: look, kind: kind).isPerson }
        XCTAssertTrue(isPerson(Kind(name: "Marsh folk", look: "tall and green", page: .people)))
        XCTAssertFalse(isPerson(Kind(name: "Fen runners", look: "a grey wolf", page: .people)))
        XCTAssertFalse(isPerson(Kind(name: "Fen wolves", look: "grey, shaggy", page: .people)))
        XCTAssertFalse(isPerson(Kind(name: "Fen runners", look: "grey, shaggy", mustShow: ["walks on four legs"], page: .people)))
        XCTAssertFalse(isPerson(Kind(name: "Hill runners", look: "brown, shaggy", mustShow: ["cloven hooves"], page: .people)))
        XCTAssertFalse(isPerson(Kind(name: "Marsh folk", look: "tall and green", page: .people), "an old wolf"))
        // Boots of their own over the paws they all have, and a kind of foxes on two legs.
        XCTAssertTrue(isPerson(Kind(name: "Vulpin", look: "red-furred, bare paws", page: .people), "lean, in tall boots"))
        XCTAssertTrue(isPerson(Kind(name: "Vulpin", look: "foxes who walk upright", page: .people)))
    }

    func testAKindWithoutAPageNeedsAWordThatSaysPerson() {
        func isPerson(_ kind: String, _ look: String, mustShow: [String] = []) -> Bool {
            SheetSubject(look: look, kind: Kind(name: "Tuskers", look: kind, mustShow: mustShow)).isPerson
        }
        XCTAssertTrue(isPerson("green skin, tusks, walks upright", "a broad smith"))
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
    }
}
