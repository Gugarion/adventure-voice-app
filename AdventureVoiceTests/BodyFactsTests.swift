import XCTest
#if canImport(AdventureCore)
@testable import AdventureCore
#endif

/// The body facts of a character (Core/BodyFacts.swift): what is checked, what the app fills in, and that nothing the
/// app or a shared file says about an age ever makes someone a known adult.
final class BodyFactsTests: XCTestCase {
    private func entry(_ key: String, _ look: String, voice: String? = nil) -> VisualEntry {
        VisualEntry(key: key, kind: "character", name: key.capitalized, look: look, voice: voice)
    }

    private func entry(_ key: String, traits: [String: String], voice: String? = nil) -> VisualEntry {
        VisualEntry(key: key, kind: "character", name: key.capitalized, voice: voice, traits: .init(traits))
    }

    private func saved(_ e: VisualEntry) -> VisualEntry { e.saved() }

    private func isAdult(_ e: VisualEntry, at m: StoryMoment? = nil) -> Bool {
        let guide = VisualGuide(entries: [e])
        return AdultLooks.isKnownAdult(guide.person(e, look: guide.pictureLook(e, at: m), at: m))
    }

    private func value(_ key: String, _ e: VisualEntry) -> String? { e.value(key) }

    // MARK: Checks

    func testOnlyAllowedValuesAreSaved() {
        XCTAssertEqual(BodyFacts.checked("height", "172"), "172 cm tall")
        XCTAssertEqual(BodyFacts.checked("height", "172 cm tall"), "172 cm tall")
        XCTAssertNil(BodyFacts.checked("height", "imposing"))
        // What LookSplit finds in plain words is a value too.
        for (key, words) in [("height", "tall"), ("height", "huge"), ("height", "tiny"), ("age", "sixty years old"), ("age", "looks 20"),
                             ("age", "Nine years old"), ("gender", "old woman"), ("build", "powerful")] {
            XCTAssertEqual(BodyFacts.checked(key, words), words)
        }
        XCTAssertEqual(BodyFacts.checked("age", "19"), "19 years old")
        XCTAssertNil(BodyFacts.checked("age", "ageless"))
        XCTAssertEqual(BodyFacts.checked("build", "average"), "average build")
        XCTAssertEqual(BodyFacts.checked("build", "wiry build with long arms"), "wiry build with long arms")
        XCTAssertNil(BodyFacts.checked("chest", "anything else"))
        XCTAssertNil(BodyFacts.checked("skin", "a red dress over pale skin"))
        XCTAssertEqual(BodyFacts.checked("eyes", "green eyes"), "green eyes")
    }

    func testARefusedValueIsNamedAndTheRestSaved() {
        var e = entry("odile", traits: [:])
        XCTAssertEqual(e.write(.init(["age": "30 years old", "height": "imposing", "hair": "red hair"]), clock: nil).refused, ["height"])
        XCTAssertEqual(value("hair", e), "red hair")
        XCTAssertNotNil(BodyFacts.refusedNote([("Odile", ["height"])]))
        XCTAssertNil(BodyFacts.refusedNote([("Odile", [])]))
    }

    // MARK: Filling in

    func testANewCharacterGetsWhatIsMissingOnce() {
        let e = saved(entry("marl", "A man with a white beard, blue coat"))
        for key in ["age", "height", "build", "skin"] {
            XCTAssertNotNil(value(key, e), key)
            XCTAssertTrue(e.guessed.contains(key), key)
        }
        XCTAssertNil(value("chest", e), "never guessed")
        XCTAssertTrue(e.look.contains("white beard"))
        XCTAssertEqual(e.look, saved(entry("marl", "A man with a white beard, blue coat")).look, "the same guesses on every phone")
        XCTAssertFalse(isAdult(e), "the app's own guess at an age says nothing")
    }

    func testWhatIsSaidIsNotGuessed() {
        let e = saved(entry("marl", "A man of sixty, broad build, 180 cm tall, fair skin, white beard"))
        XCTAssertTrue(e.guessed.isDisjoint(with: ["age", "height", "build", "skin", "gender"]))
        XCTAssertTrue(isAdult(e))
    }

