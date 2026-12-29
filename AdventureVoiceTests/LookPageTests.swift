import XCTest
#if canImport(AdventureCore)
@testable import AdventureCore
#endif

/// The lines on a character's page (Engine/LookPage.swift).
final class LookPageTests: XCTestCase {
    private let now = StoryMoment(chapter: 3, turn: 2)

    /// A character saved from plain words.
    private func guide(_ look: String, _ change: (inout VisualEntry) -> Void = { _ in }) -> VisualGuide {
        var e = VisualEntry(key: "odile", kind: "character", name: "Odile", look: look)
        change(&e)
        return VisualGuide(entries: [e.saved()])
    }

    /// One with just these lines.
    private func guide(_ traits: [LookTrait]) -> VisualGuide {
        VisualGuide(entries: [VisualEntry(key: "odile", kind: "character", name: "Odile", traits: traits)])
    }

    private let adult: [LookTrait] = .init(["age": "30 years old", "gender": "woman", "fitness": "fit", "chest": "average"])

    private func row(_ key: String, _ g: VisualGuide) -> LookPage.Row? { g.lookRows("odile", now: now).first { $0.key == key } }

    private func isAdult(_ g: VisualGuide) -> Bool {
        AdultLooks.isKnownAdult(g.person(g.entries[0], look: g.pictureLook(g.entries[0], at: now), at: now))
    }

    private func write(_ look: String, _ g: inout VisualGuide) {
        g.entries[0].write([LookTrait(key: "look", text: look)], clock: g.clock)
    }

    func testEveryFactHasOneLineWithItsValue() {
        let g = guide("A woman with red hair, blue coat")
        for k in ["age", "height", "build", "skin"] { XCTAssertEqual(row(k, g)?.source, .guessed, k) }
        XCTAssertEqual(row("gender", g)?.shown, "Woman")
        XCTAssertEqual(row("hair", g)?.shown, "Red hair")
        XCTAssertEqual(row("clothing", g)?.shown, "Blue coat")
        XCTAssertEqual(row("footwear", g)?.source, .unknown)
        for k in ["gender", "hair", "clothing"] {
            XCTAssertEqual(row(k, g)?.source, .stated, k)
            XCTAssertEqual(row(k, g)?.canEdit, true, k)
        }
        let keys = g.lookRows("odile", now: now).map(\.key)
        XCTAssertEqual(Set(keys).count, keys.count)
        XCTAssertNil(row("chest", g), "nobody has said her age")
        XCTAssertNil(row("fitness", g))
        XCTAssertFalse(isAdult(g))
    }

    func testAChangedLineIsChangedEverywhere() {
        var g = guide("A woman with red hair, blue coat")
        XCTAssertNil(g.setLine("hair", to: "short black hair", for: "odile", now: now))
        XCTAssertEqual(row("hair", g)?.value, "short black hair")
        XCTAssertFalse(g.entries[0].look.lowercased().contains("red"), g.entries[0].look)
        XCTAssertTrue(g.pictureLook(g.entries[0], at: now).lowercased().contains("short black hair"))
        // The storyteller's next words don't undo it.
        let r = g.entries[0].write([LookTrait(key: "hair", text: "red hair")], clock: nil)
        XCTAssertEqual(r.kept, ["hair"])
        XCTAssertEqual(row("hair", g)?.value, "short black hair")
        XCTAssertNil(g.setLine("hair", to: "", for: "odile", now: now))
        XCTAssertEqual(row("hair", g)?.source, .unknown)
    }

    func testSomeoneAlreadyPicturedGetsNoSkinSuggested() {
        var g = guide(.init(["gender": "woman", "hair": "red hair"]))
        g.entries[0].sheet = true
        g.entries[0].write([LookTrait(key: "clothing", text: "blue coat")], clock: nil)
        XCTAssertEqual(row("skin", g)?.source, .unknown)
        XCTAssertEqual(row("height", g)?.source, .guessed)
    }

    func testWhatTheWordsShowIsntSuggestedOtherwise() {
        for look in ["Young woman, pale and sweat-soaked", "A slim woman, thin smile, pale smooth face", "A thin, sallow woman"] {
            XCTAssertNotEqual(row("skin", guide(look))?.source, .guessed, look)
        }
        XCTAssertEqual(row("skin", guide("A woman with pale grey eyes"))?.source, .guessed)
        XCTAssertEqual(row("build", guide("A skinny woman in a coat"))?.source, .stated)
    }

    func testACorrectedPallorReplacesTheSavedSkin() {
        var g = guide("A woman with red hair")
        XCTAssertEqual(row("skin", g)?.source, .guessed)
        write("A pale, sallow woman", &g)
        XCTAssertEqual(row("skin", g)?.source, .stated)
        XCTAssertTrue(row("skin", g)?.value?.contains("sallow") == true)
    }

