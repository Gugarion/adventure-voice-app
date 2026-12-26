import XCTest
@testable import AdventureCore

final class AdultLooksTests: XCTestCase {
    private let odile = AdultLooks.Person(key: "odile", look: "Nineteen. Small, slight build. Long red hair. Speckled grey and white wings.", voice: "female, soft and quick")
    private let corin = AdultLooks.Person(key: "corin", look: "Eighteen. Lean build. Black hair. A grey coat.", voice: "male, hoarse")
    private let marl = AdultLooks.Person(key: "marl", look: "A man of sixty, broad build, white beard, blue coat")
    private let pip = AdultLooks.Person(key: "pip", look: "Nine years old. Small build. Red hair. A patched smock.", voice: "male, a bright child")

    // MARK: Who is an adult

    func testAgesAreReadFromTheLook() {
        for (look, age) in [("Nineteen. Slight build", 19), ("young man, 18, black hair", 18), ("a woman of sixty in a blue coat", 60),
                            ("a nineteen-year-old sailor", 19), ("Twenty-five. Tall", 25), ("Aged about forty, bald", 40), ("Age: 9", 9), ("9 years old, red hair", 9)] {
            XCTAssertEqual(AdultLooks.facts(look: look).age, age, look)
        }
        // Other numbers aren't ages.
        for look in ["a coat with six buttons, brown hair", "a man with two scars", "wears a ten year old coat"] {
            XCTAssertNil(AdultLooks.facts(look: look).age, look)
        }
    }

    func testAdultOrChild() {
        XCTAssertEqual(odile.facts.stage, .adult)
        XCTAssertEqual(corin.facts.stage, .adult)
        XCTAssertEqual(pip.facts.stage, .child)
        XCTAssertEqual(AdultLooks.facts(look: "a girl in a red cap").stage, .child)
        XCTAssertEqual(AdultLooks.facts(look: "a tall woman with a child on her hip").stage, .adult)
        XCTAssertEqual(AdultLooks.facts(look: "Slight build", voice: "female, 40s, low").stage, .adult)
        XCTAssertNil(AdultLooks.facts(look: "Slight build, green eyes").stage)
        // The world's record of when they were born.
        XCTAssertEqual(AdultLooks.facts(look: "Slight build", age: 17).stage, .child)
        // Someone old who looks like a child is painted as one.
        XCTAssertEqual(AdultLooks.facts(look: "Three hundred years old, looks about ten, silver hair").stage, .child)
        XCTAssertNil(AdultLooks.facts(look: "a grey wolf, four years old").stage)
    }

    func testAStatedSizeIsKept() {
        for look in ["a pixie woman, palm-sized", "a woman one foot tall", "a dwarf man with a red beard", "a giant woman", "30 cm tall man"] {
            XCTAssertTrue(AdultLooks.facts(look: look).hasSize, look)
        }
        for look in [odile.look, "a woman in knee-high boots", "a woman with waist-length hair", "a small, thin man"] {
            XCTAssertFalse(AdultLooks.facts(look: look).hasSize, look)
        }
    }

    // MARK: Descriptions

    func testAYoungAdultIsDescribedAsAnAdult() {
        let look = AdultLooks.look(odile.look, facts: odile.facts)
        XCTAssertTrue(look.hasPrefix("An adult woman of 19 with a grown-up face, human-sized and as tall as other adults, realistic adult proportions, about eight heads tall"), look)
        XCTAssertTrue(look.contains("Petite, slight build."), look)
        XCTAssertTrue(look.contains("Speckled grey and white wings."), look)
    }

    func testOthersKeepTheirWords() {
        XCTAssertEqual(AdultLooks.look(marl.look, facts: marl.facts), marl.look)
        XCTAssertEqual(AdultLooks.look(pip.look, facts: pip.facts), pip.look)
        XCTAssertEqual(AdultLooks.sheetLook(pip.look, facts: pip.facts), pip.look)
        // Called a boy by the storyteller, an older man is said to be one too.
        XCTAssertTrue(AdultLooks.look(marl.look, facts: marl.facts, calledChild: true).hasPrefix("An adult man of 60"))
    }

