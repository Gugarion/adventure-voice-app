import Foundation
import XCTest
#if canImport(AdventureCore)
@testable import AdventureCore
#endif

/// The DM settles one detail of a saved people: only that detail changes, and only the host decides what is theirs.
final class KindSettleToolTests: XCTestCase {
    private func people(_ look: String, by: LookBy? = nil, must: [String] = [], _ varies: [String: String] = [:]) -> VisualEntry {
        VisualEntry(key: "sillari", kind: KindRules.kind, name: "Sillari", traits: [LookTrait(key: LookFacts.prose, text: look, by: by)],
                    card: KindCard(mustShow: must, varies: varies))
    }

    private func refusal(_ e: inout VisualEntry, _ s: KindSplit.Settle, hostAsked: Bool = false, line: UInt = #line) -> String {
        let old = e
        guard case .failure(let why) = e.settle(s, hostAsked: hostAsked) else { XCTFail("it was settled", line: line); return "" }
        XCTAssertEqual(e, old, "a refusal changes nothing", line: line)
        return why.message
    }

    private func settles(_ e: inout VisualEntry, _ s: KindSplit.Settle, hostAsked: Bool = false, line: UInt = #line) {
        if case .failure(let why) = e.settle(s, hostAsked: hostAsked) { XCTFail(why.message, line: line) }
    }

    func testANewDetailMovesOut() {
        var e = people("Tall people with long curled horns", must: ["long curled horns", "silver eyes"])
        let hash = e.pictureHash
        e.approved = [PictureMark(file: "a.jpg", lookHash: hash, date: Date(timeIntervalSince1970: 0))]
        settles(&e, .init(trait: "horns", differs: true, words: ["curled"], range: "curled or straight"))
        XCTAssertEqual(e.look, "Tall people with long horns")
        XCTAssertEqual(e.card?.mustShow, ["long horns", "silver eyes"])
        XCTAssertEqual(e.card?.varies, ["horns": "curled or straight"])
        XCTAssertEqual(e.approved?.map(\.lookHash), [e.pictureHash], "no picture goes stale")
        XCTAssertNotEqual(e.pictureHash, hash)
    }

    func testARangeGetsTheWordsSoMembersStillFit() {
        var e = people("Tall people", must: ["silver hair"], ["hair": "black or red"])
        let s = KindSplit.Settle(trait: "hair", differs: true, words: ["silver"], range: "green")
        XCTAssertTrue(refusal(&e, s).contains("Only the host"), "it contradicts the range")
        settles(&e, s, hostAsked: true)
        XCTAssertEqual(e.card?.mustShow, [])
        XCTAssertEqual(e.card?.varies, ["hair": "black or red, silver"], "the saved range counts, not a new one")
        XCTAssertEqual(DossierRules.onceShared(e.card, look: e.look, own: []), ["silver hair"])
    }

    func testWhatIsRefused() {
        var e = people("Tall people with a fish tail and long curled horns")
        XCTAssertTrue(refusal(&e, .init(trait: "tail", differs: true, words: ["fish", "tail"], range: "any colour")).contains("the part itself"))
        XCTAssertTrue(refusal(&e, .init(trait: "horns", differs: true, words: ["straight"], range: "curled or straight")).contains("right before"))
        XCTAssertTrue(refusal(&e, .init(trait: "horns", differs: true, words: ["curled"], range: nil)).contains("`range`"))
        XCTAssertTrue(refusal(&e, .init(trait: "horns", differs: true, words: [], range: "curled")).contains("`words`"))
        XCTAssertTrue(refusal(&e, .init(trait: "horns", differs: false, words: ["curled"], range: nil), hostAsked: true).contains("Nothing about it"))
        var only = people("Silver hair", ["hair": "black"])
        XCTAssertEqual(only.openOverlaps, [], "a look can't be emptied, so it isn't asked about")
        XCTAssertTrue(refusal(&only, .init(trait: "hair", differs: true, words: ["silver"], range: nil), hostAsked: true).contains("Nothing would be left"))
    }

