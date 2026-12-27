import Foundation
import XCTest
#if canImport(AdventureCore)
@testable import AdventureCore
#endif

/// Scene pictures are framed by the DM's shot and focus: only the focus people get reference pictures, the
/// action comes first, and background people are only the DM's own words.
final class SceneShotRulesTests: XCTestCase {
    func testTheSceneLineCarriesShotAndFocus() {
        let line = TurnParser.parseScene("[[scene: a captain roars at a boy | shot: Medium | focus: Rook, pip | cast: cook | place: deck]]")
        XCTAssertEqual(line?.shot, "medium")
        XCTAssertEqual(line?.focus, ["rook", "pip"])
        XCTAssertEqual(line?.cast, ["rook", "pip", "cook"])       // focus people are in view too, first
        XCTAssertEqual(line?.place, "deck")
        let old = TurnParser.parseScene("[[scene: a dark hall | cast: mira, tal | place: hall]]")
        XCTAssertNil(old?.shot)
        XCTAssertEqual(old?.focus, [])
    }

    func testShotWordsAreReadLeniently() {
        XCTAssertEqual(SceneShotRules.shot("close up"), .closeUp)
        XCTAssertEqual(SceneShotRules.shot("Closeup"), .closeUp)
        XCTAssertEqual(SceneShotRules.shot("wide shot"), .wide)
        XCTAssertEqual(SceneShotRules.shot("medium shot"), .medium)
        XCTAssertEqual(SceneShotRules.shot(nil), .medium)
    }

    func testFocusIsUpToFiveOnThePCAndOneForACloseUp() {
        let six = ["a", "b", "c", "d", "e", "f"]
        func focus(_ shot: String?, _ named: [String], onPC: Bool = true) -> [String] {
            SceneShotRules.focus(SceneLine(scene: "x", cast: six, place: nil, shot: shot, focus: named), onPC: onPC)
        }
        XCTAssertEqual(focus("medium", ["b"]), ["b"])
        XCTAssertEqual(focus("medium", six), ["a", "b", "c", "d", "e"])
        XCTAssertEqual(focus("medium", six, onPC: false), ["a", "b"])
        XCTAssertEqual(focus("close-up", ["b", "a"]), ["b"])
        XCTAssertEqual(focus("medium", ["a", "b", "A", "c"]), ["a", "b", "c"], "a key said twice is one person")
        XCTAssertEqual(focus("wide", []), ["a", "b", "c", "d", "e"])
        XCTAssertEqual(SceneShotRules.focus(SceneLine(scene: "x", cast: six, place: "hall", shot: "medium", focus: ["hall", "a", "b"]), onPC: false),
                       ["a", "b"], "the place has its own picture")
        XCTAssertEqual(focus(nil, []), ["a", "b"], "the scene's words don't say who does what")
    }

    func testMoreThanTwoPeopleShareTwoPictures() {
        XCTAssertEqual((0...5).map { SceneShotRules.shares(people: $0) }, [[], [1], [1, 1], [1, 2], [2, 2], [3, 2]])
        XCTAssertEqual(SceneShotRules.spots(6, shares: [3, 2, 1]).map(\.words),
                       ["the left of picture 1", "the middle of picture 1", "the right of picture 1",
                        "the left of picture 2", "the right of picture 2", "picture 3"])
        XCTAssertEqual(SceneShotRules.spots(2, shares: []).map(\.words), ["picture 1", "picture 2"])
        let people = [("Ana", "red hair"), ("Bel", "white bun"), ("Kit", "grey wings")]
        let t = SceneShotRules.prompt(style: "Oil painting", shot: .wide, scene: "The captain @ana points; the old woman @bel ducks; the winged woman @kit lands",
                                      pictured: people + [("Deck", "a ship's deck")], pictureKeys: ["ana", "bel", "kit", "deck"], shares: [1, 2, 1],
                                      unpictured: [], placeName: "Deck")
        XCTAssertTrue(t.contains("The captain from picture 1 points; the old woman from the left of picture 2 ducks; the winged woman from the right of picture 2 lands."), t)
        XCTAssertTrue(t.contains("Each person from the pictures appears exactly once. Picture 1: red hair. The left of picture 2: white bun. "
                                 + "The right of picture 2: grey wings. Picture 3 shows the setting: a ship's deck."), t)
        let view = SceneShotRules.prompt(style: "Oil painting", shot: .wide, scene: "The captain @ana points; @bel ducks; @kit lands",
                                         pictured: [("Deck", "a ship's deck")] + people, pictureKeys: ["deck", "ana", "bel", "kit"], shares: [1, 1, 2],
                                         unpictured: [], placeName: "Deck", fromView: true)
        XCTAssertTrue(view.contains("The captain from picture 2 points; from the left of picture 3 ducks; from the right of picture 3 lands."), view)
        XCTAssertTrue(view.contains("Picture 2: red hair. The left of picture 3: white bun."), view)
    }