    func testSomeoneWhoMayBeAChildGetsNoAdultFacts() {
        for look in ["Nine years old. Red hair. A patched smock.", "a girl in a red cap", "red hair, a grey hooded cloak"] {
            let e = saved(entry("pip", traits: ["look": look, "chest": "full", "fitness": "fit"]))
            XCTAssertNil(value("chest", e), look)
            XCTAssertNil(value("fitness", e), look)
            XCTAssertFalse(isAdult(e), look)
        }
        XCTAssertNil(value("age", saved(entry("shade", traits: ["clothing": "a grey hooded cloak"]))), "nothing tells whether that's a child")
    }

    func testAnAnimalGetsNoPersonsFacts() {
        let e = saved(entry("soot", "a raven with glossy black feathers"))
        XCTAssertTrue(Set(e.traits.map(\.key)).isDisjoint(with: ["gender", "fitness", "chest", "age", "height"]))
    }

    // MARK: Corrections

    func testTheSameWordsAgainChangeNothing() {
        let old = saved(entry("marl", "A man of sixty, white beard, blue coat"))
        var e = old
        XCTAssertEqual(e.write(old.traits, clock: nil), LookWriteResult())
        XCTAssertEqual(e, old)
        XCTAssertEqual(e.write([LookTrait(key: "look", text: old.look)], clock: nil), LookWriteResult())
        XCTAssertEqual(e, old)
    }

    func testANewDescriptionReplacesTheLines() {
        var e = saved(entry("marl", "A man of sixty, white beard, blue coat, a silver ring"))
        let height = value("height", e)
        e.write([LookTrait(key: "look", text: "A man of sixty, grey beard, blue coat")], clock: nil)
        XCTAssertEqual(value("hair", e), "grey beard")
        XCTAssertEqual(value("clothing", e), "blue coat", "what it leaves out is gone")
        XCTAssertEqual(value("height", e), height, "but for the body")
    }

    func testACorrectionKeepsWhatItDoesNotMention() {
        let old = saved(entry("odile", traits: ["age": "30 years old", "height": "160 cm tall", "hair": "red hair"]))
        let e = corrected(old, ["hair": "black hair"]).entry
        XCTAssertEqual(value("hair", e), "black hair")
        for key in ["age", "height", "build", "skin"] { XCTAssertEqual(value(key, e), value(key, old), key) }
        XCTAssertEqual(e.guessed, old.guessed)
        XCTAssertTrue(isAdult(e))
    }

    func testAnAgeThatTurnsUpLaterIsNobodysStatement() {
        let old = entry("shade", traits: ["clothing": "a grey hooded cloak"])
        var e = corrected(old, ["age": "25 years old", "gender": "woman"]).entry
        XCTAssertTrue(e.ageIsOpen)
        XCTAssertFalse(isAdult(e))
        e = corrected(e, ["age": "40 years old"]).entry
        XCTAssertFalse(isAdult(e), "saying it twice doesn't make it so")
        e.confirmAge()
        XCTAssertTrue(isAdult(e), "the player saying so does")
    }

    func testAnAgeOnlyAChangeGivesIsNobodysStatement() {
        var e = entry("shade", traits: ["clothing": "a grey hooded cloak"])
        e.layers = [LookLayer(id: "years", label: "Years later", start: StoryMoment(chapter: 3), paint: .swap, sets: ["age": "25 years old"])]
        XCTAssertFalse(isAdult(e, at: StoryMoment(chapter: 4)))
    }

    private func corrected(_ old: VisualEntry, _ traits: [String: String]) -> (entry: VisualEntry, refused: [String]) {
        var e = old
        let refused = e.write(.init(traits), clock: nil).refused
        return (e, refused)
    }

    func testACorrectionWithoutAnAgeKeepsTheStatedOne() {
        let adult = saved(entry("odile", traits: ["age": "19 years old", "gender": "woman", "hair": "red hair"]))
        let e = corrected(adult, ["gender": "woman", "hair": "short hair"]).entry
        XCTAssertEqual(value("age", e), "19 years old")
        XCTAssertTrue(isAdult(e))
        let child = saved(entry("tilda", traits: ["age": "15 years old", "hair": "red hair"]))
        let c = corrected(child, ["gender": "woman", "hair": "short hair"]).entry
        XCTAssertEqual(value("age", c), "15 years old")
        XCTAssertFalse(isAdult(c))
        XCTAssertFalse(isAdult(corrected(child, ["age": "30 years old", "hair": "red hair"]).entry), "a child isn't corrected into an adult")
    }