    func testThePlayersWordsWaitForTheHost() {
        let s = KindSplit.Settle(trait: "hair", differs: true, words: ["silver"], range: nil)
        var look = people("Tall people with silver hair", by: .player, ["hair": "silver or black"])
        XCTAssertEqual(look.settle().count, 1)
        XCTAssertTrue(refusal(&look, s).contains("Only the host"))
        settles(&look, s, hostAsked: true)
        XCTAssertEqual(look.look, "Tall people")
        XCTAssertEqual(look.line(LookFacts.prose)?.by, .player)

        var card = people("Tall people", must: ["silver hair"], ["hair": "silver or black"])
        card.card?.by = .player
        XCTAssertEqual(card.openOverlaps, [], "their card's page shows it")
        XCTAssertTrue(refusal(&card, s).contains("Only the host"))
        settles(&card, s, hostAsked: true)
        XCTAssertEqual(card.card?.mustShow, [])
    }

    func testAllOfThemHaveIt() throws {
        var e = people("Tall people with silver hair", ["hair": "black or red; long or short"])
        XCTAssertTrue(refusal(&e, .init(trait: "hair", differs: false, words: ["silver"], range: "long or short")).contains("Only the host"))
        XCTAssertTrue(refusal(&e, .init(trait: "hair", differs: false, words: ["silver"], range: nil), hostAsked: true).contains("the rest still varies"))
        XCTAssertTrue(refusal(&e, .init(trait: "hair", differs: false, words: ["silver"], range: "long or curly"), hostAsked: true).contains("only lose"))
        XCTAssertTrue(refusal(&e, .init(trait: "hair", differs: false, words: ["silver"], range: "black; long or short"), hostAsked: true).contains("still leaves"))
        let old = e
        settles(&e, .init(trait: "hair", differs: false, words: ["silver"], range: "long or short"), hostAsked: true)
        XCTAssertEqual(e.look, old.look)
        XCTAssertEqual(e.card?.varies, ["hair": "long or short"])
        XCTAssertEqual(e.openOverlaps, [])
        XCTAssertEqual(DossierRules.onceShared(e.card, look: e.look, own: []), [], "a range isn't something to paint")
        e.putBack(try XCTUnwrap(e.card?.moved?.first))
        XCTAssertEqual(e.card?.varies, old.card?.varies)

        var plain = people("Tall people with silver hair", ["hair": "black or red"])
        settles(&plain, .init(trait: "hair", differs: false, words: ["silver"], range: nil), hostAsked: true)
        XCTAssertEqual(plain.card?.varies, [:])
    }

    func testWhatTheHostSaidTheyAllHaveStays() {
        var e = people("Tall people with silver hair", must: ["long ears"], ["hair": "black or red"])
        settles(&e, .init(trait: "hair", differs: false, words: ["silver"], range: nil), hostAsked: true)
        let gaps = LookUpkeep.gaps(guide: VisualGuide(entries: [e]), now: StoryMoment(chapter: 1)).map(\.message)
        XCTAssertFalse(gaps.contains { $0.contains("`varies`") }, "the app doesn't ask for the range back")
        let sent = LookTools.card(["varies": ["hair": "silver, black or red"]], old: e.card)
        XCTAssertTrue(sent.locked)
        XCTAssertEqual(sent.card?.varies, [:])

        for trait in ["hair", "hair colour"] {
            XCTAssertTrue(refusal(&e, .init(trait: trait, differs: true, words: ["silver"], range: "silver or black")).contains("Only the host"))
        }
        var long = people("Tall people with long silver hair", ["hair": "black or red"])
        settles(&long, .init(trait: "hair", differs: false, words: ["silver"], range: nil), hostAsked: true)
        XCTAssertTrue(refusal(&long, .init(trait: "hair", differs: true, words: ["long"], range: "long or short, silver or black")).contains("Only the host"))
        let both = KindSplit.Settle(trait: "hair", differs: true, words: ["long"], range: "long or short, silver or black")
        XCTAssertTrue(refusal(&long, both, hostAsked: true).contains("same colour"))
        settles(&long, .init(trait: "hair", differs: true, words: ["long"], range: "long or short"))
        XCTAssertEqual(long.look, "Tall people with silver hair")
        long.card?.varies["hair"] = "silver or black"
        long.settle()
        XCTAssertEqual(long.look, "Tall people with silver hair", "never by itself")

        settles(&e, .init(trait: "hair", differs: true, words: ["silver"], range: "silver or black"), hostAsked: true)
        XCTAssertEqual(e.look, "Tall people", "the host may change their mind")
        XCTAssertEqual(e.card?.moved?.map(\.from), [.look])
    }