    func testAViewIsOnlyForAWideShotOfUpToThree() {
        XCTAssertTrue(SceneShotRules.usesView(.wide, people: 0))
        XCTAssertTrue(SceneShotRules.usesView(.wide, people: 3))
        XCTAssertFalse(SceneShotRules.usesView(.wide, people: 4))
        XCTAssertFalse(SceneShotRules.usesView(.medium, people: 1))
    }

    func testPeopleStandSideBySideOnOneLine() {
        let row = SheetCropRules.sideBySide([(300, 800), (200, 600), (1664, 1664)])
        XCTAssertEqual([row.width, row.height], [300 + 40 + 200 + 40 + 832, 832])
        XCTAssertEqual(row.boxes.map(\.x), [0, 340, 580])
        XCTAssertEqual(row.boxes.map { $0.y + $0.height }, [832, 832, 832])
        XCTAssertEqual(row.boxes.map(\.width), [300, 200, 832])
    }

    func testAWideShotWithoutFocusDescribesEveryone() {
        XCTAssertTrue(SceneShotRules.describesEveryone(SceneLine(scene: "the crew scramble", cast: ["a", "b", "c", "d"], place: nil, shot: "wide")))
        XCTAssertFalse(SceneShotRules.describesEveryone(SceneLine(scene: "x", cast: ["a", "b", "c"], place: nil, shot: "wide", focus: ["a"])))
        XCTAssertFalse(SceneShotRules.describesEveryone(SceneLine(scene: "x", cast: ["a", "b", "c"], place: nil, shot: "medium")))
        let wide = SceneShotRules.prompt(style: "Oil painting", shot: .wide, scene: "The crew scramble across the deck",
                                         pictured: [("Mira", "red hair"), ("Pip", "skinny boy")], unpictured: [("Cook", "fat cook, apron")], placeName: nil)
        XCTAssertTrue(wide.hasSuffix("Picture 2: skinny boy. Also in front: fat cook, apron. Only the people described here appear."), wide)
    }

    func testExpressionsInALookAreLeftOut() {
        XCTAssertEqual(SceneShotRules.withoutExpression("curly red hair, green eyes, gentle smile, patched blue coat"),
                       "curly red hair, green eyes, patched blue coat")
        XCTAssertEqual(SceneShotRules.withoutExpression("scarred jaw, a permanent scowl"), "scarred jaw")
        XCTAssertEqual(SceneShotRules.withoutExpression("tall, grey beard"), "tall, grey beard")
    }

    func testFocusMarksLinkToTheirPictures() {
        XCTAssertEqual(SceneShotRules.linked("The captain @rook grabs the boy @Pip, who glares.", pictureKeys: ["pip", "rook"]),
                       "The captain from picture 2 grabs the boy from picture 1, who glares.")
        XCTAssertEqual(SceneShotRules.linked("The boy @pip stands by @old-pip.", pictureKeys: []), "The boy stands by.")
        XCTAssertEqual(SceneShotRules.plain("A woman @mira cries out"), "A woman cries out")
        // Voice tags would swallow braces, so the marks survive the turn parser.
        XCTAssertEqual(TurnParser.parse("Rain.\nA) Go\nB) Wait\nC) Hide\n[[scene: a woman @mira cries out | shot: close-up | focus: mira]]").scene?.scene,
                       "a woman @mira cries out")
    }