    func testAnotherLineLeavesTheAgeOpen() {
        var g = guide("A woman with red hair, blue coat")
        XCTAssertNil(g.setLine("height", to: "172", for: "odile", now: now))
        XCTAssertEqual(row("height", g)?.source, .stated)
        XCTAssertEqual(row("height", g)?.value, "172 cm tall")
        XCTAssertEqual(row("age", g)?.source, .guessed)
        XCTAssertFalse(isAdult(g))
    }

    func testConfirmingTheAgeMakesItCount() {
        var g = guide("A woman with red hair, blue coat")
        XCTAssertTrue(g.confirmAge(for: "odile", now: now))
        XCTAssertEqual(row("age", g)?.source, .stated)
        XCTAssertEqual(row("age", g)?.canConfirm, false)
        XCTAssertTrue(isAdult(g))
        XCTAssertEqual(row("chest", g)?.source, .unknown, "never suggested")
        XCTAssertFalse(g.confirmAge(for: "odile", now: now))
    }

    func testAnAgeFromElsewhereIsConfirmedAsItIs() {
        var g = guide([LookTrait(key: "age", text: "30 years old", by: .unconfirmed), LookTrait(key: "gender", text: "woman")])
        XCTAssertEqual(row("age", g)?.canConfirm, true)
        XCTAssertFalse(isAdult(g))
        let look = g.entries[0].pictureHash
        XCTAssertTrue(g.confirmAge(for: "odile", now: now))
        XCTAssertTrue(isAdult(g))
        XCTAssertEqual(g.entries[0].pictureHash, look, "nothing is painted for it")
    }

    func testAChildIsNeverMadeAnAdult() {
        for look in ["A girl of twelve with red hair", "A girl with red hair", "A fourteen-year-old with red hair"] {
            var g = guide(look)
            let was = g.entries[0].look
            XCTAssertNotNil(g.setLine("age", to: "25 years old", for: "odile", now: now), look)
            XCTAssertEqual(g.entries[0].look, was)
            XCTAssertNil(row("chest", g))
        }
        var g = guide("A girl with red hair")
        XCTAssertNotNil(g.setLine("gender", to: "woman", for: "odile", now: now))
        XCTAssertEqual(row("gender", g)?.value, "girl")
    }

    func testAChildsOwnAgeCanBeConfirmed() {
        var g = guide("A girl with red hair")
        XCTAssertEqual(row("age", g)?.canConfirm, true)
        XCTAssertTrue(g.confirmAge(for: "odile", now: now))
        XCTAssertFalse(isAdult(g))
        XCTAssertNotNil(g.setLine("age", to: "25 years old", for: "odile", now: now))
    }

    func testACorrectionThatMakesAChildAnAdultCantBeConfirmed() {
        var g = guide("A girl of twelve with red hair")
        write("A woman of 25 with red hair", &g)
        XCTAssertEqual(g.entries[0].wasChild, true)
        XCTAssertEqual(row("age", g)?.canConfirm, false)
        XCTAssertFalse(g.confirmAge(for: "odile", now: now))
        g.entries[0].confirmAge()
        XCTAssertFalse(isAdult(g))
        // Written once more, it's still so.
        write("A woman of 30 with red hair", &g)
        XCTAssertFalse(isAdult(g))
    }

    func testAChildsAgeStaysAChilds() {
        var g = guide("Red hair, green eyes")
        XCTAssertNil(g.setLine("age", to: "12", for: "odile", now: now))
        XCTAssertEqual(row("age", g)?.value, "12 years old")
        XCTAssertNotNil(g.setLine("age", to: "30", for: "odile", now: now))
        XCTAssertNil(g.setLine("age", to: "14", for: "odile", now: now))
    }

    func testAnAgeUnderEighteenTakesTheAdultTraitsAway() {
        var g = guide(adult)
        XCTAssertNotNil(row("chest", g))
        XCTAssertNil(g.setLine("age", to: "15", for: "odile", now: now))
        XCTAssertTrue(Set(g.entries[0].traits.map(\.key)).isDisjoint(with: BodyFacts.adultOnly))
        XCTAssertNil(row("chest", g))
    }

    func testAHiddenYearOfBirthIsntShown() {
        var g = guide("Red hair, looks about 30") { $0.born = 700; $0.ageHidden = true }
        g.clock = StoryClock()
        g.clock?.set(1000, from: 1)
        XCTAssertFalse(g.lookRows("odile", now: now).contains { $0.value?.contains("300") == true })
        g.entries[0].ageHidden = nil
        XCTAssertEqual(row("age", g)?.value, "300 years old")
        XCTAssertEqual(row("age", g)?.canEdit, false)
    }

