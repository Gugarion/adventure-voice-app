import Foundation
import XCTest
#if canImport(AdventureCore)
@testable import AdventureCore
#endif

/// Taking what varies out of a people's shared words, and putting it back: nothing is lost, the player's words stay,
/// and no picture goes stale by it.
final class KindSettleTests: XCTestCase {
    private func people(_ look: String, by: LookBy? = nil, must: [String] = [], _ varies: [String: String]) -> VisualEntry {
        VisualEntry(key: "sillari", kind: KindRules.kind, name: "Sillari", traits: [LookTrait(key: LookFacts.prose, text: look, by: by)],
                    card: KindCard(mustShow: must, varies: varies))
    }

    private func orcs() throws -> VisualEntry { try XCTUnwrap(Myrrhavel.guide().entries.first { $0.key == "orcs" }) }

    func testAnOlderCardOpens() throws {
        let old = #"{"mustShow":["long ears"],"varies":{"hair":"black"},"stages":[],"forms":[],"rules":{},"questions":[]}"#
        let card = try JSONDecoder().decode(KindCard.self, from: Data(old.utf8))
        XCTAssertEqual(card, KindCard(mustShow: ["long ears"], varies: ["hair": "black"]))
        var e = try orcs()
        e.settle()
        XCTAssertEqual(try JSONDecoder().decode(VisualEntry.self, from: JSONEncoder().encode(e)), e)
    }

    func testTheOrcsSkinIsNoLongerShared() throws {
        let old = try orcs()
        var e = old
        XCTAssertEqual(e.settle(), [])
        XCTAssertEqual(e.look, old.look)
        XCTAssertEqual(e.card?.mustShow, old.card?.mustShow.filter { $0 != "grey-green to olive skin" })
        XCTAssertEqual(e.card?.moved, [.init(trait: "skin", was: "grey-green to olive skin", words: ["grey-green", "to", "olive"],
                                         aspect: .colour, from: .mustShow, full: "grey-green to olive skin")])
        let once = e
        XCTAssertEqual(e.settle(), [])
        XCTAssertEqual(e, once, "a second time changes nothing")
    }

    func testNothingElseInTheBundledPeoplesChanges() {
        for old in Myrrhavel.guide().entries where old.key != "orcs" {
            var e = old
            XCTAssertEqual(e.settle(), [])
            XCTAssertEqual(e, old)
        }
    }

    func testSeveralWordsMoveOutOfOneText() {
        var e = people("Tall slender people with long curled horns", must: ["tall and slender"],
                       ["horns": "long or short, curled or straight", "build": "slender to heavy"])
        XCTAssertEqual(e.settle(), [])
        XCTAssertEqual(e.look, "Tall people with horns")
        XCTAssertEqual(e.card?.mustShow, ["tall"])
        XCTAssertEqual(Set((e.card?.moved ?? []).map(\.was)), ["long horns", "curled horns", "slender body"])
        XCTAssertEqual(DossierRules.onceShared(e.card, look: e.look, own: []).sorted(), ["curled horns", "long horns", "slender body"])
        let once = e
        e.settle()
        XCTAssertEqual(e, once)
    }

    func testThePlayersWordsAndContradictionsStay() {
        let hair = ["hair": "silver or black"]
        var look = people("Tall people with silver hair", by: .player, must: ["silver hair"], hair)
        XCTAssertEqual(look.settle().map(\.place), [.look])
        XCTAssertEqual(look.look, "Tall people with silver hair")
        XCTAssertEqual(look.card?.mustShow, [], "the card is the story's")

        var card = people("Tall people with silver hair", must: ["silver hair"], hair)
        card.card?.by = .player
        let was = card
        XCTAssertEqual(card.settle().count, 2)
        XCTAssertEqual(card, was)

        var other = people("Tall people with silver hair", ["hair": "black or red"])
        let before = other
        XCTAssertEqual(other.settle().map(\.isCovered), [false])
        XCTAssertEqual(other, before)
    }