    func testARefusedValueLeavesTheSavedOne() {
        let old = saved(entry("odile", traits: ["age": "30 years old", "height": "172 cm tall", "hair": "red hair"]))
        let r = corrected(old, ["height": "imposing", "hair": "black hair"])
        XCTAssertEqual(r.refused, ["height"])
        XCTAssertEqual(value("height", r.entry), "172 cm tall")
    }

    func testFitnessIsOnlyAKnownAdults() {
        var hidden = entry("odile", "A woman who looks 20, red hair")
        hidden.ageHidden = true
        XCTAssertNil(value("fitness", saved(hidden)))
        let old = saved(entry("odile", traits: ["age": "30 years old", "gender": "woman", "fitness": "fit", "chest": "small"]))
        let young = corrected(old, ["age": "12 years old", "gender": "girl"]).entry
        XCTAssertNil(value("fitness", young))
        XCTAssertNil(value("chest", young))
        var later = old
        later.ageHidden = true
        XCTAssertFalse(VisualGuide(entries: [later]).pictureLook(later).contains("itness"))
    }

    func testEditingTheTextDoesntSayTheFitnessTwice() {
        let old = saved(entry("odile", traits: ["age": "30 years old", "gender": "woman", "fitness": "fit"]))
        var e = old
        e.write([LookTrait(key: "look", text: old.look.replacingOccurrences(of: "Fitness: fit", with: "Fitness: weak") + " Red hair.")], clock: nil)
        XCTAssertEqual(e.look.components(separatedBy: "itness:").count, 2, e.look)
        XCTAssertTrue(e.look.contains("weak"))
    }

    func testAYearOfBirthIsNoReasonToGuessAnAge() {
        var e = entry("odile", "A woman with red hair")
        e.born = 1990
        XCTAssertNil(value("age", saved(e)))
        // And one that comes later takes the guess away.
        let old = saved(entry("odile", "A woman with red hair"))
        XCTAssertNotNil(value("age", old))
        var later = old
        later.born = 1990
        later.write([], after: old, clock: nil)
        XCTAssertNil(value("age", later))
        XCTAssertTrue(later.ageIsOpen)
    }

    func testNobodyGrowsUpByAnotherCalendar() {
        var e = entry("odile", traits: [:])
        e.born = 888
        let then = StoryClock(years: ["1": 900]), later = StoryClock(years: ["1": 910])
        e.write(.init(["hair": "red hair"]), clock: then)
        e.calendarChanged(from: then, to: later)
        XCTAssertEqual(e.wasChild, true)
        XCTAssertFalse(e.isKnownAdult(later))
        // Grown by either calendar: another year says nothing new.
        var grown = entry("bram", traits: [:])
        grown.born = 870
        grown.write(.init(["gender": "man"]), clock: then)
        grown.calendarChanged(from: then, to: later)
        XCTAssertNil(grown.wasChild)
        XCTAssertTrue(grown.isKnownAdult(later))
    }

    func testAnAdultsChestSizeIsAFactTheStoryMayGive() {
        var e = entry("odile", traits: ["age": "30 years old", "gender": "woman"])
        XCTAssertEqual(e.write(.init(["chest": "small"]), clock: nil).unknown, [])
        XCTAssertEqual(value("chest", e), "small")
    }

    func testAYearOfBirthCountsBeforeAnyMoment() {
        var e = entry("odile", traits: [:])
        e.born = 1000
        let clock = StoryClock(years: ["1": 1015])
        XCTAssertEqual(e.write(.init(["gender": "woman", "chest": "full", "hair": "red hair, a large bust"]), clock: clock).refused, ["chest"])
        XCTAssertNil(value("fitness", e))
        var guide = VisualGuide(entries: [e])
        guide.clock = clock
        XCTAssertFalse(guide.pictureLook(e, ownSheet: true).contains("bust"), guide.pictureLook(e, ownSheet: true))
        XCTAssertFalse(AdultLooks.isKnownAdult(guide.person(e, look: e.look, at: nil)))
        // Born a child's years ago, "woman" and a sent thirty prove nothing.
        var later = e
        later.born = nil
        later.write([LookTrait(key: "look", text: "A woman of 30, red hair.")], after: e, clock: clock)
        XCTAssertTrue(later.ageIsOpen)
        guide.clock = StoryClock(years: ["1": 1030])
        XCTAssertTrue(AdultLooks.isKnownAdult(guide.person(e, look: "A woman, red hair.", at: nil)))
    }

