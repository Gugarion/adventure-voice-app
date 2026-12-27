import XCTest
#if canImport(AdventureCore)
@testable import AdventureCore
#endif

final class AdultLooksTests: XCTestCase {
    private let odile = AdultLooks.Person(key: "odile", look: "Nineteen. Small, slight build. Long red hair. Speckled grey and white wings.", voice: "female, soft and quick")
    private let corin = AdultLooks.Person(key: "corin", look: "Eighteen. Lean build. Black hair. A grey coat.", voice: "male, hoarse")
    private let marl = AdultLooks.Person(key: "marl", look: "A man of sixty, broad build, white beard, blue coat")
    private let pip = AdultLooks.Person(key: "pip", look: "Nine years old. Small build. Red hair. A patched smock.", voice: "male, a bright child")

    // MARK: Who is an adult

    func testAgesAreReadFromTheLook() {
        for (look, age) in [("Nineteen. Slight build", 19), ("young man, 18, black hair", 18), ("a woman of sixty in a blue coat", 60),
                            ("a nineteen-year-old sailor", 19), ("Twenty-five. Tall", 25), ("Aged about forty, bald", 40), ("Age: 9", 9), ("9 years old, red hair", 9),
                            ("Freckled fourteen-year-old with red hair", 14), ("Red hair, a fourteen-year-old apprentice", 14),
                            ("A short, wiry, freckled fourteen-year-old with braids", 14), ("A fourteen-year-old with a scar", 14),
                            ("30 years old. Woman. A ten-year-old scar across her cheek.", 30)] {
            XCTAssertEqual(AdultLooks.facts(look: look).age, age, look)
        }
        // Other numbers aren't ages.
        for look in ["a coat with six buttons, brown hair", "a man with two scars", "wears a ten year old coat", "red hair, a ten-year-old leather coat",
                     "red hair, with a four-year-old on her hip", "mother of a four-year-old", "a hundred and ten-year-old oak staff"] {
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

    func testAnyAgeUnderEighteenMakesAChild() {
        for (look, age) in [("Sixteen, looks about twenty. Tall.", 16), ("Almost eighteen. Lean.", 17), ("nearly eighteen, red hair", 17),
                            ("Not yet eighteen. Tall.", 17), ("Looks almost eighteen. Tall.", 17), ("A girl of twelve. Freckles: hundreds.", 12)] {
            let f = AdultLooks.facts(look: look)
            XCTAssertEqual(f.age, age, look)
            XCTAssertEqual(f.stage, .child, look)
        }
        XCTAssertEqual(AdultLooks.facts(look: "Nineteen. Tall.", age: 17).stage, .child)
        // A year is no age.
        let docks = AdultLooks.facts(look: "A boy from the docks, 1912, flat cap")
        XCTAssertNil(docks.age)
        XCTAssertEqual(docks.stage, .child)
        // Ages that aren't theirs, or were theirs once.
        for (look, age) in [("A man of sixty, blind since the age of nine", 60), ("A woman of forty, mother of a girl, nine.", 40),
                            ("Nineteen. Earrings: six.", 19), ("A woman of three hundred years, silver hair", 100)] {
            XCTAssertEqual(AdultLooks.facts(look: look).age, age, look)
            XCTAssertEqual(AdultLooks.facts(look: look).stage, .adult, look)
        }
    }

    func testOnlyWordsForGrownUpsMakeAnAdult() {
        XCTAssertNil(AdultLooks.facts(look: "human, green eyes").stage)
        XCTAssertNil(AdultLooks.facts(look: "German, blond hair").stage)
        XCTAssertNil(AdultLooks.facts(look: "a twenties flapper dress").stage)
        XCTAssertEqual(AdultLooks.facts(look: "a human boy, a man's coat too big for him").stage, .child)
        XCTAssertEqual(AdultLooks.facts(look: "a noblewoman in green").stage, .adult)
    }

    func testAChildsSheetAsksForAChildWhereTheStoryKnowsTheAge() {
        let known = AdultLooks.facts(look: "Slight build, green eyes", age: 9)
        XCTAssertFalse(CharacterPhotoRules.sheetLayout(look: "Slight build, green eyes", facts: known).contains("eight heads"))
        XCTAssertFalse(KindRules.memberSheetPrompt(look: "green eyes", kindName: "Vell", kindLook: "grey skin", style: "", facts: known).contains("eight heads"))
    }

    func testAStatedSizeIsKept() {
        for look in ["a pixie woman, palm-sized", "a woman one foot tall", "a dwarf man with a red beard", "a giant woman", "30 cm tall man", "Twenty. 40 cm.", "a woman eight feet tall"] {
            XCTAssertTrue(AdultLooks.facts(look: look).hasSize, look)
        }
        for look in [odile.look, "a woman in knee-high boots", "a woman with waist-length hair", "a small, thin man", "a woman, five foot eight", "a man six feet tall", "170 cm tall, lean", "1.75 m tall",
                     "a woman with a pixie cut", "a pendant the size of a coin", "a palm-sized brooch", "a 30 cm scar on one arm"] {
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
        XCTAssertEqual(AdultLooks.scene("A boy in a dented breastplate @corin runs from a girl in a black half-mask @odile.", people: [corin, odile]).text,
                       "A young man in a dented breastplate @corin runs from a young woman in a black half-mask @odile.")
        XCTAssertEqual(AdultLooks.scene("A boy in a red cap hugs @corin.", people: [corin]).text, "A boy in a red cap hugs @corin.")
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

    func testARealChildBesideAnAdultIsNotTheAdult() {
        let ida = AdultLooks.Person(key: "ida", look: "Late thirties. Tall woman. Black hair.")
        for line in ["The old captain @marl lifts the boy onto his shoulders", "A winged woman shields a small winged child",
                     "A winged woman shields a small winged girl", "A boy with his mother @ida waits", "A small boy in the arms of his father @marl",
                     "A girl with her teacher @marl reads", "A boy with old Marl @marl waits", "A small winged toddler sleeps",
                     "The young archer @corin holds his son, the boy's hands in his", "The young archer @corin kneels by @tib, the boy's hands shaking",
                     "The boy's hands shake as the young archer @corin kneels"] {
            let s = AdultLooks.scene(line, people: [marl, odile, ida, corin])
            XCTAssertEqual(s.text, line)
            XCTAssertTrue(s.calledChildren.isEmpty, line)
        }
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

    func testAnIntimateSceneNeedsEveryoneKnown() {
        let ida = AdultLooks.Person(key: "ida", look: "Late thirties. Tall woman. Black hair.")
        for line in ["A tall woman @ida kisses a stranger", "A tall woman @ida kisses her companion", "A tall woman @ida kisses someone in the dark",
                     "Two figures kiss, a tall woman @ida nearest", "A tall woman @ida kisses him", "A tall woman @ida kisses @tib",
                     "A tall woman @ida undresses in front of him"] {
            XCTAssertFalse(IntimateSceneRules.allowsPicture(line, people: [ida]), line)
        }
        let kiss = "A tall woman @ida kisses an old man @marl on a balcony"
        XCTAssertFalse(IntimateSceneRules.allowsPicture(kiss, people: [ida, marl], named: ["ida", "marl", "tib"]))
        XCTAssertTrue(IntimateSceneRules.allowsPicture(kiss, people: [ida, marl], named: ["Ida", "marl"], place: "balcony"))
        // A decade that is about the clothes isn't their age.
        for look in ["A woman in a twenties flapper dress", "A woman in a 70s suit"] {
            XCTAssertFalse(IntimateSceneRules.allowsPicture(kiss, people: [.init(key: "ida", look: look), marl]), look)
        }
        for p in [AdultLooks.Person(key: "ida", look: "Woman. In her thirties."), .init(key: "ida", look: "A tall woman", voice: "female, 40s, low")] {
            XCTAssertTrue(IntimateSceneRules.allowsPicture(kiss, people: [p, marl]), p.look)
        }
    }

    func testOrdinaryScenesArePaintedWithAnyone() {
        for line in ["The captain @marl grabs the small boy @pip by the collar", "A small boy @pip sleeps in a bed under a blanket",
                     "Two girls run over a bridge, laughing", "A healer binds the wounded leg of a boy @pip",
                     "A small blushing boy @pip hovers in the cabin door", "He runs his fingers over a carved door", "Lustrous silk on a table",
                     "A healer ties a bandage round the thigh of a boy @pip", "The noise arouses suspicion", "A boy @pip unlaces his boots",
                     "The wounded captain @marl moans", "Two children huddle together under blankets"] {
            XCTAssertFalse(IntimateSceneRules.isIntimate(line), line)
            XCTAssertTrue(IntimateSceneRules.allowsPicture(line, people: [marl, pip]), line)
        }
        for line in ["They lie entwined under the blankets", "He embraces her, both of them blushing", "She sits undressed by the fire", "They made love", "She strips off her shirt",
                     "Their lips meet", "They lie side by side in bed", "She is slipping a dress off her shoulders", "They lie entwined",
                     "He runs his fingers down her back"] {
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
