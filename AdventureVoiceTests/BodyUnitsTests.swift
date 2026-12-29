import XCTest
#if canImport(AdventureCore)
@testable import AdventureCore
#endif

/// Heights and weights in either unit (Core/BodyUnits.swift), and what a weight may and may not reach.
final class BodyUnitsTests: XCTestCase {
    private let now = StoryMoment(chapter: 3, turn: 2)

    private func guide(_ look: String, _ traits: [String: String] = [:]) -> VisualGuide {
        var e = VisualEntry(key: "odile", kind: "character", name: "Odile", look: look)
        if !traits.isEmpty { e.setAnchor(traits: traits.sorted { $0.key < $1.key }.map { LookTrait(key: $0.key, text: $0.value) }) }
        return VisualGuide(entries: [e])
    }

    private func suggested(_ key: String, _ look: String, voice: String? = nil) -> String? {
        BodyFacts.missing(traits: [], look: look, voice: voice, key: "odile", isMember: false, hasBorn: false, knownAdult: true)
            .first { $0.key == key }?.text
    }

    private func cm(_ look: String) -> Int { suggested("height", look).flatMap(BodyUnits.centimetres).map { Int($0) } ?? 0 }

    func testAHeightReadsInEitherUnit() {
        XCTAssertEqual(BodyUnits.shown("height", "180 cm tall", imperial: true), "5 ft 11 in tall")
        XCTAssertEqual(BodyUnits.shown("height", "180 cm tall", imperial: false), "180 cm tall")
        for text in ["5 ft 11 in tall", "5'11\"", "5 feet 11 inches", "1.8 m", "1,80 m tall", "180 cm"] {
            XCTAssertEqual(BodyUnits.shown("height", text, imperial: false), "180 cm tall", text)
        }
        XCTAssertEqual(BodyUnits.shown("height", "6 ft tall", imperial: true), "6 ft 0 in tall")
        for text in ["as tall as a door", "about 180 cm tall", "three feet tall"] {
            XCTAssertEqual(BodyUnits.shown("height", text, imperial: true), text)
        }
    }

    func testEveryInchComesBackAsTyped() {
        for inches in 12...95 {
            let saved = BodyUnits.typed("height", "\(inches / 12)", "\(inches % 12)", imperial: true)
            XCTAssertEqual(BodyUnits.fields("height", saved ?? "", imperial: true)?.first, "\(inches / 12)")
            XCTAssertEqual(BodyUnits.fields("height", saved ?? "", imperial: true)?.second, "\(inches % 12)")
        }
    }

    func testAWeightKeepsTheUnitItWasTypedIn() {
        XCTAssertEqual(BodyUnits.typed("weight", "180", imperial: true), "180 lb")
        XCTAssertEqual(BodyUnits.typed("weight", "82,5", imperial: false), "82.5 kg")
        XCTAssertEqual(BodyUnits.shown("weight", "180 lb", imperial: true), "180 lb")
        XCTAssertEqual(BodyUnits.shown("weight", "180 lb", imperial: false), "82 kg")
        XCTAssertEqual(BodyUnits.shown("weight", "82.5 kg", imperial: false), "82.5 kg")
        XCTAssertEqual(BodyUnits.shown("weight", "82.5 kg", imperial: true), "182 lb")
        XCTAssertEqual(BodyFacts.checked("weight", "180 pounds"), "180 lb")
        XCTAssertEqual(BodyFacts.checked("weight", "1,200 kg"), "1200 kg")
        for text in ["82", "heavy", "0 kg", "11 stone"] { XCTAssertNil(BodyFacts.checked("weight", text), text) }
    }

    func testOnlyNumbersThatMakeAValueCanBeSaved() {
        XCTAssertEqual(BodyUnits.typed("height", "5", "", imperial: true), "152 cm tall")
        XCTAssertEqual(BodyUnits.typed("height", "", "70", imperial: true), "178 cm tall")
        XCTAssertNil(BodyUnits.typed("height", "5", "14", imperial: true))
        for bad in ["", "abc", "0", "9999999999999999999999"] {
            XCTAssertNil(BodyUnits.typed("height", bad, imperial: false), bad)
            XCTAssertNil(BodyUnits.typed("height", bad, bad, imperial: true), bad)
            XCTAssertNil(BodyUnits.typed("weight", bad, imperial: false), bad)
        }
    }