    func testANewYearOfBirthProvesNothingOnceTheClockIsSet() {
        let old = entry("odile", traits: ["gender": "woman", "hair": "red hair"])
        var e = old
        e.born = 1000
        e.write([], after: old, clock: nil)
        var guide = VisualGuide(entries: [e])
        guide.clock = StoryClock(years: ["1": 1030])
        XCTAssertFalse(AdultLooks.isKnownAdult(guide.person(e, look: e.look, at: nil)))
        // Stated from the start, it does.
        var stated = old
        stated.born = 1000
        stated = saved(stated)
        XCTAssertTrue(AdultLooks.isKnownAdult(guide.person(stated, look: stated.look, at: nil)))
    }

    func testAnotherVersionOfAChildIsNoAdult() {
        var mine = entry("odile", traits: ["gender": "woman", "hair": "red hair"])
        mine.born = 1000
        let clock = StoryClock(years: ["1": 1015])
        for born in [nil, 980] as [Int?] {
            var theirs = entry("odile", traits: born == nil ? ["age": "30 years old", "gender": "woman"] : ["gender": "woman", "hair": "black hair"])
            theirs.born = born
            let e = CanonRules.adopt(theirs, keeping: mine, clock: clock)
            XCTAssertTrue(e.ageIsOpen)
            var guide = VisualGuide(entries: [e])
            guide.clock = clock
            XCTAssertFalse(AdultLooks.isKnownAdult(guide.person(e, look: e.look, at: nil)))
        }
        // The same unproven year of birth from the universe, before any clock is set.
        let unproven = VisualEntry(key: "odile", kind: "character", name: "Odile", traits: mine.traits, born: 1000, bornBy: .unconfirmed)
        XCTAssertTrue(CanonRules.adopt(mine, keeping: unproven, clock: nil).ageIsOpen)
        // An adult by the clock stays one.
        let same = mine.with(traits: .init(["gender": "woman", "hair": "black hair"]))
        XCTAssertFalse(CanonRules.adopt(same, keeping: mine, clock: StoryClock(years: ["1": 1030])).ageIsOpen)
    }

    func testTheOldArentGuessedYoung() {
        for look in ["An old woman with a stoop", "A tall, ancient man in grey", "The old fisherwoman", "Old man, white beard",
                     "An old, bearded man", "A woman, very old, in grey", "A village elder in grey", "A stooped old woman beside a girl"] {
            let age = value("age", saved(entry("marl", look))).flatMap { Int($0.prefix(2)) } ?? 0
            XCTAssertGreaterThan(age, 65, look)
        }
        for look in ["A woman in an old coat", "A man with his old father's sword", "A woman beside an old oak", "19 years old. Woman.",
                     "A man beside an old woman", "A tall woman who guards an old wizard", "A woman and her elder sister",
                     "In an old coat, a man with a beard"] {
            XCTAssertFalse(AdultLooks.readsOld(look), look)
        }
        XCTAssertNil(value("age", saved(entry("marl", traits: ["age": "ancient", "gender": "woman"]))), "a refused age isn't replaced by a guess")
        let guessed = saved(entry("marl", "A woman with red hair"))
        XCTAssertNil(value("age", corrected(guessed, ["look": "An old woman with a stoop"]).entry), "a guessed thirty doesn't stay beside it")
    }

    func testOtherNamesForTheChestAreTheChest() {
        for k in ["chest_size", "bust", "breasts", "chest size"] { XCTAssertEqual(BodyFacts.name(k), "chest", k) }
        XCTAssertEqual(BodyFacts.name("chest_armour"), "chest_armour")
    }

    // MARK: Pictures