    func testThePromptPutsTheActionFirst() {
        let text = PictureWords.ready(SceneShotRules.prompt(
            style: "Oil painting.", shot: .medium, scene: "A captain @rook roars in fury at a frightened boy @pip; a cook ducks far behind",
            pictured: [("Pip", "skinny boy, ragged shirt")], pictureKeys: ["pip"], unpictured: [("Rook", "broad captain, black beard, gentle smile"), ("Deck", "wet ship deck at night")],
            placeName: "Deck"))
        XCTAssertTrue(text.hasPrefix("Oil painting. Medium shot, the people this moment is about large in the foreground. A captain roars in fury"), text)
        XCTAssertTrue(text.contains("A captain roars in fury at a frightened boy from picture 1;"), text)
        XCTAssertTrue(text.contains("Picture 1: skinny boy, ragged shirt."), text)
        XCTAssertTrue(text.contains("Also in front: broad captain, black beard."), text)
        XCTAssertTrue(text.contains("Setting: wet ship deck at night."), text)
        XCTAssertTrue(text.contains("Each person from the pictures appears exactly once."), text)
        XCTAssertFalse(text.contains("ordinary-looking"), text)
        XCTAssertTrue(text.hasSuffix(SceneShotRules.onlyDescribed + " " + PictureWords.noWriting), text)
        XCTAssertTrue(text.hasSuffix(PictureWords.noWriting), text)
    }

    func testEachPicturedPersonOnce() {
        let plain = "Each person from the pictures appears exactly once."
        XCTAssertNil(SceneShotRules.once(people: 0, shot: .medium))
        XCTAssertNil(SceneShotRules.once(people: 2, shot: .closeUp))
        XCTAssertEqual(SceneShotRules.once(people: 1, shot: .medium), plain)
        XCTAssertEqual(SceneShotRules.once(people: 2, shot: .medium),
                       "Picture 1 and picture 2 show two different people: each appears exactly once, and nobody else in the scene looks like either of them.")
        XCTAssertEqual(SceneShotRules.once(people: 2, shot: .wide), plain)
        XCTAssertEqual(SceneShotRules.once(people: 3, shot: .medium), plain)
        // A pictured place isn't a person.
        let text = SceneShotRules.prompt(style: "Oil painting", shot: .medium, scene: "A captain grabs a boy",
                                         pictured: [("Rook", "black beard"), ("Pip", "ragged shirt"), ("Deck", "ship deck")], unpictured: [], placeName: "Deck")
        XCTAssertTrue(text.contains("Picture 1 and picture 2 show two different people"), text)
        let close = SceneShotRules.prompt(style: "Oil painting", shot: .closeUp, scene: "A boy weeps", pictured: [("Pip", "ragged shirt")], unpictured: [], placeName: nil)
        XCTAssertFalse(close.contains("appears exactly once"), close)
    }

    func testOnlyDescribedPeopleAppearInMediumAndWideShots() {
        let wide = SceneShotRules.prompt(style: "Oil painting", shot: .wide, scene: "Two friends run across the deck past two guards",
                                         pictured: [("Mira", "red hair")], unpictured: [], placeName: nil)
        XCTAssertTrue(wide.hasSuffix("Picture 1: red hair. Only the people described here appear."), wide)
        let close = SceneShotRules.prompt(style: "Oil painting", shot: .closeUp, scene: "A woman weeps",
                                          pictured: [("Mira", "red hair")], unpictured: [], placeName: nil)
        XCTAssertFalse(close.contains(SceneShotRules.onlyDescribed), close)
    }

    func testAPicturedPlaceIsTheSetting() {
        let text = SceneShotRules.prompt(style: "Oil painting", shot: .closeUp, scene: "A woman smiles", pictured: [("Mira", "red hair"), ("Deck", "ship deck")],
                                         unpictured: [], placeName: "Deck")
        XCTAssertTrue(text.contains("Picture 2 shows the setting: ship deck."), text)
        XCTAssertTrue(text.contains("Tight close-up"), text)
        XCTAssertTrue(text.contains("one face fills the picture"), text)
        XCTAssertFalse(text.contains("overlapping"), text)
    }