    func testAWeightIsNeverSuggestedNorPainted() {
        var g = guide("", ["age": "34 years old", "gender": "woman", "build": "lean build", "hair": "red hair"])
        let before = g.pictureLook(g.entries[0], at: now)
        XCTAssertEqual(g.bodyRows("odile", now: now).first { $0.key == "weight" }?.source, .unknown)
        for w in ["12 kg", "16 lb", "82 kg", "180 lb"] {
            XCTAssertNil(g.stateBody([LookTrait(key: "weight", text: w)], for: "odile"))
            XCTAssertEqual(g.bodyRows("odile", now: now).first { $0.key == "weight" }?.value, w)
            XCTAssertTrue(g.entries[0].look.contains("Weight: \(w)"), g.entries[0].look)
            XCTAssertEqual(g.pictureLook(g.entries[0], at: now), before)
            XCTAssertEqual(AdultLooks.facts(look: g.entries[0].look), AdultLooks.facts(look: "34 years old. Woman. Lean build. Red hair."),
                           "a weight is no age and no size")
        }
    }

    func testAnEditedLookKeepsOneWeightAndPaintsNone() {
        var g = guide("", ["age": "34 years old", "gender": "woman", "build": "lean build", "hair": "red hair"])
        XCTAssertNil(g.stateBody([LookTrait(key: "weight", text: "82 kg")], for: "odile"))
        let old = g.entries[0]
        // The look editor saves plain words: once as they were, once with other hair, once with another weight.
        for (text, weight) in [(old.look, "82 kg"), (old.look.replacingOccurrences(of: "ed hair", with: "ed braid"), "82 kg"),
                               (old.look.replacingOccurrences(of: "82", with: "90"), "90 kg"), ("A lean woman of 34 with red hair", "82 kg")] {
            var e = old
            e.setAnchor(text)
            _ = e.settleBody(after: old, clock: nil)
            g.entries[0] = e
            XCTAssertEqual(g.bodyRows("odile", now: now).first { $0.key == "weight" }?.value, weight, text)
            XCTAssertEqual(e.look.components(separatedBy: " kg").count, 2, e.look)
            XCTAssertFalse(g.pictureLook(e, at: now).contains("kg"), g.pictureLook(e, at: now))
        }
    }

    func testAWeightAloneIsNoReasonToPaint() {
        XCTAssertEqual(BodyFacts.unweighed("34 years old. Weight: 82 kg. Lean build."), "34 years old. Lean build.")
        XCTAssertEqual(BodyFacts.unweighed("Red hair, weight: 180 lb"), "Red hair")
        XCTAssertEqual(BodyFacts.unweighed("A lean man with a 20 kg hammer"), "A lean man with a 20 kg hammer")
        XCTAssertEqual(LayerSheetRules.changes(["weight": "120 kg"]), [])
        XCTAssertEqual(LayerSheetRules.changes(["weight": "120 kg", "hair": "grey hair"]), ["hair: grey hair"])
    }

    func testAWeightWithoutAnAgeIsNoAge() {
        var g = guide("A woman with red hair, blue coat")
        XCTAssertNil(g.stateBody([LookTrait(key: "weight", text: "55 kg")], for: "odile"))
        XCTAssertNil(AdultLooks.facts(look: g.entries[0].look).age)
        XCTAssertEqual(g.bodyRows("odile", now: now).first { $0.key == "age" }?.source, .proposed)
    }

    func testSuggestionsAgreeWithTheLook() {
        for look in ["A huge scarred man", "Huge slab-shouldered man, bald", "Man, huge"] { XCTAssertTrue((192...199).contains(cm(look)), look) }
        XCTAssertTrue((177...184).contains(cm("Tall powerful woman")))
        XCTAssertEqual(suggested("fitness", "Tall powerful woman"), "fit")
        XCTAssertEqual(suggested("fitness", "A man, once massive now gaunt"), "weak")
        for look in ["A man with a huge sword", "A man in a tall hat", "A man beside a tall woman", "A man, huge hands"] {
            XCTAssertTrue((170...184).contains(cm(look)), look)
        }
        let years = 20...27
        XCTAssertTrue(years.contains(AdultLooks.facts(look: suggested("age", "A young man in a coat") ?? "").age ?? 0))
        XCTAssertTrue(years.contains(AdultLooks.facts(look: suggested("age", "A woman in a coat", voice: "young woman, low") ?? "").age ?? 0))
        XCTAssertFalse(years.contains(AdultLooks.facts(look: suggested("age", "A man in a coat") ?? "").age ?? 0))
    }