    func testAChildDoesntGrowUpInTwoSteps() {
        // On the page: the word that says child can't be taken away first.
        var g = guide(.init(["gender": "girl", "hair": "red hair"]))
        XCTAssertNotNil(g.setLine("gender", to: "nonbinary", for: "odile", now: now))
        XCTAssertEqual(row("gender", g)?.value, "girl")
        // In the look: through words that say nothing of an age, also where the first words had no line of their own.
        for look in ["A girl with red hair", "A schoolgirl with red hair", "A teenage sailor with red hair", "A fourteen-year-old apprentice with red hair",
                     "Freckled fourteen-year-old with red hair", "Red hair, a fourteen-year-old apprentice"] {
            g = guide(look)
            write("Red hair, freckles", &g)
            write("A woman of 25 with red hair", &g)
            XCTAssertEqual(g.entries[0].wasChild, true, look)
            XCTAssertFalse(g.confirmAge(for: "odile", now: now), look)
            XCTAssertFalse(isAdult(g), look)
        }
    }

    func testASmallAdultCanStillBeConfirmed() {
        for look in ["Red hair, small frame", "Red hair, kid gloves", "Red hair, a baby blue coat", "Red hair, a sea urchin brooch",
                     "Red hair, wears a ten year old coat", "Red hair, a ten-year-old scar across the cheek", "Red hair, baby-blue eyes",
                     "Red hair, a sea-urchin brooch"] {
            var g = guide(look)
            write("A woman of 25 with red hair", &g)
            XCTAssertNil(g.entries[0].wasChild, look)
            XCTAssertTrue(g.confirmAge(for: "odile", now: now), look)
            // A small frame stays in the look, and pictures keep the careful rules for it.
            XCTAssertEqual(isAdult(g), !look.contains("small frame"), look)
        }
    }

    func testAChangeForAWhileTakesNothingAway() {
        var g = guide(adult)
        g.entries[0].layers = [layer("A large black raven", .replace)]
        XCTAssertNil(row("chest", g))
        XCTAssertNil(g.setLine("height", to: "172 cm tall", for: "odile", now: now))
        XCTAssertTrue(BodyFacts.adultOnly.allSatisfy { g.entries[0].line($0) != nil })
    }

    func testAChangeThatMakesThemAChildCloses() {
        var g = guide("Red hair, green eyes") { $0.layers = [self.layer("A girl of ten", .replace)] }
        XCTAssertEqual(g.setLine("age", to: "25 years old", for: "odile", now: now), "This can't be changed here.")
        XCTAssertFalse(g.confirmAge(for: "odile", now: now))
        g = guide("A woman of 30 with red hair") { $0.layers = [self.layer("A girl of ten in rags", .replace)] }
        XCTAssertNil(row("chest", g))
        XCTAssertNil(row("fitness", g))
    }

    func testAHiddenAgeHasNoSay() {
        var g = VisualGuide(entries: [VisualEntry(key: "odile", kind: "character", name: "Odile", look: "A woman who looks about 30", born: 988,
                                                  bornBy: .unconfirmed, ageHidden: true).saved()])
        g.clock = StoryClock()
        g.clock?.set(1000, from: 1)
        XCTAssertFalse(g.lookRows("odile", now: now).contains { $0.canConfirm || $0.value == "girl" })
        XCTAssertEqual(g.setLine("age", to: "31 years old", for: "odile", now: now), "This can't be changed here.")
    }

    private func layer(_ text: String, _ paint: LookLayer.Paint) -> LookLayer {
        LookLayer(id: "later", label: "Later", start: StoryMoment(chapter: 2), lasts: .permanent, paint: paint, text: text)
    }

    func testOnlyCharactersHaveLines() {
        let gate = VisualGuide(entries: [VisualEntry(key: "odile", kind: "place", name: "The Gate", look: "A tall stone gate")])
        XCTAssertTrue(gate.lookRows("odile", now: now).isEmpty)
        let raven = guide("a raven with glossy black feathers")
        XCTAssertEqual(raven.lookRows("odile", now: now).prefix(5).map(\.key), ["age", "height", "weight", "build", "skin"])
        XCTAssertEqual(row("being", raven)?.value, "raven")
        XCTAssertTrue(Set(raven.lookRows("odile", now: now).map(\.key)).isDisjoint(with: ["gender", "fitness", "chest"]))
        XCTAssertFalse(raven.lookRows("odile", now: now).contains { $0.canConfirm })
    }

    // MARK: In your own words

    func testWordsAreShownAsLinesBeforeTheyAreSaved() throws {
        let g = guide("A woman of 30 with red hair, blue coat")
        XCTAssertNil(g.lookPreview("odile", g.entries[0].look, placed: [:]), "nothing changed")
        let p = try XCTUnwrap(g.lookPreview("odile", "A woman of 30 with black hair, blue coat, an odd sort of someone", placed: [:]))
        XCTAssertEqual(p.lines.map(\.key), ["hair", "marks"], "words without a line go with the marks")
        XCTAssertEqual(p.lines.first?.was, "red hair")
        XCTAssertEqual(p.lines.first?.now, "black hair")
        XCTAssertEqual(p.left.count, 1, "asked about, never dropped unseen")
        XCTAssertEqual(g.entries[0].value("hair"), "red hair", "looking saves nothing")
    }
}