    func testOnlyTheSentenceAboutEveryoneIsCut() {
        var horns = people("Women have no curled horns. Men have curled horns", ["horns": "curled or straight"])
        horns.settle()
        XCTAssertEqual(horns.look, "Women have no curled horns. Men have horns")
        var hair = people("Elders often have silver hair. Tall people with silver hair", ["hair": "silver or black"])
        hair.settle()
        XCTAssertEqual(hair.look, "Elders often have silver hair. Tall people")
    }

    func testALookIsNeverLeftEmpty() {
        var e = people("silver hair", ["hair": "silver or black"])
        let was = e
        XCTAssertEqual(e.settle().count, 1)
        XCTAssertEqual(e, was)
    }

    func testOnlyAPeopleIsSettled() {
        var e = people("Tall people with silver hair", ["hair": "silver or black"])
        e.kind = "creature"
        let was = e
        XCTAssertEqual(e.settle(), [])
        XCTAssertEqual(e, was)
    }

    func testPicturesThatHeldStillHoldAndStaleOnesStayStale() throws {
        var e = people("Tall people with silver hair", ["hair": "silver or black"])
        let old = e.pictureHash, day = Date(timeIntervalSince1970: 0)
        e.plates = [("new.jpg", old), ("old.jpg", "stale")].map {
            Plate(id: "pl-" + $0.0, role: .lineup, file: $0.0, lookHash: $0.1, engine: PlateRules.pcEngine, kept: day)
        }
        e.approved = [("new.jpg", old), ("old.jpg", "stale")].map { PictureMark(file: $0.0, lookHash: $0.1, date: day) }
        e.settle()
        XCTAssertNotEqual(e.pictureHash, old)
        XCTAssertEqual(e.plates?.map(\.lookHash), [e.pictureHash, "stale"])
        XCTAssertEqual(e.approved?.map(\.lookHash), [e.pictureHash, "stale"])
        e.putBack(try XCTUnwrap(e.card?.moved?.first))
        XCTAssertEqual(e.pictureHash, old)
        XCTAssertEqual(e.plates?.map(\.lookHash), [old, "stale"])
        XCTAssertEqual(e.approved?.map(\.lookHash), [old, "stale"])
    }

    func testPuttingBackRestoresTheWordsForGood() throws {
        let varies = ["horns": "long or short, curled or straight", "skin": "olive or moss"]
        let old = people("Tall people with long curled horns", must: ["olive skin", "long horns", "a tail"], varies)
        var e = old
        e.settle()
        XCTAssertNotEqual(e.look, old.look)
        while let last = e.card?.moved?.last { e.putBack(last) }
        XCTAssertEqual(e.look, old.look)
        XCTAssertEqual(Set(e.card?.mustShow ?? []), Set(old.card?.mustShow ?? []))
        XCTAssertNil(e.card?.moved)
        XCTAssertEqual(e.card?.by, .player)
        let back = e
        e.settle()
        XCTAssertEqual(e, back, "the app leaves it alone now")
    }

    func testPuttingBackIntoATextSomebodyChanged() throws {
        var e = people("Tall people with silver hair", ["hair": "silver or black"])
        e.settle()
        let m = try XCTUnwrap(e.card?.moved?.first)
        e.write([LookTrait(key: LookFacts.prose, text: "Small people")], clock: nil)
        e.putBack(m)
        XCTAssertEqual(e.look, "Small people")
        XCTAssertEqual(e.card?.mustShow, ["silver hair"])
        let once = e
        e.putBack(m)
        XCTAssertEqual(e, once, "a second tap does nothing")
    }