    func testOnlyTheTextsWithAllOfTheWordsChange() {
        var e = people("Tall people with long horns", by: .player, must: ["long curled horns", "long horns", "long curled horns"])
        settles(&e, .init(trait: "horns", differs: true, words: ["long", "curled"], range: "any length, any shape"))
        XCTAssertEqual(e.look, "Tall people with long horns", "the player's own words")
        XCTAssertEqual(e.card?.mustShow, ["horns", "long horns", "horns"])
        XCTAssertEqual(e.openOverlaps.map(\.place), [.look], "theirs is asked about")

        var whole = people("Tall people", must: ["silver hair", "green eyes", "silver hair"])
        settles(&whole, .init(trait: "hair", differs: true, words: ["silver"], range: "silver or black"))
        XCTAssertEqual(whole.card?.mustShow, ["green eyes"])
    }

    func testAnotherNameForTheTraitIsTheSameTrait() {
        for name in ["hair colour", "hairs"] {
            var e = people("Tall people with silver hair", ["hair": "black or red"])
            let s = KindSplit.Settle(trait: name, differs: true, words: ["silver"], range: "silver or black")
            XCTAssertTrue(refusal(&e, s).contains("Only the host"), name)
            settles(&e, s, hostAsked: true)
            XCTAssertEqual(e.card?.varies, ["hair": "black or red, silver"], name)
        }
        var shape = people("Tall people with curled horns", ["horn colour": "black or white"])
        settles(&shape, .init(trait: "horn shape", differs: true, words: ["curled"], range: "curled or straight"))
        XCTAssertEqual(shape.card?.varies, ["horn colour": "black or white", "horn shape": "curled or straight"])
    }

    func testTheSameWordsTwiceInOneText() {
        var e = people("Tall people with silver hair. Their elders wear robes, their young have silver hair", ["hair": "black or red"])
        settles(&e, .init(trait: "hair", differs: true, words: ["silver"], range: nil), hostAsked: true)
        XCTAssertFalse(e.look.contains("silver"), e.look)
        XCTAssertEqual(e.openOverlaps, [])
    }

    func testTheQuestionIsThereUntilItIsAnswered() {
        var e = people("Tall people with silver hair", must: ["long ears"], ["hair": "black or red"])
        func asks() -> [String] {
            LookUpkeep.gaps(guide: VisualGuide(entries: [e]), now: StoryMoment(chapter: 1)).map(\.message).filter { $0.hasPrefix("Not settled") }
        }
        XCTAssertEqual(asks().count, 1)
        XCTAssertTrue(asks()[0].contains("\"Do all Sillari have silver hair, or does it differ from one to the next?\""), asks()[0])
        settles(&e, .init(trait: "hair", differs: true, words: ["silver"], range: nil), hostAsked: true)
        XCTAssertEqual(asks(), [])
    }

    func testReadingWhatTheDMSends() {
        let e: JSON = ["key": "sillari", "look": "New", "must_show": ["x"], "varies": ["hair": "any"], "source": "new",
                       "settle": [["trait": " Horns ", "differs": true, "words": "Long, curled"], ["trait": "hair"]]]
        XCTAssertEqual(LookTools.settles(e), [.init(trait: "horns", differs: true, words: ["long", "curled"], range: nil)])
        XCTAssertNil(LookTools.settles(["settle": []]))
        XCTAssertEqual(LookTools.withoutLocked(e).objectValue?.keys.sorted(), ["key", "settle", "source"])
        XCTAssertFalse(KindRules.lockedNote(["Sillari"]).contains("in Looks"))
    }
}