    func testTheChestIsOnlyInAKnownAdultsOwnSheet() {
        let e = saved(entry("odile", traits: ["age": "30 years old", "gender": "woman", "chest": "average", "hair": "red hair"]))
        let guide = VisualGuide(entries: [e])
        XCTAssertEqual(value("chest", e), "average")
        XCTAssertFalse(e.look.contains("chest"))
        XCTAssertFalse(guide.pictureLook(e).contains("chest"))
        XCTAssertFalse(guide.pictureLook(e, ownSheet: true, fromPhoto: true).contains("chest"))
        XCTAssertTrue(guide.pictureLook(e, ownSheet: true).contains("Average chest"))
        var hidden = e
        hidden.ageHidden = true
        XCTAssertFalse(VisualGuide(entries: [hidden]).pictureLook(hidden, ownSheet: true).contains("chest"))
        XCTAssertFalse(isAdult(hidden))
    }

    /// Met at fifteen, twenty now: the sheet of the first moment never says it, and neither does the look then.
    func testAgesFollowTheMoment() {
        var e = entry("tilda", traits: ["age": "15 years old", "hair": "red hair"])
        e.layers = [LookLayer(id: "grown", label: "Five years on", start: StoryMoment(chapter: 5), paint: .swap,
                              sets: ["age": "20 years old", "chest": "small chest"])]
        let guide = VisualGuide(entries: [e])
        XCTAssertFalse(isAdult(e))
        XCTAssertFalse(isAdult(e, at: StoryMoment(chapter: 2)))
        XCTAssertFalse(guide.pictureLook(e, at: StoryMoment(chapter: 2), ownSheet: true).contains("chest"))
        XCTAssertTrue(isAdult(e, at: StoryMoment(chapter: 6)))
    }

    func testABodyThatIsReplacedLeavesTheFactsBehind() {
        var e = saved(entry("odile", traits: ["age": "30 years old", "chest": "small", "hair": "red hair"]))
        e.layers = [LookLayer(id: "raven", label: "Raven", start: StoryMoment(chapter: 2), paint: .replace, text: "a glossy black raven", keeps: ["chest"])]
        let look = VisualGuide(entries: [e]).pictureLook(e, at: StoryMoment(chapter: 3), ownSheet: true)
        XCTAssertFalse(look.contains("chest"))
        XCTAssertFalse(look.contains("cm tall"))
    }

    func testAPhotosSheetLeavesTheGuessesOut() {
        let e = saved(entry("marl", "A man of sixty with a white beard"))
        let guide = VisualGuide(entries: [e])
        XCTAssertTrue(guide.pictureLook(e).contains("cm tall"))
        XCTAssertFalse(guide.pictureLook(e, fromPhoto: true).contains("cm tall"))
    }

    func testOnlyAnAdultGetsAnAdultsProportions() {
        XCTAssertTrue(AdultLooks.sheetProportions(look: "A man of sixty").contains("eight heads"))
        XCTAssertFalse(AdultLooks.sheetProportions(look: "a hooded figure in grey").contains("eight heads"))
        XCTAssertFalse(AdultLooks.sheetProportions(look: "a girl of nine").contains("eight heads"))
    }