    func testAMemberWithoutTheirOwnKeepsWhatWasShared() throws {
        var e = try orcs()
        e.settle()
        func line(_ own: [LookTrait]) -> String { DossierRules.mustShowLine(kindName: "Orcs", look: e.look, card: e.card, own: own) ?? "" }
        XCTAssertTrue(line([]).contains("grey-green to olive skin"))
        XCTAssertTrue(line([LookTrait(key: "hair", text: "black")]).contains("olive skin"))
        XCTAssertTrue(line([LookTrait(key: "skin", text: "fair", by: .app)]).contains("olive skin"), "the app's guess is no pick")
        XCTAssertFalse(line([LookTrait(key: "skin", text: "moss")]).contains("olive skin"))
        XCTAssertFalse(line([LookTrait(key: "marks", text: "scarred moss skin")]).contains("olive skin"))

        XCTAssertTrue(line([LookTrait(key: "marks", text: "burn-scarred skin on the left arm")]).contains("olive skin"), "no colour")

        let settled = e
        e.card?.varies["skin"] = nil
        XCTAssertFalse(line([]).contains("olive skin"), "somebody took the trait away")
        e = settled
        e.card?.varies["skin"] = "red or blue"
        XCTAssertFalse(line([]).contains("olive skin"), "somebody changed the range")
        e = settled
        e.card?.mustShow.append("blue skin")
        XCTAssertFalse(line([]).contains("olive skin"), "somebody wrote another skin for all")
    }

    func testWhatCountsAsTheirOwn() {
        func says(_ key: String, _ text: String, _ trait: String, _ range: String = "") -> Bool {
            KindSplit.says(LookTrait(key: key, text: text), trait: trait, range: range)
        }
        XCTAssertFalse(says("marks", "straight horns", "horn colour"))
        XCTAssertFalse(says("marks", "straight horns", "horns", "black or white"))
        XCTAssertTrue(says("marks", "straight horns", "horns", "curled or straight"))
        XCTAssertTrue(says("marks", "straight horns", "horn shape"))
        XCTAssertTrue(says("height", "very tall", "size"))
        XCTAssertTrue(says("build", "lean", "build"))
        XCTAssertFalse(says("build", "lean", "size"))
        XCTAssertFalse(says("marks", "thorns on a sleeve", "horn shape"))
        XCTAssertFalse(says("skin", "", "skin"))

        XCTAssertFalse(says("hair", "black", "hair length"), "a colour is no length")
        XCTAssertTrue(says("hair", "black and cropped", "hair length"))
        XCTAssertTrue(says("hair", "shaved", "hair length"), "no word known here, so it may well be one")
        XCTAssertTrue(says("hair", "black", "hair", "black or red; long or short"))
        func length(_ text: String) -> Bool {
            KindSplit.says(LookTrait(key: "hair", text: text), trait: "hair", range: "black or red; long or short", of: .length)
        }
        XCTAssertFalse(length("black"))
        XCTAssertTrue(length("short"))
        XCTAssertTrue(length("black, buzzed"))
        XCTAssertTrue(length("black, shaved at the sides"))
        XCTAssertFalse(length("deep black hair"))
    }

    func testAMemberIsToldOnlyWhatTheyDontSay() {
        var e = people("Tall people with long black hair", ["hair": "long or short, black or red"])
        e.settle()
        func shared(_ own: String) -> [String] {
            DossierRules.onceShared(e.card, look: e.look, own: [LookTrait(key: "hair", text: own)])
        }
        XCTAssertEqual(shared("short"), ["black hair"])
        XCTAssertEqual(shared("red"), ["long hair"])
        XCTAssertEqual(shared("short, red"), [])
    }

    func testPuttingBackInAnyOrderSharesOnlyThatWord() throws {
        var e = people("Tall people with long black hair", ["hair": "long or short, black or red"])
        e.settle()
        let first = try XCTUnwrap(e.card?.moved?.first), last = try XCTUnwrap(e.card?.moved?.last)
        XCTAssertEqual(Set([first.was, last.was]), ["long hair", "black hair"])
        e.putBack(first)
        XCTAssertEqual(e.card?.mustShow, [first.was])
    }