    func testALorePictureIsNotFramedAsAMoment() {
        let text = SceneShotRules.prompt(style: "Oil painting", shot: nil, scene: "A rusted anchor on a stone pier", pictured: [], unpictured: [], placeName: nil)
        XCTAssertEqual(text, "Oil painting. A rusted anchor on a stone pier.")
    }

    func testOnePersonGetsTheSoloMoment() {
        let one = SceneShotRules.prompt(style: "Oil painting", shot: .wide, scene: "A knight @ada kneels in the mud before the gate",
                                        pictured: [("Ada", "silver armour"), ("Gate", "stone gate")], pictureKeys: ["ada", "gate"],
                                        unpictured: [], placeName: "Gate")
        XCTAssertTrue(one.contains(SceneShotRules.soloMoment), one)
        XCTAssertFalse(one.contains("interact with each other"), one)
        XCTAssertTrue(one.contains("A knight from picture 1 kneels"), one)
        let medium = SceneShotRules.prompt(style: "Oil painting", shot: .medium, scene: "A knight prays", pictured: [("Ada", "silver armour")],
                                           unpictured: [], placeName: nil)
        XCTAssertTrue(medium.contains(SceneShotRules.soloMoment), medium)
        // Someone else described in front, or two pictured people, keep the interacting moment.
        let withCook = SceneShotRules.prompt(style: "Oil painting", shot: .wide, scene: "A knight eats", pictured: [("Ada", "silver armour")],
                                             unpictured: [("Cook", "fat cook")], placeName: nil)
        XCTAssertTrue(withCook.contains(SceneShotRules.moment), withCook)
        let two = SceneShotRules.prompt(style: "Oil painting", shot: .wide, scene: "Two friends run",
                                        pictured: [("Mira", "red hair"), ("Pip", "ragged shirt")], unpictured: [], placeName: nil)
        XCTAssertTrue(two.contains(SceneShotRules.moment), two)
        let close = SceneShotRules.prompt(style: "Oil painting", shot: .closeUp, scene: "A knight weeps", pictured: [("Ada", "silver armour")],
                                          unpictured: [], placeName: nil)
        XCTAssertTrue(close.contains(SceneShotRules.closeUpMoment), close)
        XCTAssertFalse(close.contains(SceneShotRules.soloOnce), close)
    }

    func testOnePersonIsNamedOnce() {
        let wide = SceneShotRules.prompt(style: "Oil painting", shot: .wide, scene: "A knight @ada kneels while two guards watch",
                                         pictured: [("Ada", "silver armour")], pictureKeys: ["ada"], unpictured: [], placeName: nil)
        XCTAssertTrue(wide.contains(SceneShotRules.soloOnce), wide)
        XCTAssertFalse(wide.contains("Each person from the pictures"), wide)
        XCTAssertTrue(wide.contains(SceneShotRules.camera(.wide)), wide)
        let medium = SceneShotRules.prompt(style: "Oil painting", shot: .medium, scene: "A knight prays", pictured: [("Ada", "silver armour")],
                                           unpictured: [], placeName: nil)
        XCTAssertTrue(medium.contains(SceneShotRules.soloOnce), medium)
        XCTAssertTrue(medium.contains(SceneShotRules.camera(.medium)), medium)
        let withCook = SceneShotRules.prompt(style: "Oil painting", shot: .medium, scene: "A knight eats", pictured: [("Ada", "silver armour")],
                                             unpictured: [("Cook", "fat cook")], placeName: nil)
        XCTAssertTrue(withCook.contains("Each person from the pictures appears exactly once."), withCook)
        XCTAssertFalse(withCook.contains(SceneShotRules.soloOnce), withCook)
    }

    func testAMediumShotSeesThePlaceFromCloser() {
        let medium = SceneShotRules.prompt(style: "Oil painting", shot: .medium, scene: "A knight kneels", pictured: [("Ada", "silver armour"), ("Gate", "stone gate")],
                                           unpictured: [], placeName: "Gate")
        XCTAssertTrue(medium.contains("Picture 2 shows the setting from far away; this picture is much closer, so only the part right behind the people shows: stone gate."), medium)
        let wide = SceneShotRules.prompt(style: "Oil painting", shot: .wide, scene: "A knight kneels", pictured: [("Ada", "silver armour"), ("Gate", "stone gate")],
                                         unpictured: [], placeName: "Gate")
        XCTAssertTrue(wide.contains("Picture 2 shows the setting: stone gate."), wide)
    }