    func testAFigureIsOnlySpokenOfForAKnownAdult() {
        XCTAssertEqual(BodyFacts.plain("A girl of twelve with a small chest, red hair, blue dress."), "A girl of twelve, red hair, blue dress.")
        XCTAssertEqual(BodyFacts.plain("Curvy figure. Red hair."), "Red hair.")
        XCTAssertEqual(BodyFacts.plain("A girl of twelve. Chest size: full. Red hair."), "A girl of twelve. Red hair.")
        XCTAssertEqual(BodyFacts.plain("A mermaid of twelve with a large bust, green tail."), "A mermaid of twelve, green tail.")
        XCTAssertEqual(BodyFacts.plain("A hooded woman, her chest is large, grey cloak"), "A hooded woman, grey cloak")
        XCTAssertEqual(BodyFacts.plain("A boy of ten. Fitness: fit. Red hair."), "A boy of ten. Red hair.")
        for (look, plain) in [
            ("A girl of 16. Slim build, a large bust, red hair.", "A girl of 16. Slim build, red hair."),
            ("A girl of 14 with a full bust under a tight bodice, red hair.", "A girl of 14 in a bodice, red hair."),
            ("A boy of 14, bare chest painted with runes, red hair.", "A boy of 14, red hair."),
            ("A girl of 15 with a large, firm bust and red hair.", "A girl of 15 with red hair."),
            ("A girl of 15 has small breasts.", "A girl of 15."),
            ("A girl of 15. Her chest is flat and her hair is red.", "A girl of 15. and her hair is red."),
            ("A flat-chested girl of 15.", "girl of 15."),
            ("A girl of 14 with a flat chest in a red school uniform.", "A girl of 14 in a red school uniform."),
            ("A girl of 14 with a petite bust, red hair.", "A girl of 14, red hair."),
            ("A girl of 14. Her chest is still flat.", "A girl of 14."),
            ("A girl of 14 with a flat chest covered by a red school uniform.", "A girl of 14 in a red school uniform."),
            ("A girl of 14, well-endowed, red hair.", "A girl of 14, red hair."),
            ("A girl of 14 with curves, red hair.", "A girl of 14, red hair."),
            ("make her chest bigger", ""),
            ("a boy with a rune painted on the small chest", "a boy with a rune painted"),
            ("A girl of 14, wide hips, thick thighs, red hair.", "A girl of 14, red hair."),
            ("A topless boy of 14, C-cup, red hair.", "boy of 14, red hair."),
        ] {
            XCTAssertEqual(BodyFacts.plain(look), plain)
        }
        XCTAssertEqual(["chest: full", "fitness: very fit", "build: curvy build", "hair: red"].compactMap(BodyFacts.plainChange), ["hair: red"])
        for same in ["A boy of 12 holding a cup", "a cup-bearer of 12", "a boy with a cup", "a boy pulling a heavy chest", "a boy with a deep chest wound", "a boy with a large chest full of coins", "a boy carrying a small chest, red hair", "a girl sitting on a large wooden chest", "a boy in a double-breasted coat",
                     "a girl with a small chest pocket on her shirt", "a boy carrying a small chest of coins", "a girl with a small chest of coins", "a boy beside a marble bust", "a girl with an hourglass pendant",
                     "A guard in a steel breastplate, a leather chest strap", "a robin with a red breast", "a curved sword at the belt", "an old oak chest"] {
            XCTAssertEqual(BodyFacts.plain(same), same)
        }
        let unknown = entry("shade", "a hooded figure with ample curves, grey cloak")
        XCTAssertEqual(VisualGuide(entries: [unknown]).pictureLook(unknown), "A hooded figure, grey cloak.")
    }

    // MARK: Files

    func testAnotherPlayersFileProvesNoAge() {
        var e = entry("odile", traits: ["age": "30 years old", "chest": "small chest", "hair": "red hair"])
        e.ageHidden = true
        e.fromElsewhere()
        XCTAssertNil(value("chest", e))
        XCTAssertTrue(e.ageIsOpen)
        XCTAssertFalse(isAdult(e))
    }

    func testAPictureSpeaksOfThemAsPeopleDo() {
        XCTAssertEqual(BodyFacts.spoken("44 years old. Man. 190 cm tall."), "A man of 44. 190 cm tall.")
        XCTAssertEqual(BodyFacts.spoken("312 years old, looks about 30. Elf man. Grey eyes."), "An elf man of 312 who looks about 30. Grey eyes.")
        XCTAssertEqual(BodyFacts.spoken("A tall man. 44 years old."), "A tall man. 44 years old.")
        let elf = AdultLooks.facts(look: "An elf man of 312 who looks about 30. Grey eyes.")
        XCTAssertEqual(elf.stage, .adult)
        XCTAssertEqual(elf.age, 30)
        XCTAssertEqual(AdultLooks.facts(look: "A boy of 10. 138 cm tall.").stage, .child)
        let e = saved(entry("odile", traits: ["age": "19 years old", "gender": "woman", "height": "158 cm tall", "hair": "red hair"]))
        let look = VisualGuide(entries: [e]).pictureLook(e)
        XCTAssertTrue(look.hasPrefix("A woman of 19. 158 cm tall."), look)
        XCTAssertFalse(AdultLooks.sheetLook(look).contains("A woman of 19."), "said once")
    }