    func testTheHostsCardIsTheirs() throws {
        let c = try XCTUnwrap(KindCard().setByHost(source: nil, mustShow: ["silver hair"], varies: ["hair": "silver or black"]))
        XCTAssertEqual(c.by, .player)
        var e = people("Tall people", [:])
        e.card = c
        e.settle()
        XCTAssertEqual(e.card, c)
        XCTAssertNil(c.setByHost(source: nil, mustShow: [], varies: [:]), "cleared")
        var moved = KindCard()
        moved.moved = [.init(trait: "skin", was: "olive skin", words: ["olive"], aspect: .colour, from: .mustShow, full: "olive skin")]
        XCTAssertNil(moved.setByHost(source: nil, mustShow: [], varies: [:]), "cleared")
        moved.lifespan = "80 years"
        XCTAssertNotNil(moved.setByHost(source: nil, mustShow: [], varies: [:]), "the rest of it stays")
    }

    func testAnEmptiedCardGivesTheLookItsWordsBack() {
        let old = people("Tall people with long black hair", ["hair": "long or short, black or red"])
        var e = old
        e.approved = [PictureMark(file: "a.jpg", lookHash: old.pictureHash, date: Date(timeIntervalSince1970: 0))]
        e.settle()
        XCTAssertNotEqual(e.look, old.look)
        e.setCardByHost(source: nil, mustShow: [], varies: [:])
        XCTAssertNil(e.card)
        XCTAssertEqual(e.look, old.look)
        XCTAssertEqual(e.approved?.map(\.lookHash), [old.pictureHash])
    }

    func testAListEmptiedByAMoveIsStillWritten() throws {
        var e = people("Tall people", must: ["silver hair"], ["hair": "silver or black"])
        e.settle()
        XCTAssertEqual(e.card?.mustShow, [])
        let sent = LookTools.card(["must_show": ["blue hair"]], old: e.card)
        XCTAssertTrue(sent.locked)
        XCTAssertEqual(sent.card?.mustShow, [])
        let gaps = LookUpkeep.gaps(guide: VisualGuide(entries: [e]), now: StoryMoment(chapter: 1))
        XCTAssertFalse(gaps.contains { $0.message.contains("must_show") })
    }

    func testWordsFromBeforeTheMovesAreStillTheLook() {
        let old = people("Tall people with long black hair", ["hair": "long or short, black or red"])
        var e = old
        e.settle()
        XCTAssertEqual(e.beforeMoves.count, 2)
        XCTAssertEqual(e.beforeMoves.last?.look, old.look)
        XCTAssertNotEqual(e.look, old.look)
        XCTAssertTrue(e.isLook(old.look))
        XCTAssertTrue(e.isLook(e.look))
        XCTAssertFalse(e.isLook("Small people"))
        e.write([LookTrait(key: LookFacts.prose, text: "Small people")], clock: nil)
        XCTAssertFalse(e.isLook(old.look), "somebody wrote another look")
    }

    func testALineupKeepsWhatWasSharedButNotAgainstItsOwnShapes() throws {
        var e = try orcs()
        func words(_ e: VisualEntry) -> String { PlateRules.lineupPrompt(kindName: e.name, look: e.look, card: e.card, style: "S") }
        XCTAssertTrue(words(e).contains("grey-green to olive skin"))
        e.settle()
        XCTAssertTrue(words(e).contains("grey-green to olive skin"))

        var horned = people("Tall people with curled horns", ["horns": "curled, straight or branching"])
        horned.settle()
        XCTAssertEqual(horned.card?.moved?.map(\.was), ["curled horns"])
        XCTAssertFalse(words(horned).contains("Every one shows"))
        XCTAssertTrue(words(horned).contains("with straight horns"))

        var long = people("Tall people with long horns", ["horns": "curled, straight or branching; long or short"])
        long.settle()
        XCTAssertTrue(words(long).contains("Every one shows: long horns."), "the shapes say nothing of the length")
    }

    func testAMoveIsNoDifferenceFromTheUniverse() {
        let b = people("Tall people", ["hair": "silver or black"])
        var a = b
        a.card?.moved = [.init(trait: "hair", was: "silver hair", words: ["silver"], aspect: .colour, from: .look, full: "Tall people with silver hair", left: "Tall people")]
        a.card?.by = .player
        XCTAssertEqual(CanonRules.comparable(a), CanonRules.comparable(b))
    }
}