    func testFillingInLeavesTheAgeOutAndIsDoneOnce() throws {
        var g = guide("A woman with red hair, blue coat")
        g.entries.append(VisualEntry(key: "gate", kind: "place", name: "The Salt Gate", look: "A stone gate"))
        XCTAssertEqual(g.fillBody(for: ["odile", "gate", "nobody"], now: now), ["odile"])
        let rows = g.bodyRows("odile", now: now)
        XCTAssertEqual(rows.first { $0.key == "height" }?.source, .guessed)
        XCTAssertEqual(rows.first { $0.key == "age" }?.source, .proposed)
        XCTAssertEqual(g.entries[0].guessed, ["height", "build", "skin"])
        XCTAssertEqual(g.entries[1].look, "A stone gate")
        XCTAssertEqual(g.fillBody(for: ["odile"], now: now), [])
        var bare = g.entries[0]
        bare.dropGuessed()
        XCTAssertEqual(bare.look, "A woman with red hair, blue coat", "what was said is still there word for word")
    }

    func testFillingInMakesNoAdultOfAChild() {
        var g = guide("A small girl with red hair")
        _ = g.fillBody(for: ["odile"], now: now)
        let e = g.entries[0]
        XCTAssertEqual(AdultLooks.facts(look: e.look).stage, .child)
        XCTAssertFalse(e.anchorTraits.contains { BodyFacts.adultOnly.contains($0.key) || $0.key == "age" })
    }

    /// A height filled in for a small child doesn't stay on someone the player says is sixteen.
    func testACorrectionWorksOutAgainWhatWasFilledIn() throws {
        var g = guide("A girl with red hair")
        _ = g.fillBody(for: ["odile"], now: now)
        func height() throws -> Int { try XCTUnwrap(g.entries[0].anchorTraits.first { $0.key == "height" }.flatMap { BodyUnits.centimetres($0.text) }.map { Int($0) }) }
        XCTAssertLessThan(try height(), 155)
        XCTAssertNil(g.stateBody([LookTrait(key: "age", text: "16 years old")], for: "odile"))
        _ = g.fillBody(for: ["odile"], anew: true, now: now)
        XCTAssertEqual(try height(), 168)
        XCTAssertNil(g.stateBody([LookTrait(key: "height", text: "160 cm tall")], for: "odile"))
        _ = g.fillBody(for: ["odile"], anew: true, now: now)
        XCTAssertEqual(try height(), 160, "what was said stays")
    }

    func testProseWithFilledInTraitsIsStillSplitWhenTheStoryIsBroughtUpToDate() {
        var g = guide("A woman with red hair, blue coat")
        _ = g.fillBody(for: ["odile"], now: now)
        XCTAssertTrue(LookUpkeep.backfillNote(guide: g, now: now)?.contains("odile") == true)
    }

    func testFillingInKeepsThePicturesGood() {
        var g = guide("A woman with red hair, blue coat")
        let was = PlateRules.lookHash(g.entries[0].look)
        g.entries[0].sheet = true
        g.entries[0].referenceImage = "sheet-a.png"
        g.entries[0].plates = [Plate(id: "pl-1", role: .turnaround, file: "plate-1.png", lookHash: was, engine: PlateRules.pcEngine, kept: Date()),
                               Plate(id: "pl-2", role: .costume, file: "plate-2.png", lookHash: "older", engine: PlateRules.pcEngine, kept: Date())]
        XCTAssertEqual(g.fillBody(for: ["odile"], now: now), ["odile"])
        XCTAssertNotNil(PlateRules.usable(.turnaround, of: g.entries[0]))
        XCTAssertNil(PlateRules.usable(.costume, of: g.entries[0]), "one from an earlier look stays old")
        XCTAssertFalse(g.entries[0].anchorTraits.contains { $0.key == "skin" }, "a picture already shows it")
    }
}