    private func twoPeopleAtTheGate(_ trim: SceneShotRules.Trim) -> String {
        SceneShotRules.prompt(style: "Oil painting", shot: .wide, scene: "A knight @ada argues with a smith @bo",
                              pictured: [("Ada", "silver armour"), ("Bo", "leather apron"), ("Gate", "tall stone gate with iron studs")],
                              pictureKeys: ["ada", "bo", "gate"], unpictured: [], placeName: "Gate",
                              crowds: ["Any Vell in view each look different."], trim: trim)
    }

    func testCrowdLinesComeLast() {
        let full = twoPeopleAtTheGate(.full)
        XCTAssertTrue(full.hasSuffix(SceneShotRules.onlyDescribed + " Any Vell in view each look different."), full)
    }

    func testTheGuardGivesUpCrowdsThenSettingWordsThenTheLongMoment() {
        let crowds = twoPeopleAtTheGate(.crowds)
        XCTAssertFalse(crowds.contains("Any Vell"), crowds)
        XCTAssertTrue(crowds.contains("Picture 3 shows the setting: tall stone gate"), crowds)
        let setting = twoPeopleAtTheGate(.settingWords)
        XCTAssertTrue(setting.contains("Picture 3 shows the setting."), setting)
        XCTAssertFalse(setting.contains("iron studs"), setting)
        XCTAssertTrue(setting.contains(SceneShotRules.moment), setting)
        let short = twoPeopleAtTheGate(.shortMoment)
        XCTAssertTrue(short.contains(SceneShotRules.shortMoment), short)
        XCTAssertFalse(short.contains(SceneShotRules.moment), short)
        // Never given up: the style, the camera, the action with its pictures, each person's look, the last line.
        for t in [crowds, setting, short] {
            XCTAssertTrue(t.hasPrefix("Oil painting."), t)
            XCTAssertTrue(t.contains(SceneShotRules.camera(.wide)), t)
            XCTAssertTrue(t.contains("A knight from picture 1 argues with a smith from picture 2."), t)
            XCTAssertTrue(t.contains("Picture 1: silver armour.") && t.contains("Picture 2: leather apron."), t)
            XCTAssertTrue(t.hasSuffix(SceneShotRules.onlyDescribed), t)
        }
        XCTAssertLessThan(short.count, setting.count)
        XCTAssertLessThan(setting.count, crowds.count)
        XCTAssertLessThan(crowds.count, twoPeopleAtTheGate(.full).count)
    }

    func testTheGuardTakesTheFirstPromptThatFits() {
        XCTAssertEqual(SceneShotRules.fitted({ _ in true }) { twoPeopleAtTheGate($0) }, twoPeopleAtTheGate(.full))
        let crowdless = twoPeopleAtTheGate(.crowds).count
        XCTAssertEqual(SceneShotRules.fitted({ $0.count <= crowdless }) { twoPeopleAtTheGate($0) }, twoPeopleAtTheGate(.crowds))
        let limit = twoPeopleAtTheGate(.settingWords).count
        XCTAssertEqual(SceneShotRules.fitted({ $0.count <= limit }) { twoPeopleAtTheGate($0) }, twoPeopleAtTheGate(.settingWords))
        // Nothing fits: the shortest is painted (the painter still reads its first 512 tokens).
        XCTAssertEqual(SceneShotRules.fitted({ _ in false }) { twoPeopleAtTheGate($0) }, twoPeopleAtTheGate(.shortMoment))
    }

    func testAWordsOnlySettingIsNeverTrimmed() {
        let t = SceneShotRules.prompt(style: "Oil painting", shot: .wide, scene: "Two friends run", pictured: [("Mira", "red hair"), ("Pip", "ragged shirt")],
                                      unpictured: [("Field", "a muddy field")], placeName: "Field", trim: .shortMoment)
        XCTAssertTrue(t.contains("Setting: a muddy field."), t)
    }
}