    func testATinyAdultStaysTiny() {
        let look = "Twenty. A pixie woman, palm-sized, with green wings."
        let said = AdultLooks.look(look, facts: AdultLooks.facts(look: look))
        XCTAssertTrue(said.hasPrefix("An adult woman of 20 with a grown-up face."), said)
        XCTAssertFalse(said.contains("human-sized"), said)
        XCTAssertTrue(said.contains("palm-sized"), said)
    }

    func testSheetsAndScenesShareTheProportions() {
        let sheet = CharacterPhotoRules.sheetLayout(look: odile.look)
        XCTAssertTrue(sheet.lowercased().contains(AdultLooks.proportions), sheet)
        XCTAssertTrue(AdultLooks.look(odile.look, facts: odile.facts).contains(AdultLooks.proportions))
        // The sheet says them once, and a child's not at all.
        XCTAssertFalse(AdultLooks.sheetLook(odile.look, facts: odile.facts).contains(AdultLooks.proportions))
        XCTAssertTrue(AdultLooks.sheetLook(odile.look, facts: odile.facts).contains("human-sized"))
        XCTAssertFalse(CharacterPhotoRules.sheetLayout(look: pip.look).contains("eight heads"))
    }

    // MARK: The scene line

    func testAMarkedAdultIsNotCalledAChild() {
        let s = AdultLooks.scene("A small winged girl @odile lands beside the old captain @marl.", people: [odile, marl])
        XCTAssertEqual(s.text, "A winged young woman @odile lands beside the old captain @marl.")
        XCTAssertEqual(s.calledChildren, ["odile"])
    }

    func testTheWordsBetweenPersonAndMarkMayFollow() {
        XCTAssertEqual(AdultLooks.scene("The boy in the grey coat @corin runs.", people: [corin]).text, "The young man in the grey coat @corin runs.")
        XCTAssertEqual(AdultLooks.scene("An angry little girl @odile shouts", people: [odile]).text, "An angry young woman @odile shouts")
        XCTAssertEqual(AdultLooks.scene("A small angry girl @odile shouts", people: [odile]).text, "An angry young woman @odile shouts")
    }

    func testChildrenStayChildren() {
        let line = "The captain @marl grabs the small boy @pip while a girl watches."
        let s = AdultLooks.scene(line, people: [marl, pip, corin])
        XCTAssertEqual(s.text, line)
        XCTAssertTrue(s.calledChildren.isEmpty)
        // Next to an adult who is called a boy too.
        XCTAssertEqual(AdultLooks.scene("The boy @corin lifts the boy @pip.", people: [corin, pip]).text, "The young man @corin lifts the boy @pip.")
    }

    func testAnUnmarkedAdultIsKnownByTheirWings() {
        let s = AdultLooks.scene("The captain @marl shouts while a small winged girl with grey-white wings crouches behind him.", people: [marl, odile])
        XCTAssertEqual(s.text, "The captain @marl shouts while a winged young woman with grey-white wings crouches behind him.")
        XCTAssertEqual(s.words["odile"], "winged young woman")
        // Wings of another colour are somebody else's, and a girl without anything to know her by may be a stranger.
        for line in ["A small winged girl with black wings hides.", "A small girl hides."] {
            XCTAssertEqual(AdultLooks.scene(line, people: [marl, odile]).text, line)
        }
    }

    func testARealWingedChildNearbyIsLeftAlone() {
        let fledgling = AdultLooks.Person(key: "tib", look: "Seven. Small build. Speckled white and grey wings.")
        let line = "A small winged girl with grey wings hides."
        XCTAssertEqual(AdultLooks.scene(line, people: [odile, fledgling]).text, line)
    }

    func testTheBoyAfterHisMarkIsHim() {
        let s = AdultLooks.scene("The captain @marl kneels by a tired young archer @corin, the boy's hands shaking.", people: [marl, corin])
        XCTAssertEqual(s.text, "The captain @marl kneels by a tired young archer @corin, the young man's hands shaking.")
        // Not when a child is in view.
        let line = "The young archer @corin kneels, the boy's hands shaking."
        XCTAssertEqual(AdultLooks.scene(line, people: [corin, pip]).text, line)
    }