    func testAnyoneMarkedWithoutAPictureKeepsTheirBody() {
        let people = [AdultLooks.Person(key: "bertok", look: "A man of 44. 190 cm tall. Overweight, broad. Dark brown skin. Brown eyes. Shaved head, black beard."),
                      AdultLooks.Person(key: "pim", look: "A boy of 10. 138 cm tall. Lean build. Curly black hair.")]
        let s = AdultLooks.scene("The baker @bertok hands bread to the errand runner @pim.", people: people)
        XCTAssertEqual(s.words["bertok"], "baker")
        XCTAssertEqual(AdultLooks.bystander(people[0], words: s.words["bertok"], calledChild: false),
                       "The baker is a man of 44. 190 cm tall. Overweight, broad. Dark brown skin. Shaved head, black beard.")
        XCTAssertEqual(AdultLooks.bystander(people[1], words: s.words["pim"], calledChild: false),
                       "The errand runner is a child. A boy of 10. 138 cm tall. Lean build. Curly black hair.")
    }

    func testSomeoneShortIsntEightHeadsTall() {
        XCTAssertFalse(AdultLooks.sheetProportions(look: "A dwarf woman of 90 who looks about 45. 128 cm tall. Muscular, stocky.").contains("eight heads"))
        XCTAssertTrue(AdultLooks.sheetProportions(look: "A man of 44. 190 cm tall.").contains("eight heads"))
    }

    func testAFilesAgeStaysAClaimInAStoryThatHadNone() {
        for mine in [entry("odile", traits: ["age": "young woman", "hair": "red hair"]), entry("odile", "a hooded figure"),
                     entry("odile", traits: ["age": "15 years old"])] {
            var theirs = entry("odile", traits: ["age": "30 years old", "hair": "black hair"], voice: "female, 30s")
            theirs.fromElsewhere()
            XCTAssertFalse(isAdult(CanonRules.adopt(theirs, keeping: mine, clock: nil)), mine.look)
        }
    }

    func testMarkingAFilesAgeIsNoDifference() {
        let before = entry("odile", traits: ["age": "30 years old", "hair": "black hair"])
        var marked = before
        marked.fromElsewhere()
        XCTAssertEqual(CanonRules.comparable(marked), CanonRules.comparable(before))
        var hidden = before
        hidden = hidden.with(traits: hidden.traits + [LookTrait(key: "chest", text: "small")])
        hidden.ageHidden = true
        XCTAssertEqual(CanonRules.comparable(hidden), CanonRules.comparable(before))
    }

    func testASharedFileNeverHasAChestSize() {
        var e = entry("odile", traits: ["age": "30 years old", "chest": "small"])
        e.layers = [LookLayer(id: "years", label: "Years later", start: StoryMoment(chapter: 1), paint: .swap, sets: ["chest": "full", "hair": "grey"], world: true)]
        let out = UniverseLibrary.exportGuide(VisualGuide(entries: [e]), players: [], readyMade: [], pictures: []).guide.entry("odile")
        XCTAssertEqual(out?.traits.map(\.key), ["age"])
        XCTAssertEqual(out?.layers?.first?.sets, ["hair": "grey"])
    }

    func testAnEntryWithoutLinesIsNotRead() {
        let json = #"{"key":"marl","kind":"character","name":"Marl","look":"A man of sixty, white beard"}"#
        XCTAssertThrowsError(try JSONDecoder().decode(VisualEntry.self, from: Data(json.utf8)))
    }

    func testGuessesAreNoDifferenceBetweenTwoVersions() {
        let plain = entry("marl", traits: ["age": "sixty years old", "gender": "man", "hair": "white beard"])
        XCTAssertFalse(saved(plain).guessed.isEmpty)
        XCTAssertEqual(CanonRules.comparable(plain).look, CanonRules.comparable(saved(plain)).look)
    }

    func testTheUniversesGuessesDontReplaceThisStorysBody() {
        let mine = entry("odile", traits: ["age": "30 years old", "height": "160 cm tall", "hair": "red hair"])
        let theirs = entry("odile", "").with(traits: .init(["age": "24 years old", "height": "171 cm tall"], by: .app) + [LookTrait(key: "hair", text: "black hair")])
        let e = CanonRules.adopt(theirs, keeping: mine, clock: nil)
        XCTAssertEqual(value("hair", e), "black hair")
        XCTAssertEqual(value("age", e), "30 years old")
        XCTAssertEqual(value("height", e), "160 cm tall")
        XCTAssertEqual(e.guessed, [])
    }
}