    func testATinyOneIsStillSmallInTheScene() {
        let pixie = AdultLooks.Person(key: "fen", look: "Twenty. A pixie woman, palm-sized, green wings.")
        XCTAssertEqual(AdultLooks.scene("A tiny winged girl @fen waves.", people: [pixie]).text, "A tiny winged young woman @fen waves.")
    }

    // MARK: Intimate scenes

    func testAnIntimateSceneNeedsKnownAdults() {
        let ida = AdultLooks.Person(key: "ida", look: "Late thirties. Tall woman. Black hair.")
        let kiss = "A tall woman @ida kisses an old man @marl on a balcony"
        XCTAssertTrue(IntimateSceneRules.allowsPicture(kiss, people: [ida, marl]))
        let nobody = AdultLooks.Person(key: "marl", look: "A tall man in a blue coat")
        let slight = AdultLooks.Person(key: "marl", look: "Twenty. A man. Small, slight build.")
        for (why, other) in [("a child", AdultLooks.Person(key: "marl", look: "Sixteen. Tall. Black hair.")), ("no known age", nobody),
                             ("nothing known", .init(key: "marl", look: "Brown coat")), ("a childlike look", slight),
                             ("born too late", .init(key: "marl", look: "A tall man", age: 17))] {
            XCTAssertFalse(IntimateSceneRules.allowsPicture(kiss, people: [ida, other]), why)
        }
        XCTAssertFalse(IntimateSceneRules.allowsPicture(kiss, people: []))
        // The storyteller's own words count, not the ones AdultLooks makes of them.
        XCTAssertFalse(IntimateSceneRules.allowsPicture("A small winged girl @odile kisses an old man @marl", people: [odile, marl]))
        XCTAssertFalse(IntimateSceneRules.allowsPicture("A tall woman @ida kisses a stranger while a man watches", people: [ida]))
        XCTAssertFalse(IntimateSceneRules.allowsPicture("A boy naps while a tall woman @ida undresses", people: [ida]))
    }

    func testOrdinaryScenesArePaintedWithAnyone() {
        for line in ["The captain @marl grabs the small boy @pip by the collar", "A small boy @pip sleeps in a bed under a blanket",
                     "Two girls run over a bridge, laughing", "A healer binds the wounded leg of a boy @pip",
                     "A small blushing boy @pip hovers in the cabin door"] {
            XCTAssertFalse(IntimateSceneRules.isIntimate(line), line)
            XCTAssertTrue(IntimateSceneRules.allowsPicture(line, people: [marl, pip]), line)
        }
        for line in ["They lie entwined under the blankets", "He embraces her, both of them blushing", "She sits undressed by the fire"] {
            XCTAssertTrue(IntimateSceneRules.isIntimate(line), line)
        }
    }

    // MARK: People without a picture

    func testSomeoneWithoutAPictureIsDescribed() {
        let s = AdultLooks.scene("The captain @marl shouts while a small winged girl crouches.", people: [marl, odile])
        let said = AdultLooks.bystander(odile, words: s.words["odile"], calledChild: true)
        XCTAssertEqual(said, "The winged young woman is an adult woman of 19 with a grown-up face, human-sized and as tall as other adults, " + AdultLooks.proportions
                       + ". Petite, slight build. Long red hair. Speckled grey and white wings.")
        // Whom the scene doesn't show isn't added to it.
        XCTAssertNil(AdultLooks.bystander(corin, words: nil, calledChild: false))
    }

    func testThePhonesLastTrimShortensAdultsAndLeavesOutOthers() {
        func scene(_ trim: SceneShotRules.Trim) -> String {
            SceneShotRules.prompt(style: "Oil painting", shot: .medium, scene: "A woman @odile waits", pictured: [("Odile", AdultLooks.look(odile.look, facts: odile.facts))],
                                  pictureKeys: ["odile"], unpictured: [], placeName: nil, bystanders: ["The old man is broad."], trim: trim)
        }
        XCTAssertTrue(scene(.shortMoment).contains(AdultLooks.proportions) && scene(.shortMoment).contains("The old man is broad."))
        XCTAssertFalse(scene(.shortPeople).contains(AdultLooks.proportions) || scene(.shortPeople).contains("The old man is broad."))
        XCTAssertTrue(scene(.shortPeople).contains("An adult woman of 19 with a grown-up face, human-sized."), scene(.shortPeople))
    }
}
